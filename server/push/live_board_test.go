package push

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"
)

const dune = "request:movie:438631"

func onCard(t *testing.T) (*Sender, *fakeRelay, time.Time) {
	t.Helper()
	db, now := openDB(t), time.Now()
	sender, relay := liveSender(t, db)
	iphone(t, db)
	if err := SaveLive(db, "a", 1, Downloads, relayBase+"card", now); err != nil {
		t.Fatal(err)
	}
	return sender, relay, now
}

func (f *fakeRelay) last(t *testing.T) LiveState {
	t.Helper()
	if len(f.bodies) == 0 {
		t.Fatal("rien n'est parti")
	}
	raw, _ := json.Marshal(f.bodies[len(f.bodies)-1])
	var state LiveState
	if err := json.Unmarshal(raw, &state); err != nil {
		t.Fatal(err)
	}
	return state
}

func TestOneCardShowsEveryDownload(t *testing.T) {
	sender, relay, now := onCard(t)
	eta, later := now.Unix()+60, now.Unix()+600
	if shown := follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download", Progress: 40, ETA: &eta}, now); !shown["a"] {
		t.Error("le téléphone qui montre la carte n'est pas rendu")
	}
	follow(t, sender, dune, LiveState{Event: "update", Step: "download", Progress: 20, ETA: &later}, now.Add(time.Second))
	state := relay.last(t)
	if len(relay.bodies) != 2 || len(state.Items) != 2 || state.Progress != 30 || state.ETA == nil || *state.ETA != later {
		t.Fatalf("%d envois, état %+v", len(relay.bodies), state)
	}
	phone, _, err := Of(sender.db(), "a")
	if err != nil || state.Items[0].ID != liveID(phone.Device.Auth, liveCard.Thread) {
		t.Errorf("code %q (%v)", state.Items[0].ID, err)
	}
	if raw, _ := json.Marshal(relay.bodies); strings.Contains(string(raw), "request") || strings.Contains(string(raw), "438631") {
		t.Errorf("le relais lit ce qui est demandé : %s", raw)
	}
}

// Une demande finie sonne et reste sur la carte tant que l'autre avance ; la
// carte ne finit qu'avec la dernière, après l'avoir montrée.
func TestTheCardEndsWithItsLastDownload(t *testing.T) {
	sender, relay, now := onCard(t)
	follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download", Progress: 90}, now)
	follow(t, sender, dune, LiveState{Event: "update", Step: "download", Progress: 50}, now)
	follow(t, sender, liveCard.Thread, LiveState{Event: "end", Step: "ready", Progress: 100}, now)
	state := relay.last(t)
	if state.Event != "update" || state.Step != "download" || state.Alert != "ready" || state.Items[1].Step != "ready" {
		t.Fatalf("une demande finie sur deux : %+v", state)
	}
	closing := func(at time.Time) {
		if err := sender.CloseLive(context.Background(), at); err != nil {
			t.Fatal(err)
		}
	}
	sent := len(relay.bodies)
	closing(now.Add(time.Hour))
	if len(relay.bodies) != sent {
		t.Fatal("la carte finit avant la seconde demande")
	}
	follow(t, sender, dune, LiveState{Event: "end", Step: "ready", Progress: 100}, now)
	if state := relay.last(t); state.Event != "update" || state.Step != "ready" || state.Alert != "ready" {
		t.Fatalf("tout est fini : %+v", state)
	}
	closing(now)
	if relay.last(t).Event == "end" {
		t.Fatal("« Disponible » n'a pas le temps de se lire dans la Dynamic Island")
	}
	// Le relais ne répond pas : la fin se retente.
	relay.status = http.StatusServiceUnavailable
	closing(now.Add(liveFarewell))
	relay.status = http.StatusCreated
	sent = len(relay.bodies)
	closing(now.Add(2 * liveFarewell))
	if state := relay.last(t); len(relay.bodies) != sent+1 || state.Event != "end" || state.Step != "ready" || state.Alert != "" {
		t.Fatalf("fin : %+v", state)
	}
	closing(now.Add(3 * liveFarewell))
	if len(relay.bodies) != sent+1 {
		t.Error("la carte finit deux fois")
	}
}

func TestACancelledDownloadLeavesTheCard(t *testing.T) {
	sender, relay, now := onCard(t)
	follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download", Progress: 10}, now)
	follow(t, sender, dune, LiveState{Event: "update", Step: "stalled", Progress: 20}, now)
	keep := func(threads ...string) {
		if err := sender.KeepLive(context.Background(), 1, threads); err != nil {
			t.Fatal(err)
		}
	}
	keep(liveCard.Thread, dune)
	if len(relay.bodies) != 2 {
		t.Fatal("rien n'a changé, et un envoi part")
	}
	keep(dune)
	if state := relay.last(t); state.Event != "update" || len(state.Items) != 1 || state.Step != "stalled" {
		t.Fatalf("après une annulation : %+v", state)
	}
	keep()
	if state := relay.last(t); state.Event != "end" || state.Step != "none" || len(state.Items) != 0 {
		t.Fatalf("plus rien à suivre : %+v", state)
	}
}

