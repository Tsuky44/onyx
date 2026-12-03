package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"project-player/server/database"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// openRemoteSession ouvre une session et rend son identifiant d'appareil.
func openRemoteSession(t *testing.T, userID int, token string) int64 {
	t.Helper()
	res, err := database.DB.Exec(
		`INSERT INTO sessions (token, user_id, device_name, client) VALUES (?, ?, ?, 'Android TV 1.0.0')`,
		database.SessionTokenDigest(token), userID, token)
	if err != nil {
		t.Fatalf("insert session %s: %v", token, err)
	}
	t.Cleanup(func() { remoteInbox.Forget(sessionKey(token)) })
	id, _ := res.LastInsertId()
	return id
}

func remoteRequest(method, path, token, body string) *http.Request {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("Authorization", "Bearer "+token)
	return r
}

// joinRemoteInbox fait attendre sa boîte à l’appareil, en arrière-plan : la
// requête est abandonnée à la fin du test.
func joinRemoteInbox(t *testing.T, userID int, token string) {
	t.Helper()
	listenRemoteInbox(t, userID, token, true)
}

// listenRemoteInbox est joinRemoteInbox pour un compte que l’appareil affiche
// (shown) ou garde seulement dans son carnet.
func listenRemoteInbox(t *testing.T, userID int, token string, shown bool) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		remoteInbox.Wait(ctx, sessionKey(token), userID, 0, shown)
	}()
	t.Cleanup(func() {
		cancel()
		<-done
	})
	for {
		if reachable, isShown := remoteInbox.Presence(sessionKey(token), userID); reachable && isShown == shown {
			return
		}
		select {
		case <-done:
			return
		default:
		}
	}
}

func TestRemoteCommandsStayInsideTheAccount(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", true, models.DefaultPermissions())
	alex := createTestUser(t, "alex", false, models.DefaultPermissions())
	openRemoteSession(t, lea, "lea-phone")
	tv := openRemoteSession(t, lea, "lea-tv")
	openRemoteSession(t, alex, "alex-phone")
	movie := insertMediaRow(t, "movie", "Dune", "/films/dune.mkv", 0)

	send := func(userID int, token, body string) int {
		rec := httptest.NewRecorder()
		ps := httprouter.Params{{Key: "id", Value: strconv.FormatInt(tv, 10)}}
		SendRemoteCommand(rec, remoteRequest("POST", "/", token, body), ps, userID)
		return rec.Code
	}
	play := `{"action":"play","media_id":` + strconv.Itoa(movie) + `,"position_seconds":42}`

	if code := send(lea, "lea-phone", play); code != http.StatusConflict {
		t.Fatalf("send to a closed app: %d, want 409", code)
	}
	joinRemoteInbox(t, lea, "lea-tv")
	if code := send(alex, "alex-phone", play); code != http.StatusNotFound {
		t.Fatalf("send from another account: %d, want 404", code)
	}
	if code := send(lea, "lea-phone", `{"action":"play","media_id":999}`); code != http.StatusNotFound {
		t.Fatalf("send a missing media: %d, want 404", code)
	}
	if code := send(lea, "lea-phone", `{"action":"shutdown"}`); code != http.StatusBadRequest {
		t.Fatalf("unknown action: %d, want 400", code)
	}

	rec := httptest.NewRecorder()
	ListRemoteDevices(rec, remoteRequest("GET", "/", "lea-phone", ""), nil, lea)
	var list remoteDevicesResponse
	if err := json.NewDecoder(rec.Body).Decode(&list); err != nil {
		t.Fatalf("decode devices: %v", err)
	}
	if len(list.Devices) != 1 || list.Devices[0].ID != tv || !list.Devices[0].Reachable {
		t.Fatalf("devices = %+v, want only the open TV", list.Devices)
	}

	if code := send(lea, "lea-phone", play); code != http.StatusNoContent {
		t.Fatalf("send: %d, want 204", code)
	}
	rec = httptest.NewRecorder()
	PollRemoteInbox(rec, remoteRequest("GET", "/?since=0", "lea-tv", ""), nil, lea)
	var inbox remoteInboxResponse
	if err := json.NewDecoder(rec.Body).Decode(&inbox); err != nil {
		t.Fatalf("decode inbox: %v", err)
	}
	if len(inbox.Commands) != 1 {
		t.Fatalf("commands = %+v", inbox.Commands)
	}
	got := inbox.Commands[0]
	if got.MediaID != movie || got.Position != 42 || got.Media == nil {
		t.Fatalf("command = %+v", got)
	}
}
