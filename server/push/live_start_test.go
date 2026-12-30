package push

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"project-player/server/webpush"
)

const relayBase = "https://" + RelayHost + "/v1/push/"

// fakeRelay tient lieu de relais : ce qu'il a reçu, et ce qu'il répond.
type fakeRelay struct {
	status int
	bodies []map[string]any
	urgent []string
}

func (f *fakeRelay) RoundTrip(r *http.Request) (*http.Response, error) {
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	body := map[string]any{}
	if err := json.Unmarshal(raw, &body); err != nil {
		return nil, err
	}
	f.bodies, f.urgent = append(f.bodies, body), append(f.urgent, r.Header.Get("Urgency"))
	return &http.Response{StatusCode: f.status, Body: io.NopCloser(bytes.NewReader(nil)), Request: r}, nil
}

func liveSender(t *testing.T, db *sql.DB) (*Sender, *fakeRelay) {
	t.Helper()
	key, err := webpush.NewKey()
	if err != nil {
		t.Fatal(err)
	}
	relay := &fakeRelay{status: http.StatusCreated}
	return NewSender(func() *sql.DB { return db }, func() (*webpush.Key, error) { return key, nil },
		&http.Client{Transport: relay}), relay
}

func iphone(t *testing.T, db *sql.DB) Subscription {
	t.Helper()
	start := relayBase + "start"
	phone := device("a", 1, relayBase+"notices")
	phone.LiveStart, phone.LiveDownloads = &start, true
	save(t, db, phone)
	return phone
}

var liveCard = LiveCard{Thread: "request:movie:603", Title: "Les Marées noires", Steps: []Step{{Label: "Demandée", At: "20:41"}}}

func startLive(t *testing.T, s *Sender, to Subscription, now time.Time) {
	t.Helper()
	if _, err := s.StartLive(context.Background(), to, liveCard, now); err != nil {
		t.Fatal(err)
	}
}

// follow fait avancer une demande du compte 1.
func follow(t *testing.T, s *Sender, thread string, state LiveState, now time.Time) map[string]bool {
	t.Helper()
	shown, err := s.FollowLive(context.Background(), 1, LiveNews{
		Thread: thread, State: state, Cards: map[string]LiveCard{"fr": liveCard}, Rings: true, Urgent: true,
	}, now)
	if err != nil {
		t.Fatal(err)
	}
	return shown
}

func startAddress(t *testing.T, db *sql.DB) string {
	t.Helper()
	found, ok, err := Of(db, "a")
	if err != nil || !ok {
		t.Fatalf("abonnement perdu : %v", err)
	}
	return *found.LiveStart
}