// La demande a avancé avant que le téléphone ne donne l'adresse de sa carte.
func TestANewAddressGetsTheCurrentStep(t *testing.T) {
	db, now := openDB(t), time.Now()
	sender, relay := liveSender(t, db)
	iphone(t, db)
	catchUp := func() {
		if err := sender.CatchUpLive(context.Background(), 1); err != nil {
			t.Fatal(err)
		}
	}
	if err := SaveLive(db, "a", 1, Downloads, relayBase+"card", now); err != nil {
		t.Fatal(err)
	}
	catchUp()
	if len(relay.bodies) != 0 {
		t.Fatal("un envoi sans rien à montrer")
	}
	follow(t, sender, dune, LiveState{Event: "update", Step: "import", Progress: 100}, now)
	catchUp()
	if state := relay.last(t); len(relay.bodies) != 2 || state.Step != "import" || state.Alert != "" {
		t.Errorf("état %+v", state)
	}
}

// Le silence de nuit vaut aussi pour la carte.
func TestAHushedEndDoesNotRing(t *testing.T) {
	sender, relay, now := onCard(t)
	if _, err := sender.FollowLive(context.Background(), 1,
		LiveNews{Thread: dune, State: LiveState{Event: "end", Step: "ready", Progress: 100}}, now); err != nil {
		t.Fatal(err)
	}
	if relay.last(t).Alert != "" {
		t.Error("la carte sonne malgré le silence")
	}
}

func TestALongListKeepsWhatMoves(t *testing.T) {
	items := []LiveItem{{ID: "fini", Step: "ready", Progress: 100, done: new(int64)}}
	for _, id := range []string{"1", "2", "3", "4", "5"} {
		items = append(items, LiveItem{ID: id, Step: "download"})
	}
	board := boardOf(items)
	if len(board.Items) != maxLiveItems || board.More != 2 || board.Items[0].ID != "1" {
		t.Errorf("carte %+v", board)
	}
}

// Le même code que testARequestHasTheNameTheServerGivesIt
// (packages/onyx_push/tool/ios_core) : l'affiche se retrouve par lui.
func TestTheLiveIDIsTheOneThePhoneComputes(t *testing.T) {
	if id := liveID("BTBZMqHH6r4Tts7J_aSIgg", "request:movie:603"); id != "aw-wCZqqHxsr" {
		t.Errorf("code %q", id)
	}
}

// Le titre voyage chiffré : la carte le montre même pour une demande arrivée
// après elle, que nulle notification n'a apportée au téléphone.
func TestEveryLineCarriesItsSealedTitle(t *testing.T) {
	open := func(sealed string) liveTitle {
		t.Helper()
		key := hmac.New(sha256.New, []byte(deviceAuth))
		key.Write([]byte("live card"))
		block, err := aes.NewCipher(key.Sum(nil))
		if err != nil {
			t.Fatal(err)
		}
		box, err := cipher.NewGCMWithRandomNonce(block)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := base64.RawURLEncoding.DecodeString(sealed)
		if err != nil {
			t.Fatal(err)
		}
		plain, err := box.Open(nil, nil, raw, nil)
		if err != nil {
			t.Fatal(err)
		}
		var title liveTitle
		if err := json.Unmarshal(plain, &title); err != nil {
			t.Fatal(err)
		}
		return title
	}
	sender, relay, now := onCard(t)
	follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download"}, now)
	if title := open(relay.last(t).Items[0].Card); title.Title != liveCard.Title || len(title.Steps) != 1 || title.Steps[0][1] != "20:41" {
		t.Errorf("seule : %+v", title)
	}
	follow(t, sender, dune, LiveState{Event: "update", Step: "download"}, now)
	for _, item := range relay.last(t).Items {
		if title := open(item.Card); title.Title != liveCard.Title || title.Steps != nil {
			t.Errorf("à plusieurs : %+v", title)
		}
	}
}

// Une app d'avant garde une carte par demande, et n'en reçoit pas du serveur.
func TestAnOlderAppIsNotGivenTheCommonCard(t *testing.T) {
	db := openDB(t)
	sender, relay := liveSender(t, db)
	phone := iphone(t, db)
	phone.LiveDownloads = false
	save(t, db, phone)
	startLive(t, sender, phone, time.Now())
	if len(relay.bodies) != 0 {
		t.Error("carte lancée sur une app qui ne sait pas la lire")
	}
	if err := SaveLive(db, "a", 1, dune, relayBase+"old", time.Now()); err != nil {
		t.Fatal(err)
	}
	follow(t, sender, dune, LiveState{Event: "update", Step: "download", Progress: 12}, time.Now())
	if state := relay.last(t); len(state.Items) != 0 || state.Progress != 12 {
		t.Errorf("état %+v", state)
	}
}
