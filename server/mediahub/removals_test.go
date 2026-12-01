package mediahub

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// removalHub est un MediaHub v1 dont le ping est ping. Il note les retraits
// qu'on lui demande et répond status.
func removalHub(t *testing.T, ping []byte, status int) (Client, *[]string) {
	t.Helper()
	Reset()
	t.Cleanup(Reset)
	var calls []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == V1Path+"/ping" {
			_, _ = w.Write(ping)
			return
		}
		body, _ := io.ReadAll(r.Body)
		calls = append(calls, r.Method+" "+r.URL.Path+" "+string(body))
		w.WriteHeader(status)
		_, _ = w.Write([]byte(`{"manager":"sorraa","managerRemoved":false,"requestsRemoved":2}`))
	}))
	t.Cleanup(server.Close)
	return Client{BaseURL: server.URL, APIKey: "cle", HTTP: &http.Client{Timeout: time.Second}}, &calls
}

// Garder le suivi passe par une route à part : un MediaHub qui ne la connaît
// pas ne doit jamais retirer le titre de son gestionnaire à la place.
func TestForgetRequestsNeverAsksToLeaveTheManager(t *testing.T) {
	season := 2
	client, calls := removalHub(t, contractFile(t, "ping.json"), http.StatusOK)
	got, err := client.ForgetRequests(context.Background(), Account{Username: "admin", ID: 1}, 1396, "tv", &season)
	if err != nil || got.ManagerRemoved || got.RequestsRemoved != 2 {
		t.Fatalf("retrait = %+v (%v)", got, err)
	}
	want := "POST " + V1Path + `/library/removals/requests {"tmdbId":1396,"mediaType":"tv","season":2}`
	if len(*calls) != 1 || (*calls)[0] != want {
		t.Fatalf("appels = %v, attendu %s", *calls, want)
	}

	client, calls = removalHub(t, contractFile(t, "ping.json"), http.StatusNotFound)
	if _, err := client.ForgetRequests(context.Background(), Account{}, 27205, "movie", nil); err == nil {
		t.Fatal("un 404 doit remonter")
	}
	if len(*calls) != 1 {
		t.Fatalf("un autre retrait a été tenté : %v", *calls)
	}
}

func TestForgetMediaKeepsItsOwnRoute(t *testing.T) {
	client, calls := removalHub(t, contractFile(t, "ping.json"), http.StatusOK)
	if _, err := client.ForgetMedia(context.Background(), Account{}, 27205, "movie", nil); err != nil {
		t.Fatal(err)
	}
	want := "POST " + V1Path + `/library/removals {"tmdbId":27205,"mediaType":"movie"}`
	if len(*calls) != 1 || (*calls)[0] != want {
		t.Fatalf("appels = %v, attendu %s", *calls, want)
	}
}

// La case ne s'offre que si MediaHub l'annonce : dans le doute, elle n'existe pas.
func TestKeepsTrackingOnlyWhenMediaHubSaysSo(t *testing.T) {
	ctx := context.Background()
	if client, _ := removalHub(t, contractFile(t, "ping.json"), http.StatusOK); !client.KeepsTracking(ctx, Account{}) {
		t.Error("le ping du contrat annonce removal-keep-tracking")
	}
	older := []byte(`{"status":"ok","service":"mediahub","apiVersion":1,"features":["library-removals"]}`)
	if client, _ := removalHub(t, older, http.StatusOK); client.KeepsTracking(ctx, Account{}) {
		t.Error("un MediaHub plus ancien ne sait pas garder le suivi")
	}
	client, _ := removalHub(t, nil, http.StatusOK)
	client.BaseURL = "http://127.0.0.1:1"
	if client.KeepsTracking(ctx, Account{}) {
		t.Error("MediaHub injoignable : pas de case")
	}
	if _, err := client.ForgetRequests(ctx, Account{}, 1, "movie", nil); err == nil || errors.Is(err, ErrUnsupported) {
		t.Errorf("injoignable n'est pas « ne sait pas faire » : %v", err)
	}
}
