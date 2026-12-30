package webpush

import (
	"context"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"math/big"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// L’exemple de la RFC 8291, section 5 et annexe A.
var rfcDevice = Subscription{
	Endpoint: "https://push.example.net/push/JzLQ3raZJfFBR0aqvOMsLrt54w4rJUsV",
	P256DH:   "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
	Auth:     "BTBZMqHH6r4Tts7J_aSIgg",
}

func TestEncryptMatchesTheExampleOfTheRFC(t *testing.T) {
	raw, err := decode("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")
	if err != nil {
		t.Fatal(err)
	}
	ephemeral, err := ecdh.P256().NewPrivateKey(raw)
	if err != nil {
		t.Fatal(err)
	}
	salt, err := decode("DGv6ra1nlYgDCS1FRnbzlw")
	if err != nil {
		t.Fatal(err)
	}
	got, err := encryptWith(rfcDevice, []byte("When I grow up, I want to be a watermelon"), ephemeral, salt)
	if err != nil {
		t.Fatal(err)
	}
	const want = "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml" +
		"mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT" +
		"pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN"
	if b64.EncodeToString(got) != want {
		t.Fatalf("got  %s\nwant %s", b64.EncodeToString(got), want)
	}
}

func TestTheLongestPayloadFitsInWhatPushServicesAccept(t *testing.T) {
	got, err := encrypt(rfcDevice, make([]byte, MaxPayload))
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 4096 {
		t.Errorf("encrypted length = %d, want 4096", len(got))
	}
	if _, err := encrypt(rfcDevice, make([]byte, MaxPayload+1)); err == nil {
		t.Error("a longer payload was accepted")
	}
}

func TestAKeySurvivesBeingStored(t *testing.T) {
	key, err := NewKey()
	if err != nil {
		t.Fatal(err)
	}
	encoded, err := key.Encode()
	if err != nil {
		t.Fatal(err)
	}
	again, err := ParseKey(encoded)
	if err != nil {
		t.Fatal(err)
	}
	if again.Public() != key.Public() {
		t.Error("the public key changed: every device would have to subscribe again")
	}
	if _, err := ParseKey("n'importe quoi"); err == nil {
		t.Error("a broken key was accepted")
	}
}

func TestCheckRefusesWhatCannotBeReached(t *testing.T) {
	cases := map[string]func(*Subscription){
		"adresse http":        func(s *Subscription) { s.Endpoint = "http://push.example.net/x" },
		"adresse vide":        func(s *Subscription) { s.Endpoint = "" },
		"identifiants":        func(s *Subscription) { s.Endpoint = "https://a:b@push.example.net/x" },
		"adresse trop longue": func(s *Subscription) { s.Endpoint = "https://a.test/" + strings.Repeat("x", maxEndpoint) },
		"clé hors courbe":     func(s *Subscription) { s.P256DH = b64.EncodeToString(make([]byte, 65)) },
		"secret trop court":   func(s *Subscription) { s.Auth = "BTBZ" },
	}
	for name, spoil := range cases {
		sub := rfcDevice
		spoil(&sub)
		if sub.Check() == nil {
			t.Errorf("%s : accepté", name)
		}
	}
	if err := rfcDevice.Check(); err != nil {
		t.Errorf("abonnement valable refusé : %v", err)
	}
}

func TestSendSignsForTheOriginOfThePushService(t *testing.T) {
	key, err := NewKey()
	if err != nil {
		t.Fatal(err)
	}
	var got *http.Request
	service := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got = r
		w.WriteHeader(http.StatusCreated)
	}))
	defer service.Close()
	sub := rfcDevice
	sub.Endpoint = service.URL + "/fcm/send/abc"

	if err := key.Send(context.Background(), service.Client(), sub, []byte("{}"), time.Hour, "", true); err != nil {
		t.Fatal(err)
	}
	for header, want := range map[string]string{"TTL": "3600", "Urgency": "high", "Content-Encoding": "aes128gcm"} {
		if got.Header.Get(header) != want {
			t.Errorf("%s = %q, want %q", header, got.Header.Get(header), want)
		}
	}
	token, public, ok := strings.Cut(strings.TrimPrefix(got.Header.Get("Authorization"), "vapid t="), ", k=")
	if !ok || public != key.Public() {
		t.Fatalf("Authorization = %q", got.Header.Get("Authorization"))
	}
	parts := strings.Split(token, ".")
	signature, _ := decode(parts[2])
	digest := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	raw, _ := decode(public)
	verifier, err := ecdsa.ParseUncompressedPublicKey(elliptic.P256(), raw)
	if err != nil {
		t.Fatal(err)
	}
	if !ecdsa.Verify(verifier, digest[:], new(big.Int).SetBytes(signature[:32]), new(big.Int).SetBytes(signature[32:])) {
		t.Error("the signature does not match the public key")
	}
	var claims struct {
		Audience string `json:"aud"`
		Expires  int64  `json:"exp"`
	}
	body, _ := decode(parts[1])
	if err := json.Unmarshal(body, &claims); err != nil {
		t.Fatal(err)
	}
	if claims.Audience != service.URL {
		t.Errorf("aud = %q, want %q", claims.Audience, service.URL)
	}
	if left := time.Until(time.Unix(claims.Expires, 0)); left <= 0 || left > 24*time.Hour {
		t.Errorf("the token lives %v", left)
	}
}

func TestSendTellsAGoneDeviceFromAPassingFailure(t *testing.T) {
	key, err := NewKey()
	if err != nil {
		t.Fatal(err)
	}
	status := http.StatusGone
	service := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
	}))
	defer service.Close()
	sub := rfcDevice
	sub.Endpoint = service.URL + "/x"
	send := func() error {
		return key.Send(context.Background(), service.Client(), sub, []byte("{}"), time.Hour, "", true)
	}

	for _, status = range []int{http.StatusGone, http.StatusNotFound} {
		if err := send(); !errors.Is(err, ErrGone) {
			t.Errorf("%d : %v, want ErrGone", status, err)
		}
	}
	for code, temporary := range map[int]bool{http.StatusForbidden: false, http.StatusTooManyRequests: true, http.StatusBadGateway: true} {
		status = code
		var refused *StatusError
		if err := send(); !errors.As(err, &refused) || refused.Temporary() != temporary {
			t.Errorf("%d : %v, want temporary = %v", code, err, temporary)
		}
	}
}

func TestANetworkErrorDoesNotLeakTheAddressOfTheDevice(t *testing.T) {
	key, err := NewKey()
	if err != nil {
		t.Fatal(err)
	}
	service := httptest.NewTLSServer(http.NotFoundHandler())
	client := service.Client()
	sub := rfcDevice
	sub.Endpoint = service.URL + "/fcm/send/SECRET"
	service.Close()
	err = key.Send(context.Background(), client, sub, []byte("{}"), time.Hour, "", true)
	if err == nil || strings.Contains(err.Error(), "SECRET") {
		t.Errorf("err = %v", err)
	}
}
