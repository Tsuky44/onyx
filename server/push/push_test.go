package push

import (
	"context"
	"database/sql"
	"errors"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/webpush"
)

const (
	deviceKey  = "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"
	deviceAuth = "BTBZMqHH6r4Tts7J_aSIgg"
)

func openDB(t *testing.T) *sql.DB {
	t.Helper()
	db, err := database.InitDB(filepath.Join(t.TempDir(), "push.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	if _, err := db.Exec(`INSERT INTO users (id, username, password_hash) VALUES (1, 'lea', 'x'), (2, 'paul', 'x')`); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(`INSERT INTO sessions (token, user_id) VALUES ('a', 1), ('b', 1), ('c', 2)`); err != nil {
		t.Fatal(err)
	}
	return db
}

func device(session string, user int, endpoint string, kinds ...Kind) Subscription {
	return Subscription{Session: session, UserID: user, Language: "fr", Kinds: kinds,
		Device: webpush.Subscription{Endpoint: endpoint, P256DH: deviceKey, Auth: deviceAuth}}
}

// wanting rend les appareils qui acceptent cette sorte.
func wanting(db *sql.DB, kind Kind) ([]Subscription, error) {
	all, err := subscriptions(db, "")
	return slices.DeleteFunc(all, func(s Subscription) bool { return !s.Wants(kind) }), err
}

func sessionsOf(t *testing.T, db *sql.DB, kind Kind) []string {
	t.Helper()
	subs, err := wanting(db, kind)
	if err != nil {
		t.Fatal(err)
	}
	out := []string{}
	for _, s := range subs {
		out = append(out, s.Session)
	}
	return out
}

func save(t *testing.T, db *sql.DB, s Subscription) {
	t.Helper()
	if err := Save(db, s); err != nil {
		t.Fatal(err)
	}
}

func TestOnlyKnownPushServicesAreCalled(t *testing.T) {
	db := openDB(t)
	for _, endpoint := range []string{
		"https://192.168.1.10/admin", "https://localhost/x", "https://fcm.googleapis.com.evil.test/x",
		"https://fcm.googleapis.com:8443/x", "https://evil.test/fcm.googleapis.com",
		"https://tsuky.ovh/x",
	} {
		if err := Save(db, device("a", 1, endpoint, KindNewRequest)); !errors.Is(err, ErrForeignHost) {
			t.Errorf("%s : %v, want ErrForeignHost", endpoint, err)
		}
	}
	for _, endpoint := range []string{"https://fcm.googleapis.com/x", "https://" + RelayHost + "/v1/push/x"} {
		if err := Save(db, device("a", 1, endpoint, KindNewRequest)); err != nil {
			t.Errorf("%s : %v", endpoint, err)
		}
	}
}

func TestADeviceIsSubscribedOnceAndOnlyToWhatItWants(t *testing.T) {
	db := openDB(t)
	save(t, db, device("a", 1, "https://fcm.googleapis.com/1", KindNewRequest))
	save(t, db, device("a", 1, "https://fcm.googleapis.com/2", KindNewRequest, KindRequestUpdate))
	save(t, db, device("c", 2, "https://fcm.googleapis.com/3", KindRequestUpdate))
	if got := sessionsOf(t, db, KindNewRequest); !slices.Equal(got, []string{"a"}) {
		t.Errorf("new requests go to %v", got)
	}
	if got := sessionsOf(t, db, KindRequestUpdate); !slices.Equal(got, []string{"a", "c"}) {
		t.Errorf("updates go to %v", got)
	}
	// Le même téléphone se reconnecte : une nouvelle session, la même adresse.
	save(t, db, device("b", 1, "https://fcm.googleapis.com/2", KindNewRequest))
	if got := sessionsOf(t, db, KindNewRequest); !slices.Equal(got, []string{"b"}) {
		t.Errorf("the device would be notified twice: %v", got)
	}
}

// Le relais iPhone rend une autre adresse à chaque demande : reconnecté, le
// téléphone gardait l'inscription de son ancienne session, qui n'a pas la carte
// en direct, et sonnait en plus d'elle.
func TestAnIPhoneThatSignsInAgainIsNotToldTwice(t *testing.T) {
	db := openDB(t)
	save(t, db, device("a", 1, relayBase+"first", KindNewRequest))
	// Le même téléphone suit aussi un autre compte.
	save(t, db, device("c", 2, relayBase+"other", KindNewRequest))
	save(t, db, device("b", 1, relayBase+"second", KindNewRequest))
	if got := sessionsOf(t, db, KindNewRequest); !slices.Equal(got, []string{"b", "c"}) {
		t.Errorf("told through %v, want the last session of each account", got)
	}
}

func TestSigningOutEndsTheNotifications(t *testing.T) {
	db := openDB(t)
	save(t, db, device("a", 1, "https://fcm.googleapis.com/1", KindNewRequest))
	save(t, db, device("c", 2, "https://fcm.googleapis.com/3", KindNewRequest))
	if _, err := db.Exec(`DELETE FROM sessions WHERE token = 'a'`); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(`DELETE FROM users WHERE id = 2`); err != nil {
		t.Fatal(err)
	}
	if got := sessionsOf(t, db, KindNewRequest); len(got) != 0 {
		t.Errorf("still subscribed: %v", got)
	}
}

// startSender branche un Sender sur un faux service de push qui répond status.
func startSender(t *testing.T, db *sql.DB, answer func(call int32) int) (*Sender, *atomic.Int32, string) {
	t.Helper()
	previous := retryDelay
	retryDelay = 10 * time.Millisecond
	var calls atomic.Int32
	service := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(answer(calls.Add(1)))
	}))
	hosts := allowedHosts
	allowedHosts = []string{strings.TrimPrefix(service.URL, "https://")}
	key, err := webpush.NewKey()
	if err != nil {
		t.Fatal(err)
	}
	sender := NewSender(func() *sql.DB { return db }, func() (*webpush.Key, error) { return key, nil }, service.Client())
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { sender.Run(ctx); close(done) }()
	t.Cleanup(func() {
		stop()
		<-done
		service.Close()
		retryDelay, allowedHosts = previous, hosts
	})
	return sender, &calls, service.URL
}

