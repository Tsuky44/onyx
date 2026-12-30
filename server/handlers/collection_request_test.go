package handlers

import (
	"encoding/json"
	"io"
	"net/http"
	"slices"
	"sync"
	"testing"

	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// « Tout demander » sur une saga envoie les titres que le serveur n'a pas, et
// eux seuls ; les ajouts de l'assistant ne partent que si on les demande (ADR
// 2026-12-30-fytroz-demander-une-saga-d-un-coup).
func TestRequestingASagaSendsOnlyWhatTheServerLacks(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, map[string]string{"/collection/1241": potterPage})
	var mu sync.Mutex
	var sent []int
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /availability": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"results":[]}`))
		},
		"POST /requests": func(w http.ResponseWriter, r *http.Request) {
			body, _ := io.ReadAll(r.Body) // un corps illisible se verrait dans sent
			var req listTitleRequest
			_ = json.Unmarshal(body, &req)
			mu.Lock()
			sent = append(sent, req.TMDBID)
			mu.Unlock()
			w.WriteHeader(http.StatusCreated)
			_, _ = w.Write([]byte(`{"success":true,"created":true}`))
		},
	})
	spinOff := models.CatalogItem{TMDBID: 259316, Title: "Les Animaux fantastiques", MediaType: "movie"}
	if err := saveCollectionExtras(1241, "fr/fr", []models.CollectionGroup{
		{Name: "Films dérivés", Titles: []models.CatalogItem{spinOff}},
		{Name: "Le même ailleurs", Titles: []models.CatalogItem{spinOff}},
	}); err != nil {
		t.Fatal(err)
	}
	ask := func(userID int, scope string) (int, models.WatchListRequestResult, []int) {
		sent = nil
		code, body := call(RequestCollectionTitles, http.MethodPost, "/", `{"scope":"`+scope+`"}`,
			httprouter.Params{{Key: "id", Value: "1241"}}, userID)
		var result models.WatchListRequestResult
		if code == http.StatusOK {
			if err := json.Unmarshal([]byte(body), &result); err != nil {
				t.Fatal(err)
			}
		}
		slices.Sort(sent)
		return code, result, sent
	}

	if code, _, _ := ask(world.parent, "tout"); code != http.StatusBadRequest {
		t.Fatalf("choix inconnu : %d", code)
	}
	// 671, 672 et 999 sont sur le serveur.
	code, result, got := ask(world.parent, "films")
	if code != http.StatusOK || !slices.Equal(got, []int{12445}) || result.Requested != 1 || result.Available != 3 {
		t.Fatalf("films : HTTP %d, partis %v, récapitulatif %+v", code, got, result)
	}
	if _, result, got = ask(world.parent, "all"); !slices.Equal(got, []int{12445, 259316}) || result.Requested != 2 {
		t.Fatalf("avec les ajouts : partis %v, récapitulatif %+v", got, result)
	}
	// Un profil enfant ne demande pas ce qu'il ne voit pas.
	if _, _, got = ask(world.child, "all"); len(got) != 0 {
		t.Fatalf("profil enfant : partis %v", got)
	}
}
