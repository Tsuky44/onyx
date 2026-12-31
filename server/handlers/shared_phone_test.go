package handlers

import (
	"context"
	"net/http"
	"slices"
	"strconv"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/notify"
	"project-player/server/push"
	"project-player/server/webpush"
)

// Deux administrateurs, léa et paul, sur le même téléphone (ADR
// 2026-12-31-fytroz-un-telephone-une-annonce).

// sharedPhones numérote les téléphones : le Center se souvient, d'un essai à
// l'autre, de qui a parlé sur chacun.
var sharedPhones int

// sharePhone abonne léa et paul ; open est le compte que l'app montre. Rend ce qui
// part, « compte sorte », et les comptes dont une carte se lance.
func sharePhone(t *testing.T, open int, paulPhone string) (told, cards *[]string) {
	t.Helper()
	seedPushUser(t, true, true)
	receiveEverything(t)
	seedMedia(t, `INSERT INTO users (id, username, password_hash, perm_manage_settings, perm_request_media) VALUES (2, 'paul', 'x', 1, 1)`)
	if err := storeSession(database.DB, "jeton-de-paul", 2); err != nil {
		t.Fatal(err)
	}
	keys, live := phone(), "https://"+push.RelayHost+"/v1/push/live"
	sharedPhones++
	for id, token := range map[int]string{1: pushToken, 2: "jeton-de-paul"} {
		name := "le-telephone"
		if id == 2 {
			name = paulPhone
		}
		if name != "" {
			name += strconv.Itoa(sharedPhones)
		}
		if err := push.Save(database.DB, push.Subscription{
			Session: database.SessionTokenDigest(token), UserID: id, Language: "fr", FollowsAccount: true,
			Background: id != open, LiveStart: &live, LiveDownloads: true, Phone: name,
			Device: webpush.Subscription{Endpoint: "https://" + push.RelayHost + "/v1/push/" + token, P256DH: keys.P256DH, Auth: keys.Auth},
		}); err != nil {
			t.Fatal(err)
		}
	}
	names := map[int]string{1: "lea", 2: "paul"}
	told, cards = &[]string{}, &[]string{}
	send, start := notices.Send, notices.StartLive
	notices.Send = func(to push.Subscription, message push.Message) {
		*told = append(*told, names[to.UserID]+" "+string(message.Kind))
	}
	notices.StartLive = func(_ context.Context, to push.Subscription, _ push.LiveCard, _ time.Time) (bool, error) {
		if !slices.Contains(*cards, names[to.UserID]) {
			*cards = append(*cards, names[to.UserID])
		}
		return true, nil
	}
	t.Cleanup(func() { notices.Send, notices.StartLive = send, start })
	return told, cards
}

