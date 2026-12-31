package handlers

import (
	"context"
	"slices"
	"testing"
	"time"

	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/notify"
)

// Un film encore au cinéma se recherche chaque jour, et chaque jour rien ne sort :
// une seule notification le dit (ADR 2026-12-31-fytroz-sans-version-une-seule-annonce).

const (
	searching  = `"status":"processing"`
	noVersion  = `"status":"processing","waiting":{"message":"Aucune release","releaseDate":null,"nextAttemptAt":"2027-01-01T08:00:00Z"}`
	notYetOut  = `"status":"processing","awaitingRelease":true,"waiting":{"message":"Pas sorti","releaseDate":null,"nextAttemptAt":null}`
	dayBetween = 24 * time.Hour
)

// followDays relève la demande de léa une fois par jour, dans ces états.
func followDays(t *testing.T, hub *companionOf, tracker *requestTracker, start time.Time, states ...string) {
	t.Helper()
	for i, state := range states {
		hub.requests = filmOf(7, "lea", start, state)
		if _, err := tracker.follow(context.Background(), 1, start.Add(time.Duration(i)*dayBetween)); err != nil {
			t.Fatal(err)
		}
	}
}

func countTold(sent *sentMessages, kinds ...notify.Kind) int {
	n := 0
	for _, message := range sent.messages {
		if slices.Contains(kinds, notify.Kind(message.Kind)) {
			n++
		}
	}
	return n
}

func TestAFilmWithoutAVersionIsToldOnce(t *testing.T) {
	seedPushUser(t, true, true)
	receiveEverything(t)
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	tracker := newRequestTracker()
	followDays(t, hub, tracker, now, searching, noVersion, searching, noVersion, notYetOut, searching, noVersion)
	if got := countTold(sent, notify.RequestNotFound, notify.RequestWaiting); got != 1 {
		t.Errorf("%d annonces, attendu 1 : %q", got, sent.told())
	}
	if got := countTold(sent, notify.RequestApproved); got > 1 {
		t.Errorf("acceptée %d fois : %q", got, sent.told())
	}

	// MediaHub redit « acceptée » à chaque recherche : ce n'est pas une décision.
	watch := newRequestUpdateWatch(time.Hour)
	before := len(sent.messages)
	watch.observe(mediahub.RequestEventData{PreviousStatus: "pending", Request: mediahub.Request{
		ID: 7, MediaType: "movie", TMDBID: 550, Title: "Fight Club", Status: "processing", Requester: "lea",
	}})
	for key := range watch.pending {
		watch.flush(key)
	}
	if len(sent.messages) != before {
		t.Errorf("redit : %q", sent.told()[before:])
	}

	// Une version, enfin : ça, c'est une nouvelle. La perdre n'en est pas une.
	followDays(t, hub, tracker, now, transferring("download", 40), noVersion)
	if countTold(sent, notify.RequestFound) != 1 || countTold(sent, notify.RequestNotFound, notify.RequestWaiting) != 1 {
		t.Errorf("après une version : %q", sent.told())
	}
}

// Un groupe qui ne reçoit que « aucune version » l'apprend, même si le film était
// d'abord « pas encore sorti ».
func TestTheOneAnnouncementIsOneTheGroupReceives(t *testing.T) {
	seedPushUser(t, true, true)
	receiveEverything(t)
	refuses(t, notify.RequestWaiting)
	groups, err := notices.Groups([]int{1})
	if err != nil {
		t.Fatal(err)
	}
	mine := groups[slices.IndexFunc(groups, func(g notify.Group) bool { return !g.IsDefault })]
	mine.Kinds[notify.RequestNotFound] = true
	if _, err := notices.SaveGroup(mine); err != nil {
		t.Fatal(err)
	}
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	followDays(t, hub, newRequestTracker(), now, notYetOut, noVersion, searching, noVersion)
	if got := countTold(sent, notify.RequestNotFound); got != 1 {
		t.Errorf("%d annonces, attendu 1 : %q", got, sent.told())
	}
}

// Des mois séparent le cinéma de la sortie numérique : la ligne quitte la cloche,
// mais la demande reste suivie jusqu'à sa version.
func TestALongWaitLeavesTheBellButIsStillFollowed(t *testing.T) {
	seedPushUser(t, true, true)
	receiveEverything(t)
	hub, now := startCompanion(t), time.Now()
	followDays(t, hub, newRequestTracker(), now, noVersion)
	for _, c := range []struct {
		days     int
		followed bool
	}{{notify.InboxDays + 1, true}, {notify.WaitDays + 1, false}} {
		seedMedia(t, `UPDATE notification_inbox SET updated_at = ?`, now.AddDate(0, 0, -c.days).Unix())
		if err := notices.Prune(now); err != nil {
			t.Fatal(err)
		}
		bell, err := notices.BellOf(1, i18n.Default, time.UTC)
		if err != nil || len(bell.Items) != 0 {
			t.Errorf("après %d jours, cloche : %+v, %v", c.days, bell.Items, err)
		}
		users, err := openRequestUsers()
		if err != nil || (len(users) == 1) != c.followed {
			t.Errorf("après %d jours, suivis : %v, %v", c.days, users, err)
		}
	}
}
