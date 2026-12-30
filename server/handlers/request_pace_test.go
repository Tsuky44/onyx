package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/notify"
)

// filmOnItsWay est un compagnon qui suit une seule demande de léa.
type filmOnItsWay struct {
	// state est l'état du lot, tel que MediaHub l'écrit.
	state string
	// asked compte les relevés.
	asked int
	// down : MediaHub ne répond plus.
	down bool
	// during s'exécute pendant qu'on lit l'avancement.
	during func()
}

func (f *filmOnItsWay) downloading(percent int) {
	f.state = fmt.Sprintf(`"status":"processing","transfer":{"step":"download","state":"active","progress":%d,"count":1}`, percent)
}

func startFilm(t *testing.T) *filmOnItsWay {
	t.Helper()
	film, at := &filmOnItsWay{}, time.Now().UTC().Format(time.RFC3339)
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			film.asked++
			if film.down {
				w.WriteHeader(http.StatusBadGateway)
				return
			}
			_, _ = fmt.Fprintf(w, `{"requests":[{"id":7,"mediaType":"movie","tmdbId":550,"title":"Fight Club","posterPath":"/f.jpg","seasons":[],
				"requester":"lea","requestedAt":%q,"updatedAt":%q,%s}],"nextBefore":null}`, at, at, film.state)
		},
		"GET /progress/550": func(w http.ResponseWriter, _ *http.Request) {
			if film.during != nil {
				film.during()
			}
			_, _ = fmt.Fprint(w, `{"transfers":[]}`)
		},
	})
	return film
}

