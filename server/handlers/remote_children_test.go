package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// Un parent voit les appareils de son enfant, les pilote, et y lance ce que
// l'enfant peut voir ; personne d'autre n'y gagne rien, pas même le
// propriétaire du serveur.
func TestAParentPilotsTheDevicesOfTheirChild(t *testing.T) {
	world := setupChildWorld(t)
	mum := createTestUser(t, "maman", false, models.Permissions{})
	if code, _ := setGuardians(t, world.parent, world.child, fmt.Sprintf(`{"guardian_ids":[%d]}`, mum)); code != http.StatusOK {
		t.Fatalf("SetChildGuardians : HTTP %d", code)
	}
	openRemoteSession(t, mum, "mum-phone")
	mumTV := openRemoteSession(t, mum, "mum-tv")
	openRemoteSession(t, world.parent, "owner-phone")
	tablet := openRemoteSession(t, world.child, "child-tablet")
	joinRemoteInbox(t, world.child, "child-tablet")

	list := func(userID int, token, path string) []remoteDeviceView {
		t.Helper()
		rec := httptest.NewRecorder()
		ListRemoteDevices(rec, remoteRequest("GET", path, token, ""), nil, userID)
		var out remoteDevicesResponse
		if err := json.NewDecoder(rec.Body).Decode(&out); err != nil || rec.Code != http.StatusOK {
			t.Fatalf("ListRemoteDevices : HTTP %d, %v", rec.Code, err)
		}
		return out.Devices
	}
	ps := httprouter.Params{{Key: "id", Value: strconv.FormatInt(tablet, 10)}}
	send := func(userID int, token, body string) int {
		rec := httptest.NewRecorder()
		SendRemoteCommand(rec, remoteRequest("POST", "/", token, body), ps, userID)
		return rec.Code
	}
	state := func(userID int, token string) (int, remoteStateResponse) {
		rec := httptest.NewRecorder()
		WaitRemoteDeviceState(rec, remoteRequest("GET", "/", token, ""), ps, userID)
		var out remoteStateResponse
		_ = json.NewDecoder(rec.Body).Decode(&out)
		return rec.Code, out
	}

	devices := list(mum, "mum-phone", "/?children=1")
	if len(devices) != 2 || devices[0].ID != mumTV || devices[0].Child != nil {
		t.Fatalf("les siens d'abord, sans enfant : %+v", devices)
	}
	if got := devices[1]; got.ID != tablet || !got.Reachable || got.Child == nil || got.Child.ID != world.child {
		t.Fatalf("la tablette de l'enfant : %+v", got)
	}
	if devices := list(mum, "mum-phone", "/"); len(devices) != 1 {
		t.Errorf("une app plus ancienne ne demande pas les enfants : %+v", devices)
	}
	if devices := list(world.parent, "owner-phone", "/?children=1"); len(devices) != 0 {
		t.Errorf("le propriétaire n'est pas son parent : %+v", devices)
	}
	if devices := list(world.child, "child-tablet", "/?children=1"); len(devices) != 0 {
		t.Errorf("l'enfant ne voit pas les appareils de ses parents : %+v", devices)
	}

	play := fmt.Sprintf(`{"action":"play","media_id":%d}`, adultEpisode)
	if code := send(mum, "mum-phone", play); code != http.StatusForbidden {
		t.Errorf("un titre caché à l'enfant : HTTP %d, attendu 403", code)
	}
	if code, _ := call(AddTitleForChild, http.MethodPut, "/", "", childParams(adultEpisode, world.child), mum); code != http.StatusOK {
		t.Fatalf("AddTitleForChild : HTTP %d", code)
	}
	if code := send(mum, "mum-phone", play); code != http.StatusNoContent {
		t.Fatalf("ajouté, il se lance : HTTP %d", code)
	}
	rec := httptest.NewRecorder()
	PollRemoteInbox(rec, remoteRequest("GET", "/?since=0", "child-tablet", ""), nil, world.child)
	var inbox remoteInboxResponse
	if err := json.NewDecoder(rec.Body).Decode(&inbox); err != nil || len(inbox.Commands) != 1 ||
		inbox.Commands[0].MediaID != adultEpisode || inbox.Commands[0].Media == nil {
		t.Fatalf("la tablette reçoit l'ordre et sa fiche : %+v, %v", inbox.Commands, err)
	}

	rec = httptest.NewRecorder()
	PublishRemoteState(rec, remoteRequest("PUT", "/", "child-tablet",
		`{"playback":"playing","media":{"id":1,"title":"Dexter"},"rate":1}`), nil, world.child)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("PublishRemoteState : HTTP %d", rec.Code)
	}
	if code, got := state(mum, "mum-phone"); code != http.StatusOK || got.State == nil || got.State.Media.Title != "Dexter" {
		t.Errorf("le parent suit la lecture : HTTP %d, %+v", code, got)
	}
	if code := send(mum, "mum-phone", `{"action":"pause"}`); code != http.StatusNoContent {
		t.Errorf("pause par le parent : HTTP %d", code)
	}

	// Son temps écoulé, rien ne se lance plus, mais la pause passe encore.
	noScreen := `{"days":[` + strings.Repeat(`{"minutes":0},`, 6) + `{"minutes":0}]}`
	if code, body := call(SetChildScreenTime, http.MethodPut, "/", noScreen, idParams(world.child), mum); code != http.StatusOK {
		t.Fatalf("SetChildScreenTime : HTTP %d %s", code, body)
	}
	if code := send(mum, "mum-phone", play); code != http.StatusLocked {
		t.Errorf("lancer sans temps d'écran : HTTP %d, attendu 423", code)
	}
	if code := send(mum, "mum-phone", `{"action":"pause"}`); code != http.StatusNoContent {
		t.Errorf("pause sans temps d'écran : HTTP %d", code)
	}

	// Ni le propriétaire, ni un parent retiré de la liste.
	if code := send(world.parent, "owner-phone", `{"action":"pause"}`); code != http.StatusNotFound {
		t.Errorf("pause par un autre compte : HTTP %d", code)
	}
	if code, _ := state(world.parent, "owner-phone"); code != http.StatusNotFound {
		t.Errorf("état lu par un autre compte : HTTP %d", code)
	}
	if code, _ := setGuardians(t, world.parent, world.child, `{"guardian_ids":[]}`); code != http.StatusOK {
		t.Fatalf("retirer le parent : HTTP %d", code)
	}
	if code := send(mum, "mum-phone", `{"action":"pause"}`); code != http.StatusNotFound {
		t.Errorf("pause par un ancien parent : HTTP %d", code)
	}
	if devices := list(mum, "mum-phone", "/?children=1"); len(devices) != 1 {
		t.Errorf("un ancien parent ne voit plus la tablette : %+v", devices)
	}
}

