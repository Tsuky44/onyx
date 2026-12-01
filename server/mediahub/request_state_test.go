package mediahub

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func contractFile(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("..", "..", "contract", "mediahub", name))
	if err != nil {
		t.Fatalf("contract/mediahub/%s : %v", name, err)
	}
	return data
}

// availabilityHub est un MediaHub v1 qui ne sait que répondre body à ses deux
// routes de disponibilité.
func availabilityHub(t *testing.T, body []byte) Client {
	t.Helper()
	Reset()
	t.Cleanup(Reset)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == V1Path+"/ping" {
			_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","apiVersion":1}`))
			return
		}
		// Sans cette annonce, MediaHub garde les statuts d'avant requestState.
		if got := r.Header.Get("X-Player-Features"); got != "request-state" {
			t.Errorf("X-Player-Features = %q", got)
		}
		_, _ = w.Write(body)
	}))
	t.Cleanup(server.Close)
	return Client{BaseURL: server.URL, APIKey: "cle", HTTP: &http.Client{Timeout: time.Second}}
}

// Un titre demandé que le gestionnaire ne suit pas : MediaHub le dit en attente,
// avec sa raison, et saison par saison ce qui n'est jamais parti.
func TestAvailabilityKeepsWhyARequestIsStillWaiting(t *testing.T) {
	got, err := availabilityHub(t, contractFile(t, "availability_not_sent.json")).Availability(context.Background(), 7, "tv")
	if err != nil || got.Status != "pending" || got.RequestState != RequestNotSent {
		t.Fatalf("disponibilité = %+v (%v)", got, err)
	}
	if got.Waiting == nil || got.Waiting.Message != "Cette demande n’est pas encore partie au téléchargement." {
		t.Fatalf("raison = %+v", got.Waiting)
	}
	if len(got.Seasons) != 2 || got.Seasons[0].RequestState != "" || got.Seasons[0].Status != "unknown" ||
		got.Seasons[1].RequestState != RequestNotSent || got.Seasons[1].Status != "pending" {
		t.Fatalf("saisons = %+v", got.Seasons)
	}
}

func TestAvailabilityBatchKeepsTheRequestState(t *testing.T) {
	client := availabilityHub(t, []byte(`{"results":[
		{"tmdbId":7,"mediaType":"movie","status":"pending","requestState":"not_sent"},
		{"tmdbId":7,"mediaType":"tv","status":"pending","requestState":null},
		{"tmdbId":8,"mediaType":"movie","status":"unknown"}]}`))
	got, err := client.AvailabilityBatch(context.Background(), []BatchItem{{TMDBID: 7, MediaType: "movie"}})
	if err != nil {
		t.Fatalf("AvailabilityBatch: %v", err)
	}
	want := map[string]BatchStatus{
		"movie:7": {Status: "pending", RequestState: RequestNotSent},
		"tv:7":    {Status: "pending"},
		// Un MediaHub d'avant le champ : le statut seul, comme avant.
		"movie:8": {Status: "unknown"},
	}
	for key, status := range want {
		if got[key] != status {
			t.Errorf("%s = %+v, attendu %+v", key, got[key], status)
		}
	}
}

// La carte de « Mes demandes » d'une demande jamais partie garde sa raison : le
// lot n'est ni disponible ni partiel.
func TestGroupLotsKeepsTheReasonOfARequestNeverSent(t *testing.T) {
	var list requestList
	if err := json.Unmarshal(contractFile(t, "requests_list_not_sent.json"), &list); err != nil {
		t.Fatalf("requests_list_not_sent.json: %v", err)
	}
	lots := GroupLots(list.Requests)
	if len(lots) != 1 || lots[0].Status != "approved" || lots[0].Waiting == nil || lots[0].Transfer != nil ||
		lots[0].Waiting.Message != "Cette demande n’est pas encore partie au téléchargement." {
		t.Fatalf("lots = %+v", lots)
	}
}