// Balayée, une carte ne revient pas au relevé suivant ; une fois tout fini, la
// demande suivante a la sienne.
func TestALiveCardStartsOncePerDownload(t *testing.T) {
	db, now := openDB(t), time.Now()
	sender, relay := liveSender(t, db)
	phone := iphone(t, db)
	startLive(t, sender, phone, now)
	startLive(t, sender, phone, now)
	if len(relay.bodies) != 1 {
		t.Fatalf("%d lancements, attendu 1", len(relay.bodies))
	}
	follow(t, sender, liveCard.Thread, LiveState{Event: "end", Step: "ready", Progress: 100}, now)
	if err := sender.CloseLive(context.Background(), now.Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	startLive(t, sender, phone, now)
	if len(relay.bodies) != 2 {
		t.Error("la demande suivante n'a pas sa carte")
	}
}

func TestTheRelayNeverReadsTheTitleOfALiveCard(t *testing.T) {
	db := openDB(t)
	sender, relay := liveSender(t, db)
	phone := iphone(t, db)
	follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download", Progress: 5}, time.Now())
	startLive(t, sender, phone, time.Now())
	sent, _ := json.Marshal(relay.bodies[0])
	if strings.Contains(string(sent), "Mar") || strings.Contains(string(sent), "603") {
		t.Errorf("le titre part en clair : %s", sent)
	}
	if relay.bodies[0]["event"] != "start" || relay.bodies[0]["step"] != "download" {
		t.Errorf("envoi %s", sent)
	}
	sealed, err := base64.RawURLEncoding.DecodeString(relay.bodies[0]["sealed"].(string))
	if err != nil || len(sealed) < 100 {
		t.Errorf("carte illisible : %v", err)
	}
}

func TestAVeryLongCardStillFits(t *testing.T) {
	db := openDB(t)
	sender, relay := liveSender(t, db)
	card := liveCard
	card.Title = strings.Repeat("é", 300)
	for range 40 {
		card.Steps = append(card.Steps, Step{Label: strings.Repeat("é", 40), State: "todo"})
	}
	phone := iphone(t, db)
	for i := range 9 {
		news := LiveNews{Thread: liveCard.Thread + string(rune('a'+i)), Cards: map[string]LiveCard{"fr": card},
			State: LiveState{Event: "update", Step: "download", Progress: 50}}
		if _, err := sender.FollowLive(context.Background(), 1, news, time.Now()); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := sender.StartLive(context.Background(), phone, card, time.Now()); err != nil {
		t.Fatal(err)
	}
	// Le relais refuse au-delà de 3 072 octets (MAX_MESSAGE).
	if sent, _ := json.Marshal(relay.bodies[0]); len(sent) > 3072 {
		t.Errorf("%d octets", len(sent))
	}
}

// La carte que l'app a lancée compte aussi, même balayée depuis.
func TestACardStartedByTheAppIsNotStartedAgain(t *testing.T) {
	db, now := openDB(t), time.Now()
	sender, relay := liveSender(t, db)
	phone := iphone(t, db)
	if err := SaveLive(db, "a", 1, Downloads, relayBase+"card", now); err != nil {
		t.Fatal(err)
	}
	relay.status = http.StatusGone
	if shown := follow(t, sender, liveCard.Thread, LiveState{Event: "update", Step: "download"}, now); len(shown) != 0 {
		t.Error("une carte balayée passe pour lue")
	}
	relay.bodies = nil
	startLive(t, sender, phone, now)
	if len(relay.bodies) != 0 {
		t.Error("une carte balayée revient")
	}
}

func TestOnlyARefusalForgetsTheStartAddress(t *testing.T) {
	for status, kept := range map[int]bool{
		http.StatusServiceUnavailable: true, http.StatusTooManyRequests: true,
		http.StatusGone: false, http.StatusBadRequest: false, http.StatusBadGateway: false,
	} {
		db := openDB(t)
		sender, relay := liveSender(t, db)
		phone := iphone(t, db)
		relay.status = status
		startLive(t, sender, phone, time.Now())
		if got := startAddress(t, db) != ""; got != kept {
			t.Errorf("HTTP %d : adresse gardée = %v, attendu %v", status, got, kept)
		}
		// Ce qui n'est pas parti n'a pas fait taire la notification.
		if started, err := liveAwaited(db, "a", time.Now()); err != nil || started {
			t.Errorf("HTTP %d : carte notée comme lancée (%v)", status, err)
		}
	}
}

func TestTheCodeOfACardGivesOnlyThatCard(t *testing.T) {
	db, now := openDB(t), time.Now()
	if _, err := db.Exec(`INSERT INTO push_live_starts (session_token, user_id, thread, code_hash, started_at) VALUES
		('a', 1, 'request:movie:603', ?, ?), ('b', 1, 'request:movie:603', NULL, ?)`,
		codeHash("bon"), now.Unix(), now.Unix()); err != nil {
		t.Fatal(err)
	}
	for _, code := range []string{"", "mauvais"} {
		if _, err := ClaimLive(db, code, relayBase+"card", now); !errors.Is(err, ErrUnknownCode) {
			t.Errorf("code %q : %v", code, err)
		}
	}
	if _, err := ClaimLive(db, "bon", "https://192.168.1.10/x", now); !errors.Is(err, ErrForeignHost) {
		t.Errorf("adresse du réseau local : %v", err)
	}
	if _, err := ClaimLive(db, "bon", relayBase+"card", now.Add(liveLife+time.Minute)); !errors.Is(err, ErrUnknownCode) {
		t.Errorf("code périmé : %v", err)
	}
	// iOS peut changer l'adresse en route : le code vaut encore.
	for _, address := range []string{relayBase + "card", relayBase + "card2"} {
		if _, err := ClaimLive(db, "bon", address, now); err != nil {
			t.Fatal(err)
		}
	}
	sender, relay := liveSender(t, db)
	if err := sender.SendLive(context.Background(), 1, "request:movie:603", LiveState{Event: "update", Progress: 7, Step: "download"}, false); err != nil {
		t.Fatal(err)
	}
	if len(relay.bodies) != 1 || relay.urgent[0] != "low" {
		t.Errorf("%d envois, urgence %v : attendu un seul, sans urgence", len(relay.bodies), relay.urgent)
	}
}

func TestAnAppThatSaysNothingKeepsItsStartAddress(t *testing.T) {
	db := openDB(t)
	phone := iphone(t, db)
	phone.LiveStart = nil
	save(t, db, phone)
	if startAddress(t, db) == "" {
		t.Error("l'adresse d'avant est perdue")
	}
	refused, foreign := "", "https://evil.test/x"
	phone.LiveStart = &refused
	save(t, db, phone)
	if startAddress(t, db) != "" {
		t.Error("l'iPhone n'en veut plus, l'adresse reste")
	}
	phone.LiveStart = &foreign
	if err := Save(db, phone); !errors.Is(err, ErrForeignHost) {
		t.Errorf("adresse étrangère : %v", err)
	}
}
