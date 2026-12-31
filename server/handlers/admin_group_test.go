package handlers

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"
	"time"

	"project-player/server/models"
	"project-player/server/notify"
)

// Administrer le serveur n'est pas vouloir ses notifications : seul le groupe le
// dit (ADR 2026-12-31-fytroz-seul-le-groupe-decide-des-notifications).

// refuses met léa, qui administre, dans un groupe sans ces sortes.
func refuses(t *testing.T, kinds ...notify.Kind) {
	t.Helper()
	group := notify.Group{Name: "Utilisateurs", Members: []int{1}, Kinds: notify.Choices{}}
	for _, kind := range kinds {
		group.Kinds[kind] = false
	}
	if _, err := notices.SaveGroup(group); err != nil {
		t.Fatal(err)
	}
}

// askedByPaul est un compagnon où paul vient de demander un film.
func askedByPaul(t *testing.T) {
	t.Helper()
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests/feed": func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("after") != "41" {
				_, _ = fmt.Fprint(w, `{"cursor":41,"requests":[]}`)
				return
			}
			_, _ = fmt.Fprint(w, `{"cursor":42,"requests":[
				{"id":42,"mediaType":"movie","tmdbId":550,"title":"Fight Club","posterPath":"/f.jpg","seasons":[],"requester":"paul"}]}`)
		},
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = fmt.Fprint(w, `{"requests":[],"nextBefore":null}`)
		},
	})
}

func readFeed(t *testing.T) *httptest.ResponseRecorder {
	t.Helper()
	request := httptest.NewRequest(http.MethodGet, "/api/requests/feed?after=41", nil)
	request.Header.Set("Authorization", "Bearer "+pushToken)
	recorder := httptest.NewRecorder()
	RequirePermission(models.PermManageSettings, MediaHubRequestFeed)(recorder, request, nil)
	return recorder
}

// Sans notification instantanée, l'app lit ce flux et annonce ce qu'il rend. 403
// lui dit, à toutes ses versions, que ce compte n'en a pas.
func TestTheFeedThePhoneReadsFollowsTheGroup(t *testing.T) {
	seedPushUser(t, true, true)
	askedByPaul(t)
	if recorder := readFeed(t); recorder.Code != http.StatusOK {
		t.Fatalf("groupe qui les reçoit : HTTP %d", recorder.Code)
	}
	refuses(t, notify.NewRequest)
	if recorder := readFeed(t); recorder.Code != http.StatusForbidden {
		t.Errorf("groupe qui les refuse : HTTP %d %s", recorder.Code, recorder.Body.String())
	}
}

func TestAnOldAppFollowsTheGroupForNewRequests(t *testing.T) {
	seedPushUser(t, true, true)
	askedByPaul(t)
	refuses(t, notify.NewRequest)
	subscribePhone(t, "new_request")
	sent, watch := captureNotices(t), newRequestWatch{cursors: map[int]int{}}
	for range 2 {
		watch.check(context.Background(), time.Now())
	}
	if len(sent.messages) != 0 {
		t.Errorf("annoncé : %+v", sent.messages)
	}
}

// « Suivi des demandes des autres » est arrivée cochée dans des groupes où tout le
// reste de la famille était décoché (2026-12-31).
func TestANewAdminKindStaysOutOfAGroupThatRefusesTheOthers(t *testing.T) {
	seedPushUser(t, true, true)
	refuses(t, notify.NewRequest, notify.RequestsWaiting, notify.AccessRequest, notify.DiskLow, notify.ServiceDown,
		notify.ServiceUp, notify.LoginAttempts, notify.FilesToCheck, notify.DaySummary)
	if followers, err := requestFollowers(); err != nil || len(followers) != 0 {
		t.Errorf("suivent les demandes des autres : %v, %v", followers, err)
	}
	groups, err := notices.Groups([]int{1})
	if err != nil {
		t.Fatal(err)
	}
	for _, group := range groups {
		// Le groupe de départ n'a rien refusé : il garde ce que dit le catalogue.
		if group.Kinds[notify.RequestsFollowed] != group.IsDefault {
			t.Errorf("groupe %q : %v", group.Name, group.Kinds[notify.RequestsFollowed])
		}
	}
}

// Le compagnon connaît léa comme administratrice : il peut lui rendre, parmi « les
// siennes », celles d'un autre compte.
func TestARequestOfAnotherAccountIsNeverOnesOwn(t *testing.T) {
	seedPushUser(t, true, true)
	seedMedia(t, `INSERT INTO users (id, username, password_hash) VALUES (2, 'paul', 'x')`)
	chooses(t, false)
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	hub.requests = filmOf(7, "paul", now, transferring("download", 40))
	tracker := newRequestTracker()
	for i := range 3 {
		if _, err := tracker.follow(context.Background(), 1, now.Add(time.Duration(i)*time.Minute)); err != nil {
			t.Fatal(err)
		}
	}
	if items := bellOfLea(t); len(items) != 0 || len(sent.messages) != 0 {
		t.Errorf("cloche : %+v, partis %q", items, sent.told())
	}

	// Un nom que personne ne porte ici est celui de léa chez le compagnon.
	sent.messages = nil
	hub.requests = filmOf(8, "Léa Martin", now, transferring("download", 40))
	for i := range 3 {
		if _, err := tracker.follow(context.Background(), 1, now.Add(time.Duration(3+i)*time.Minute)); err != nil {
			t.Fatal(err)
		}
	}
	if items := bellOfLea(t); len(items) != 1 {
		t.Errorf("sa demande : %+v", items)
	}
	if got := sent.told(); !slices.Equal(got, []string{"request_progress 40"}) {
		t.Errorf("partis %q", got)
	}
}

// Une demande de paul gardée pour la fin du film ne part plus si le groupe a
// changé entre-temps.
func TestWhatWaitedForSilenceFollowsTheGroupToo(t *testing.T) {
	seedPushUser(t, true, true)
	subscribeAndroid(t)
	sent, watching := captureNotices(t), true
	before := notices.Watching
	notices.Watching = func(int) bool { return watching }
	t.Cleanup(func() { notices.Watching = before })

	n := notify.Request(notify.RequestReady, notify.Title{Name: "Fight Club", MediaType: "movie", TMDBID: 550, Requester: "paul"},
		notify.RequestDetail{}, nil, time.Now())
	n.UserID = 1
	notices.Post(n)
	chooses(t, false)
	watching = false
	if err := notices.ReleaseHeld(); err != nil {
		t.Fatal(err)
	}
	if len(sent.messages) != 0 {
		t.Errorf("partis %q", sent.told())
	}
}