// Le téléphone du parent garde le compte de l'enfant dans son carnet et attend
// aussi sa boîte : il ne se propose pas à lui-même. La télé du salon, dans le
// même cas, reste proposée.
func TestAParentIsNotOfferedTheirOwnPhoneAsTheChilds(t *testing.T) {
	world := setupChildWorld(t)
	mum := createTestUser(t, "maman", false, models.Permissions{})
	if code, _ := setGuardians(t, world.parent, world.child, fmt.Sprintf(`{"guardian_ids":[%d]}`, mum)); code != http.StatusOK {
		t.Fatalf("SetChildGuardians : HTTP %d", code)
	}
	openRemoteSession(t, mum, "mum-phone")
	openRemoteSession(t, world.child, "child-on-mum-phone")
	tv := openRemoteSession(t, world.child, "living-room")
	for token, client := range map[string]string{"mum-phone": "iOS 2.0.0", "child-on-mum-phone": "iOS 2.0.1"} {
		r := remoteRequest("GET", "/", token, "")
		r.Header.Set(headerDevice, "iPhone")
		r.Header.Set(headerClient, client)
		noteSessionClient(token, r)
		t.Cleanup(func() { forgetSessionClient(sessionKey(token)) })
	}
	listenRemoteInbox(t, world.child, "child-on-mum-phone", false)
	listenRemoteInbox(t, world.child, "living-room", false)

	rec := httptest.NewRecorder()
	ListRemoteDevices(rec, remoteRequest("GET", "/?children=1", "mum-phone", ""), nil, mum)
	var out remoteDevicesResponse
	if err := json.NewDecoder(rec.Body).Decode(&out); err != nil {
		t.Fatal(err)
	}
	if len(out.Devices) != 1 || out.Devices[0].ID != tv {
		t.Errorf("appareils = %+v, attendu la télé seule", out.Devices)
	}
}