// followFilm suit jusqu'au bout le film demandé par requester.
func followFilm(t *testing.T, requester string) {
	t.Helper()
	hub, now, tracker := startCompanion(t), time.Now(), newRequestTracker()
	for i, state := range []string{`"status":"processing"`, transferring("download", 10), transferring("download", 40),
		transferring("import", 50), `"status":"available"`} {
		hub.requests = filmOf(7, requester, now, state)
		for range 2 { // « trouvée », puis le pourcentage
			for _, userID := range []int{1, 2} {
				if _, err := tracker.follow(context.Background(), userID, now.Add(time.Duration(i)*time.Minute)); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
}

func from(told []string, name string) (out []string) {
	for _, line := range told {
		if len(line) > len(name) && line[:len(name)+1] == name+" " {
			out = append(out, line)
		}
	}
	return out
}

func TestOnePhoneHearsOfARequestFromOneAccount(t *testing.T) {
	for _, requester := range []string{"lea", "paul", "zoe"} {
		for open, name := range map[int]string{1: "lea", 2: "paul"} {
			told, cards := sharePhone(t, open, "le-telephone")
			followFilm(t, requester)
			if !slices.Equal(*cards, []string{name}) {
				t.Errorf("demande de %s, %s à l'écran : cartes de %q", requester, name, *cards)
			}
			if ready := name + " " + string(notify.RequestReady); !slices.Contains(*told, ready) {
				t.Errorf("demande de %s : pas de %q dans %q", requester, ready, *told)
			}
			for _, line := range *told {
				// Envoi et acceptation ne se disent qu'à qui demande : personne ne les
				// répète.
				if line != requester+" request_sent" && line != requester+" request_approved" && len(from([]string{line}, name)) == 0 {
					t.Errorf("demande de %s, %s à l'écran : %q en trop", requester, name, line)
				}
			}
			// La cloche de chacun, elle, ne perd rien.
			for id := range 2 {
				if kinds := bellKinds(t, id+1); !slices.Contains(kinds, notify.RequestReady) {
					t.Errorf("cloche du compte %d : %q", id+1, kinds)
				}
			}
		}
	}
}

func TestTwoPhonesEachHearOfTheRequest(t *testing.T) {
	for _, other := range []string{"un-autre", ""} {
		told, cards := sharePhone(t, 1, other)
		followFilm(t, "zoe")
		if len(*cards) != 2 || len(from(*told, "paul")) == 0 || len(from(*told, "lea")) == 0 {
			t.Errorf("téléphone %q : cartes %q, messages %q", other, *cards, *told)
		}
	}
}

// Vue pour la première fois en plein téléchargement, puis suivie par l'autre
// compte devenu celui de l'écran : le premier qui l'a montrée la finit, seul.
func TestSwitchingAccountsDoesNotPassTheDownloadOn(t *testing.T) {
	told, _ := sharePhone(t, 1, "le-telephone")
	hub, now, tracker := startCompanion(t), time.Now(), newRequestTracker()
	for i, state := range []string{transferring("download", 10), transferring("download", 40), `"status":"available"`} {
		if i == 1 {
			seedMedia(t, `UPDATE push_subscriptions SET background = (user_id = 1)`)
		}
		hub.requests = filmOf(7, "zoe", now, state)
		for range 2 {
			for _, userID := range []int{1, 2} {
				if _, err := tracker.follow(context.Background(), userID, now.Add(time.Duration(i)*time.Minute)); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
	if len(from(*told, "paul")) != 0 || !slices.Contains(*told, "lea request_ready") {
		t.Errorf("messages %q", *told)
	}
}

// Changer de compte pendant un téléchargement n'allume pas une seconde carte.
func TestTheAccountWithTheCardKeepsIt(t *testing.T) {
	_, cards := sharePhone(t, 2, "le-telephone")
	seedMedia(t, `INSERT INTO push_live_starts (session_token, user_id, thread, started_at) VALUES (?, 1, ?, ?)`,
		database.SessionTokenDigest(pushToken), push.Downloads, time.Now().Unix())
	followFilm(t, "zoe")
	if !slices.Equal(*cards, []string{"lea"}) {
		t.Errorf("cartes de %q", *cards)
	}
}

// Un téléphone coupé pour un compte écoute encore l'autre.
func TestAPausedAccountLeavesTheOtherSpeak(t *testing.T) {
	told, cards := sharePhone(t, 1, "le-telephone")
	seedMedia(t, `UPDATE push_subscriptions SET paused = 1 WHERE user_id = 1`)
	followFilm(t, "zoe")
	if !slices.Equal(*cards, []string{"paul"}) || len(from(*told, "lea")) != 0 {
		t.Errorf("cartes %q, messages %q", *cards, *told)
	}
}

func TestANewRequestIsToldOncePerPhone(t *testing.T) {
	for requester, want := range map[string][]string{"zoe": {"lea new_request"}, "lea": nil} {
		told, _ := sharePhone(t, 1, "le-telephone")
		for _, admin := range []int{2, 1} {
			if admin == 1 && requester == "lea" {
				continue // le compagnon ne lui rend pas sa propre demande
			}
			notice := notify.ForAdmin(requester, notify.Title{Name: "Fight Club", MediaType: "movie", TMDBID: 550}, 9, []int{7}, false)
			notice.UserID = admin
			notices.Post(notice)
		}
		if !slices.Equal(*told, want) {
			t.Errorf("demande de %s : %q", requester, *told)
		}
	}
}

func TestTheAppNamesItsPhone(t *testing.T) {
	seedPushUser(t, true, true)
	body := phone()
	body.Phone = "le-telephone"
	if recorder := pushCall(t, savePush, http.MethodPut, body); recorder.Code != http.StatusNoContent {
		t.Fatalf("HTTP %d", recorder.Code)
	}
	if subs, err := push.DevicesOf(database.DB, 1); err != nil || len(subs) != 1 || subs[0].Phone != "le-telephone" {
		t.Errorf("%+v, %v", subs, err)
	}
}