// subscribeAndroid abonne un téléphone qui sait suivre chaque pourcentage.
func subscribeAndroid(t *testing.T) {
	t.Helper()
	body := phone()
	body.FollowsAccount, body.LiveProgress = true, true
	if recorder := pushCall(t, savePush, http.MethodPut, body); recorder.Code != http.StatusNoContent {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

// told résume les messages partis : la sorte, le pourcentage, et comment.
func (s *sentMessages) told() []string {
	out := []string{}
	for _, message := range s.messages {
		line := string(message.Kind)
		if message.Progress != nil {
			line += fmt.Sprintf(" %d", *message.Progress)
		}
		switch {
		case message.Passing:
			line += " au passage"
		case message.Quiet:
			line += " sans bruit"
		}
		out = append(out, line)
	}
	return out
}

// La barre sautait de cinq points toutes les vingt secondes (2026-12-30). Une app
// d'avant garde ces paliers : elle ramènerait à chaque fois une notification
// balayée.
func TestEveryPercentReachesThePhonesThatFollowIt(t *testing.T) {
	for name, c := range map[string]struct {
		subscribe func(*testing.T)
		want      []string
	}{
		"Android à jour": {subscribeAndroid, []string{
			"request_progress 10", "request_progress 12 au passage", "request_progress 30 au passage", "request_progress 31 sans bruit",
		}},
		"app d'avant": {subscribeNewApp, []string{"request_progress 10", "request_progress 31 sans bruit"}},
	} {
		t.Run(name, func(t *testing.T) {
			seedPushUser(t, false, true)
			film, sent := startFilm(t), captureNotices(t)
			c.subscribe(t)
			tracker, start := newRequestTracker(), time.Now()
			follow := func(percent int, after time.Duration) {
				t.Helper()
				film.downloading(percent)
				pace, err := tracker.follow(context.Background(), 1, start.Add(after))
				if err != nil || pace != requestLiveInterval {
					t.Fatalf("%d %% : relu dans %v, %v", percent, pace, err)
				}
			}
			bell := func() (int64, int) {
				t.Helper()
				bell, err := notices.BellOf(1, i18n.Default, time.UTC)
				if err != nil || len(bell.Items) != 1 || bell.Items[0].Progress == nil {
					t.Fatalf("cloche : %+v, %v", bell.Items, err)
				}
				return bell.Revision, *bell.Items[0].Progress
			}
			follow(10, 0)
			revision, _ := bell()
			follow(12, 4*time.Second)
			follow(12, 8*time.Second) // rien n'a bougé
			follow(30, 12*time.Second)
			if now, percent := bell(); now != revision || percent != 10 {
				t.Errorf("la cloche est réécrite entre deux paliers : révision %d puis %d, %d %%", revision, now, percent)
			}
			follow(31, 24*time.Second)
			if _, percent := bell(); percent != 31 {
				t.Errorf("la cloche en est à %d %%", percent)
			}
			if got := sent.told(); !slices.Equal(got, c.want) {
				t.Errorf("partis %q, attendu %q", got, c.want)
			}
		})
	}
}

// Un petit film était arrivé avant sa première notification : « trouvée », que
// presque aucun groupe ne reçoit, prenait un relevé pour rien.
func TestTheFirstPercentDoesNotWaitForAnUnheardStep(t *testing.T) {
	for name, c := range map[string]struct {
		everything bool
		want       string
	}{
		"groupe par défaut":      {false, "request_progress 3"},
		"groupe qui reçoit tout": {true, "request_found"},
	} {
		t.Run(name, func(t *testing.T) {
			seedPushUser(t, false, true)
			if c.everything {
				receiveEverything(t)
			}
			film, sent := startFilm(t), captureNotices(t)
			subscribeAndroid(t)
			film.downloading(3)
			pace, err := newRequestTracker().follow(context.Background(), 1, time.Now())
			if err != nil || pace != requestLiveInterval {
				t.Fatalf("relu dans %v, %v", pace, err)
			}
			if got := sent.told(); len(got) == 0 || got[len(got)-1] != c.want {
				t.Errorf("partis %q, attendu %q à la fin", got, c.want)
			}
		})
	}
}

// Chaque compte a son échéance : celui qui télécharge ne fait pas relire les
// autres toutes les quatre secondes.
func TestTheTrackerWaitsAsLongAsNothingMoves(t *testing.T) {
	seedPushUser(t, false, true)
	film := startFilm(t)
	tracker, now := newRequestTracker(), time.Now()
	check := func(want time.Duration, asked int) {
		t.Helper()
		if got := tracker.check(context.Background(), now); got != want {
			t.Errorf("prochain relevé dans %v, attendu %v", got, want)
		}
		if film.asked != asked {
			t.Errorf("%d relevé(s), attendu %d", film.asked, asked)
		}
	}
	check(requestTrackInterval, 0) // personne n'attend rien

	film.state = `"status":"pending"`
	tracker.stirred <- 1 // un second titre demandé pendant qu'on attendait
	tracker.approach(1, now)
	if len(tracker.stirred) != 0 {
		t.Error("le compte serait relu deux fois de suite")
	}
	check(requestLiveInterval, 1)
	check(requestLiveInterval, 1) // pas encore son heure
	now = now.Add(requestNearFor)
	check(requestTrackInterval, 2)

	film.downloading(10)
	now = now.Add(requestTrackInterval)
	check(requestLiveInterval, 3)
	film.down = true
	now = now.Add(requestLiveInterval)
	check(requestSlowInterval, 4) // en panne : pas de relevés à vide

	film.down, film.state = false, `"status":"available"`
	now = now.Add(requestSlowInterval)
	tracker.approach(1, now)
	check(requestTrackInterval, 5)
	if len(tracker.near) != 0 {
		t.Error("une demande finie est encore suivie de près")
	}
}

// « Disponible » arrive par un évènement pendant que le relevé lit encore
// « 98 % » : écrit après, il laisserait la barre pour toujours.
func TestALateReadingDoesNotUndoTheEnd(t *testing.T) {
	seedPushUser(t, false, true)
	film, sent := startFilm(t), captureNotices(t)
	subscribeAndroid(t)
	tracker, now := newRequestTracker(), time.Now()
	film.downloading(90)
	if _, err := tracker.follow(context.Background(), 1, now); err != nil {
		t.Fatal(err)
	}
	film.downloading(98)
	film.during = func() {
		ready := notify.Request(notify.RequestReady, notify.Title{Name: "Fight Club", MediaType: "movie", TMDBID: 550}, notify.RequestDetail{}, nil, now)
		ready.UserID, ready.RequestIDs = 1, []int{7}
		notices.Post(ready)
	}
	if _, err := tracker.follow(context.Background(), 1, now.Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	if got, want := sent.told(), []string{"request_progress 90", "request_ready"}; !slices.Equal(got, want) {
		t.Errorf("partis %q, attendu %q", got, want)
	}
	if kinds := bellKinds(t, 1); !slices.Equal(kinds, []notify.Kind{notify.RequestReady}) {
		t.Errorf("cloche : %v", kinds)
	}
}

// Le relevé d'une minute n'attend pas la suite : l'évènement le réveille.
func TestAnEventStirsTheTracker(t *testing.T) {
	seedPushUser(t, false, true)
	before := requestTrack
	requestTrack = newRequestTracker()
	t.Cleanup(func() { requestTrack = before })
	for name, want := range map[string]int{mediahub.EventCreated: 1, mediahub.EventStatusChanged: 1, mediahub.EventDeleted: 0} {
		data, err := json.Marshal(statusChange("Lea", "approved", "processing", 1, ""))
		if err != nil {
			t.Fatal(err)
		}
		if err := applyMediaHubEvent(mediahub.Event{Event: name, Data: data}); err != nil {
			t.Fatal(err)
		}
		if got := len(requestTrack.stirred); got != want {
			t.Errorf("%s : %d compte(s) à relire, attendu %d", name, got, want)
		}
		for len(requestTrack.stirred) > 0 {
			if userID := <-requestTrack.stirred; userID != 1 {
				t.Errorf("%s : compte %d", name, userID)
			}
		}
	}
}

// L'app dit elle-même qu'elle sait suivre : une réinscription sans ce champ, par
// une app d'avant, le retire.
func TestThePhoneSaysWhetherItFollowsEveryPercent(t *testing.T) {
	seedPushUser(t, false, true)
	for _, c := range []struct {
		subscribe func(*testing.T)
		want      int
	}{{subscribeAndroid, 1}, {subscribeNewApp, 0}} {
		c.subscribe(t)
		var got int
		if err := database.DB.QueryRow(`SELECT live_progress FROM push_subscriptions`).Scan(&got); err != nil || got != c.want {
			t.Errorf("enregistré %d, attendu %d (%v)", got, c.want, err)
		}
	}
}
