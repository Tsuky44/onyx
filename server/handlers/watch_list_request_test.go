package handlers

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"project-player/server/mediahub"
	"project-player/server/models"
)

// fakeListHub double le compagnon : un statut par titre, une réponse par
// titre demandé, et le relevé de ce qui est parti.
type fakeListHub struct {
	mu       sync.Mutex
	statuses map[string]mediahub.BatchStatus
	answers  map[int]fakeAnswer
	sent     []listTitleRequest
}

type fakeAnswer struct {
	code int
	body string
	err  error
}

func (f *fakeListHub) AvailabilityBatch(_ context.Context, _ []mediahub.BatchItem) (map[string]mediahub.BatchStatus, error) {
	return f.statuses, nil
}

func (f *fakeListHub) CreateRequest(_ context.Context, _ mediahub.Account, body []byte) (int, []byte, error) {
	var req listTitleRequest
	_ = json.Unmarshal(body, &req) // le test lit ce qui est parti, un corps illisible se verrait là
	f.mu.Lock()
	f.sent = append(f.sent, req)
	f.mu.Unlock()
	answer, ok := f.answers[req.TMDBID]
	if !ok {
		return http.StatusCreated, []byte(`{"success":true,"created":true}`), nil
	}
	return answer.code, []byte(answer.body), answer.err
}

func outcomeOf(t *testing.T, result models.WatchListRequestResult, tmdbID int) models.WatchListRequestOutcome {
	t.Helper()
	for _, o := range result.Items {
		if o.TMDBID == tmdbID {
			return o
		}
	}
	t.Fatalf("aucune issue pour %d : %+v", tmdbID, result.Items)
	return models.WatchListRequestOutcome{}
}

// « Seulement les non disponibles » ne renvoie ni ce que le serveur a, ni ce
// que le compagnon a déjà en route, et le récapitulatif compte chaque issue.
func TestListRequestOnlyMissingSendsWhatTheServerLacksAndCountsEachOutcome(t *testing.T) {
	hub := &fakeListHub{
		statuses: map[string]mediahub.BatchStatus{
			"tv:1399":   {Status: "processing"},
			"movie:550": {Status: "available"},
			"movie:13":  {Status: "pending", RequestState: mediahub.RequestNotSent},
		},
		answers: map[int]fakeAnswer{
			27205: {code: http.StatusOK, body: `{"success":true,"created":false}`},
			680:   {code: http.StatusConflict, body: `{"error":"Déjà demandé"}`},
			424:   {code: http.StatusBadRequest, body: `{"error":"sorraa : titre inconnu"}`},
		},
	}
	items := []models.WatchListItem{
		{ID: 1, MediaType: "movie", TMDBID: 603, Title: "Matrix", MediaID: 10},
		{ID: 2, MediaType: "show", TMDBID: 1399, Title: "Game of Thrones"},
		{ID: 3, MediaType: "movie", TMDBID: 550, Title: "Fight Club"},
		{ID: 4, MediaType: "show", TMDBID: 1396, Title: "Breaking Bad", PosterURL: "https://image.tmdb.org/t/p/w500/bb.jpg"},
		{ID: 5, MediaType: "movie", TMDBID: 27205, Title: "Inception"},
		{ID: 6, MediaType: "movie", TMDBID: 680, Title: "Pulp Fiction"},
		{ID: 7, MediaType: "movie", TMDBID: 424, Title: "La Liste de Schindler"},
		{ID: 8, MediaType: "movie", TMDBID: 13, Title: "Forrest Gump"},
		{ID: 9, MediaType: "movie", TMDBID: 0, Title: "Vacances"},
	}

	result := requestListTitles(context.Background(), hub, mediahub.Account{ID: 1}, items, true, "fr")

	want := map[int]string{
		603:   models.ListRequestAvailable, // sur le serveur
		1399:  models.ListRequestAlready,   // en route chez le compagnon
		550:   models.ListRequestAvailable, // le compagnon l'a
		1396:  models.ListRequestRequested,
		27205: models.ListRequestAlready, // created:false
		680:   models.ListRequestAlready, // 409
		424:   models.ListRequestFailed,
		13:    models.ListRequestRequested, // demandé mais jamais parti : il repart
		0:     models.ListRequestFailed,    // sans TMDB, rien à demander
	}
	for tmdbID, outcome := range want {
		if got := outcomeOf(t, result, tmdbID); got.Outcome != outcome {
			t.Errorf("%d (%s) : %s, attendu %s", tmdbID, got.Title, got.Outcome, outcome)
		}
	}
	if got := outcomeOf(t, result, 424); got.Error != "sorraa : titre inconnu" {
		t.Errorf("le refus du compagnon passe tel quel : %q", got.Error)
	}
	if result.Requested != 2 || result.AlreadyRequested != 3 || result.Available != 2 || result.Failed != 2 {
		t.Fatalf("récapitulatif = %+v", result)
	}
	if len(result.Items) != len(items) || result.Items[0].ItemID != 1 || result.Items[8].ItemID != 9 {
		t.Fatalf("les issues suivent l'ordre de la liste : %+v", result.Items)
	}
	if len(hub.sent) != 5 {
		t.Fatalf("partis : %+v", hub.sent)
	}
	for _, req := range hub.sent {
		if req.TMDBID == 1396 {
			if req.MediaType != "tv" || req.PosterPath == nil || *req.PosterPath != "/bb.jpg" {
				t.Fatalf("une série part en « tv », avec son affiche TMDB : %+v", req)
			}
		}
	}
}