func eventually(t *testing.T, what string, ok func() bool) {
	t.Helper()
	for deadline := time.Now().Add(5 * time.Second); time.Now().Before(deadline); time.Sleep(5 * time.Millisecond) {
		if ok() {
			return
		}
	}
	t.Fatalf("never happened: %s", what)
}

func TestADeviceThatIsGoneIsForgotten(t *testing.T) {
	for _, status := range []int{http.StatusGone, http.StatusNotFound, http.StatusForbidden} {
		db := openDB(t)
		sender, _, url := startSender(t, db, func(int32) int { return status })
		target := device("a", 1, url+"/x", KindNewRequest)
		save(t, db, target)
		sender.Send(target, Message{Title: "x"})
		eventually(t, "the subscription is deleted", func() bool { return len(sessionsOf(t, db, KindNewRequest)) == 0 })
	}
}

func TestAPassingFailureIsRetriedAndKeepsTheDevice(t *testing.T) {
	db := openDB(t)
	sender, calls, url := startSender(t, db, func(call int32) int {
		if call == 1 {
			return http.StatusServiceUnavailable
		}
		return http.StatusCreated
	})
	target := device("a", 1, url+"/x", KindNewRequest)
	save(t, db, target)
	sender.Send(target, Message{Title: "x"})
	eventually(t, "a second attempt", func() bool { return calls.Load() == 2 })
	if len(sessionsOf(t, db, KindNewRequest)) != 1 {
		t.Error("a passing failure unsubscribed the device")
	}
}

// Rejoué cinq secondes plus tard, « 95 % » arriverait après « disponible » et
// resterait affiché.
func TestAQuietStepIsNeverSentAgain(t *testing.T) {
	db := openDB(t)
	sender, calls, url := startSender(t, db, func(int32) int { return http.StatusServiceUnavailable })
	sender.Send(device("a", 1, url+"/x"), Message{Title: "95 %", Quiet: true})
	eventually(t, "the first attempt", func() bool { return calls.Load() == 1 })
	time.Sleep(150 * time.Millisecond)
	if calls.Load() != 1 {
		t.Errorf("%d essais, attendu 1", calls.Load())
	}
}

