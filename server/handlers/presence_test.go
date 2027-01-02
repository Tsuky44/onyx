package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/presence"
)

// openApp fait attendre à une app sa boîte d'invitations, comme toutes le font
// au premier plan, puis la quitte si leave est appelé.
func openApp(t *testing.T, token string, userID int) (leave func()) {
	t.Helper()
	if _, err := database.DB.Exec(`INSERT OR IGNORE INTO sessions (token, user_id) VALUES (?, ?)`,
		database.SessionTokenDigest(token), userID); err != nil {
		t.Fatalf("insert session: %v", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	req := httptest.NewRequest(http.MethodGet, "/api/me/watch-party-invites?since=999999999", nil).WithContext(ctx)
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set(headerDevice, url.PathEscape("Télé du salon"))
	req.Header.Set(headerClient, "Android TV 1.4.2")
	req.RemoteAddr = "192.168.0.20:5000"
	done := make(chan struct{})
	go func() {
		defer close(done)
		RequireAuth(PollWatchPartyInvites)(httptest.NewRecorder(), req, nil)
	}()
	leave = func() { cancel(); <-done }
	t.Cleanup(leave)
	return leave
}

func setupPresenceTest(t *testing.T) *activityFixture {
	t.Helper()
	fx := setupActivityTestDB(t)
	appsOnline = presence.New(time.Now)
	watchPartyInvites = newWatchPartyInviteStore()
	withActivityHold(t, time.Minute)
	return fx
}

func nextLive(t *testing.T, answer <-chan ActivityLive) ActivityLive {
	t.Helper()
	select {
	case live := <-answer:
		return live
	case <-time.After(5 * time.Second):
		t.Fatal("personne n'a réveillé l'écran")
		return ActivityLive{}
	}
}

// Quelqu'un ouvre Onyx : le tableau de bord qui attend l'apprend aussitôt, puis
// son départ quand sa session se ferme.
func TestActivityLiveTellsWhoOpensTheApp(t *testing.T) {
	setupPresenceTest(t)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	first := nextLive(t, pollActivityLive(ctx, ""))
	if first.Online == nil || len(first.Online) != 0 {
		t.Fatalf("en ligne = %#v, want an empty list", first.Online)
	}

	waiting := pollActivityLive(ctx, first.Revision)
	openApp(t, "tv", 3)
	arrived := nextLive(t, waiting)
	if len(arrived.Online) != 1 {
		t.Fatalf("en ligne = %+v, want 1", arrived.Online)
	}
	got := arrived.Online[0]
	if got.Username != "lea" || got.DeviceName != "Télé du salon" || got.Client != "Android TV 1.4.2" ||
		!got.IsLocal || got.IsCurrent || got.SessionID != sessionDisplayID(sessionKey("tv")) {
		t.Fatalf("en ligne = %+v", got)
	}

	waiting = pollActivityLive(ctx, arrived.Revision)
	forgetSessionClient(sessionKey("tv"))
	if left := nextLive(t, waiting); len(left.Online) != 0 {
		t.Fatalf("en ligne = %+v, want nobody", left.Online)
	}
}

// Une lecture en arrière-plan n'attend plus ses invitations : quelqu'un est
// quand même là. Son arrêt, lui, ne fait arriver personne.
func TestPlayingCountsAsHavingTheAppOpen(t *testing.T) {
	fx := setupPresenceTest(t)
	report := func(event string) {
		t.Helper()
		body := liveReport(fx.movieID, 10*time.Second, 1)
		body.Event = event
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/api/playing", jsonBody(t, body))
		req.Header.Set("Authorization", "Bearer phone")
		ReportPlayback(rec, req, nil, 3)
		if rec.Code != http.StatusNoContent {
			t.Fatalf("%s : %d %s", event, rec.Code, rec.Body)
		}
	}
	report("stop")
	if online := appsOnline.Online(); len(online) != 0 {
		t.Fatalf("un arrêt fait arriver quelqu'un : %+v", online)
	}
	report("start")
	if online := appsOnline.Online(); len(online) != 1 || online[0].UserID != 3 {
		t.Fatalf("en ligne = %+v, want lea", online)
	}
}

func TestListAppVisits(t *testing.T) {
	setupPresenceTest(t)
	openApp(t, "tv", 3)
	for deadline := time.Now().Add(5 * time.Second); ; time.Sleep(5 * time.Millisecond) {
		if online := appsOnline.Online(); len(online) == 1 && online[0].VisitID != 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("l'app n'est pas arrivée")
		}
	}
	list := func(query string) []AppVisit {
		t.Helper()
		rec := httptest.NewRecorder()
		ListAppVisits(rec, httptest.NewRequest(http.MethodGet, "/api/admin/visits"+query, nil), nil, 1)
		var visits []AppVisit
		if err := json.Unmarshal(rec.Body.Bytes(), &visits); err != nil || rec.Code != http.StatusOK {
			t.Fatalf("%d %s: %v", rec.Code, rec.Body, err)
		}
		return visits
	}
	visits := list("")
	if len(visits) != 1 || !visits[0].Online || !visits[0].NewSession || visits[0].Username != "lea" {
		t.Fatalf("visites = %+v", visits)
	}
	appsOnline.Drop(sessionKey("tv"))
	if visits := list(""); len(visits) != 1 || visits[0].Online {
		t.Fatalf("visites = %+v, want one, closed", visits)
	}
	if visits := list("?user_id=1"); len(visits) != 0 {
		t.Fatalf("visites de owner = %+v", visits)
	}
}

func jsonBody(t *testing.T, value any) *bytes.Reader {
	t.Helper()
	body, err := json.Marshal(value)
	if err != nil {
		t.Fatal(err)
	}
	return bytes.NewReader(body)
}