// « Tout demander » renvoie aussi ce que le serveur a : le compagnon complète
// ce qui manque, et dit déjà là le reste.
func TestListRequestAllSendsTitlesTheServerAlreadyHas(t *testing.T) {
	hub := &fakeListHub{
		statuses: map[string]mediahub.BatchStatus{"movie:603": {Status: "available"}},
		answers:  map[int]fakeAnswer{603: {code: http.StatusOK, body: `{"success":true,"created":false}`}},
	}
	items := []models.WatchListItem{{ID: 1, MediaType: "movie", TMDBID: 603, Title: "Matrix", MediaID: 10}}

	result := requestListTitles(context.Background(), hub, mediahub.Account{ID: 1}, items, false, "fr")

	if len(hub.sent) != 1 || result.Available != 1 || result.Items[0].Outcome != models.ListRequestAvailable {
		t.Fatalf("partis %+v, récapitulatif %+v", hub.sent, result)
	}
}

// Un compte que le compagnon refuse, ou un compagnon muet : la suite
// échouerait de même, elle ne part pas.
func TestListRequestStopsWhenTheCompanionRefusesTheAccount(t *testing.T) {
	answers := map[int]fakeAnswer{}
	var items []models.WatchListItem
	for id := 1; id <= 40; id++ {
		answers[id] = fakeAnswer{code: http.StatusForbidden, body: `{"error":"Forbidden"}`}
		items = append(items, models.WatchListItem{ID: id, MediaType: "movie", TMDBID: id, Title: "Film"})
	}
	hub := &fakeListHub{answers: answers}

	result := requestListTitles(context.Background(), hub, mediahub.Account{ID: 1}, items, true, "fr")

	if result.Failed != 40 || len(hub.sent) > listRequestWorkers {
		t.Fatalf("%d partis, récapitulatif %+v", len(hub.sent), result)
	}
	for _, o := range result.Items {
		if o.Error != "Forbidden" {
			t.Fatalf("chaque titre dit le refus : %+v", o)
		}
	}

	down := &fakeListHub{answers: map[int]fakeAnswer{}}
	for id := 1; id <= 40; id++ {
		down.answers[id] = fakeAnswer{err: mediahub.ErrUnreachable}
	}
	result = requestListTitles(context.Background(), down, mediahub.Account{ID: 1}, items, true, "fr")
	if result.Failed != 40 || len(down.sent) > listRequestWorkers {
		t.Fatalf("compagnon muet : %d partis, récapitulatif %+v", len(down.sent), result)
	}
}

// La route : une liste que le compte voit, un choix valide, et les demandes
// partent chez MediaHub au nom du compte.
func TestRequestWatchListTitlesAsksMediaHubForAVisibleList(t *testing.T) {
	setupAuthDB(t)
	alice := createTestUser(t, "alice", false, models.Permissions{RequestMedia: true})
	bob := createTestUser(t, "bob", false, models.Permissions{RequestMedia: true})
	var mu sync.Mutex
	var sent []string
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /availability": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"results":[]}`))
		},
		"POST /requests": func(w http.ResponseWriter, r *http.Request) {
			body, _ := io.ReadAll(r.Body) // le corps est relu plus bas, par ce qu'il contient
			mu.Lock()
			sent = append(sent, r.Header.Get("X-Player-Username")+" "+string(body))
			mu.Unlock()
			w.WriteHeader(http.StatusCreated)
			_, _ = w.Write([]byte(`{"success":true,"created":true}`))
		},
	})

	private := createList(t, alice, `{"name":"Soirée"}`)
	if rec := addToList(t, alice, private.ID, `{"tmdb_id":1399,"media_type":"tv","title":"Game of Thrones","poster_path":"/got.jpg"}`); rec.Code != http.StatusOK {
		t.Fatalf("add: %d %s", rec.Code, rec.Body.String())
	}

	call := func(userID int, body string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		RequestWatchListTitles(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/request", strings.NewReader(body)),
			listParams(private.ID), userID)
		return rec
	}
	if rec := call(alice, `{"scope":"tout"}`); rec.Code != http.StatusBadRequest {
		t.Fatalf("choix inconnu : %d", rec.Code)
	}
	if rec := call(bob, `{"scope":"missing"}`); rec.Code != http.StatusNotFound {
		t.Fatalf("liste privée d'un autre : %d", rec.Code)
	}
	rec := call(alice, `{"scope":"missing"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", rec.Code, rec.Body.String())
	}
	var result models.WatchListRequestResult
	if err := json.NewDecoder(rec.Body).Decode(&result); err != nil {
		t.Fatal(err)
	}
	if result.Requested != 1 || len(sent) != 1 ||
		!strings.HasPrefix(sent[0], "alice ") || !strings.Contains(sent[0], `"mediaType":"tv"`) ||
		!strings.Contains(sent[0], `"posterPath":"/got.jpg"`) {
		t.Fatalf("récapitulatif %+v, partis %v", result, sent)
	}
}