// Quatre envoyeurs se partagent les téléphones ; deux d'entre eux ne doivent pas
// se partager les messages d'un même téléphone.
func TestAPhoneGetsItsMessagesInOrder(t *testing.T) {
	db := openDB(t)
	var mu sync.Mutex
	var lives, urgencies []string
	service := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		first := len(lives) == 0
		mu.Unlock()
		if first {
			time.Sleep(100 * time.Millisecond) // le suivant doit attendre celui-ci
		}
		mu.Lock()
		defer mu.Unlock()
		lives = append(lives, r.Header.Get("TTL"))
		urgencies = append(urgencies, r.Header.Get("Urgency"))
		w.WriteHeader(http.StatusCreated)
	}))
	defer service.Close()
	hosts := allowedHosts
	allowedHosts = []string{strings.TrimPrefix(service.URL, "https://")}
	defer func() { allowedHosts = hosts }()
	key, err := webpush.NewKey()
	if err != nil {
		t.Fatal(err)
	}
	sender := NewSender(func() *sql.DB { return db }, func() (*webpush.Key, error) { return key, nil }, service.Client())
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { sender.Run(ctx); close(done) }()
	defer func() { stop(); <-done }()

	target := device("a", 1, service.URL+"/x")
	sender.Send(target, Message{Title: "99 %", Quiet: true, Passing: true})
	sender.Send(target, Message{Title: "Disponible"})
	count := func() int { mu.Lock(); defer mu.Unlock(); return len(lives) }
	eventually(t, "both messages", func() bool { return count() == 2 })
	// Un pourcentage ne réveille pas un téléphone en veille et ne l'attend pas.
	if want := []string{"0", "86400"}; !slices.Equal(lives, want) {
		t.Errorf("durées de vie %v, attendu %v", lives, want)
	}
	if want := []string{"normal", "high"}; !slices.Equal(urgencies, want) {
		t.Errorf("urgences %v, attendu %v", urgencies, want)
	}
}

func TestAStepReplacesThePreviousOneOnAnIPhoneOnly(t *testing.T) {
	iphone := device("a", 1, "https://"+RelayHost+"/v1/push/x")
	other := iphone
	other.Device.Auth = "AAAAAAAAAAAAAAAAAAAAAA"
	topic := topicOf(iphone, "request:movie:603")
	if len(topic) != 32 || strings.Contains(topic, "603") {
		t.Errorf("nom %q", topic)
	}
	if topicOf(iphone, "request:movie:603") != topic {
		t.Error("deux étapes d'une demande ont deux noms : elles s'empileraient")
	}
	for name, got := range map[string]string{
		"une autre demande":    topicOf(iphone, "request:movie:604"),
		"un autre appareil":    topicOf(other, "request:movie:603"),
		"sans fil":             topicOf(iphone, ""),
		"un message de Google": topicOf(device("a", 1, "https://fcm.googleapis.com/x"), "request:movie:603"),
	} {
		if got == topic {
			t.Errorf("%s porte le même nom", name)
		}
	}
	if got := topicOf(device("a", 1, "https://fcm.googleapis.com/x"), "request:movie:603"); got != "" {
		t.Errorf("Google reçoit %q", got)
	}
}

func TestADeadPushServiceIsNotCalledForever(t *testing.T) {
	db := openDB(t)
	sender, calls, url := startSender(t, db, func(int32) int { return http.StatusBadGateway })
	sender.Send(device("a", 1, url+"/x"), Message{Title: "x"})
	eventually(t, "every attempt", func() bool { return calls.Load() == attempts })
	time.Sleep(150 * time.Millisecond)
	if calls.Load() != attempts {
		t.Errorf("%d calls, want %d", calls.Load(), attempts)
	}
}
