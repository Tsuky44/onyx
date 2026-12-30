package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"project-player/server/push"
)

// followDownload suit un film qui se télécharge, sur un iPhone qui accepte les
// activités en direct. Rend les cartes lancées et les messages partis.
func followDownload(t *testing.T, before func()) ([]push.LiveCard, *sentMessages) {
	t.Helper()
	seedPushUser(t, false, true)
	receiveEverything(t)
	now := time.Now()
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			at := now.UTC().Format(time.RFC3339)
			_, _ = fmt.Fprintf(w, `{"requests":[{"id":7,"mediaType":"movie","tmdbId":550,"title":"Fight Club","posterPath":"/f.jpg","seasons":[],
				"requester":"lea","requestedAt":%q,"updatedAt":%q,"status":"processing",
				"transfer":{"step":"download","state":"active","progress":10,"count":1}}],"nextBefore":null}`, at, at)
		},
		"GET /progress/550": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = fmt.Fprint(w, `{"transfers":[]}`)
		},
	})
	sent := captureNotices(t)
	var cards []push.LiveCard
	start := notices.StartLive
	notices.StartLive = func(_ context.Context, _ push.Subscription, card push.LiveCard, _ push.LiveState, _ time.Time) error {
		cards = append(cards, card)
		return nil
	}
	t.Cleanup(func() { notices.StartLive = start })
	subscribeNewApp(t)
	if before != nil {
		before()
	}
	tracker := newRequestTracker()
	for range 3 { // demandée, trouvée, premier pourcentage
		if _, err := tracker.follow(context.Background(), 1, now); err != nil {
			t.Fatal(err)
		}
	}
	return cards, sent
}

func TestADownloadStartsItsCardWithoutTheApp(t *testing.T) {
	cards, _ := followDownload(t, nil)
	if len(cards) == 0 {
		t.Fatal("aucune carte lancée")
	}
	if card := cards[0]; card.Title != "Fight Club" || card.Thread != "request:movie:550" ||
		card.PosterPath == nil || len(card.Steps) == 0 {
		t.Errorf("carte %+v", card)
	}
}

func TestAPausedPhoneGetsNoCard(t *testing.T) {
	cards, _ := followDownload(t, func() {
		seedMedia(t, `UPDATE push_subscriptions SET paused = 1`)
	})
	if len(cards) != 0 {
		t.Errorf("un téléphone coupé reçoit %d carte(s)", len(cards))
	}
}

// La carte éclaire déjà l'écran : sa notification ne sonne pas en plus.
func TestTheCardRingsInsteadOfTheNotice(t *testing.T) {
	_, sent := followDownload(t, func() {
		seedMedia(t, `INSERT INTO push_live_starts (session_token, user_id, thread, started_at)
			SELECT session_token, user_id, 'request:movie:550', 0 FROM push_subscriptions`)
	})
	last := sent.messages[len(sent.messages)-1]
	if last.Kind != "request_progress" || !last.Quiet {
		t.Errorf("dernier message %s, silencieux = %v", last.Kind, last.Quiet)
	}
}
