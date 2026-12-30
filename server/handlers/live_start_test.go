package handlers

import (
	"context"
	"fmt"
	"net/http"
	"slices"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/notify"
	"project-player/server/push"
)

// followDownload suit un film qui se télécharge, sur un iPhone qui accepte les
// activités en direct ; shown : la carte lancée vient d'y arriver. Rend les
// cartes lancées et les messages partis.
func followDownload(t *testing.T, shown bool, before func()) ([]push.LiveCard, *sentMessages) {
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
	notices.StartLive = func(_ context.Context, _ push.Subscription, card push.LiveCard, _ time.Time) (bool, error) {
		cards = append(cards, card)
		return shown, nil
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
	cards, _ := followDownload(t, true, nil)
	if len(cards) == 0 {
		t.Fatal("aucune carte lancée")
	}
	if card := cards[0]; card.Title != "Fight Club" || card.Thread != "request:movie:550" ||
		card.PosterPath == nil || len(card.Steps) == 0 {
		t.Errorf("carte %+v", card)
	}
}

func TestAPausedPhoneGetsNoCard(t *testing.T) {
	cards, _ := followDownload(t, true, func() {
		seedMedia(t, `UPDATE push_subscriptions SET paused = 1`)
	})
	if len(cards) != 0 {
		t.Errorf("un téléphone coupé reçoit %d carte(s)", len(cards))
	}
}

// La carte éclaire déjà l'écran : la même chose n'arrive pas en notification.
// Le téléphone qui n'en a pas voulu, lui, la reçoit.
func TestTheCardComesInsteadOfTheNotice(t *testing.T) {
	for _, shown := range []bool{true, false} {
		_, sent := followDownload(t, shown, nil)
		last := sent.messages[len(sent.messages)-1]
		if told := last.Kind == "request_progress"; told == shown {
			t.Errorf("carte montrée = %v, dernier message %s", shown, last.Kind)
		}
	}
}

// « Votre demande est disponible » n'arrive qu'une fois : sur la carte.
func TestAReadyRequestIsAnnouncedOnTheCardOnly(t *testing.T) {
	for _, shown := range []bool{true, false} {
		_, _ = followDownload(t, shown, nil)
		sent := captureNotices(t)
		notice := notify.Request(notify.RequestReady, notify.Title{Name: "Fight Club", MediaType: "movie", TMDBID: 550}, notify.RequestDetail{}, nil, time.Now())
		notice.UserID, notice.OnCard = 1, map[string]bool{database.SessionTokenDigest(pushToken): shown}
		notices.Post(notice)
		if want := map[bool]int{true: 0, false: 1}[shown]; len(sent.messages) != want {
			t.Errorf("carte montrée = %v : %d notification(s), attendu %d", shown, len(sent.messages), want)
		}
		if kinds := bellKinds(t, 1); !slices.Contains(kinds, notify.RequestReady) {
			t.Error("la cloche a perdu la demande disponible")
		}
	}
}
