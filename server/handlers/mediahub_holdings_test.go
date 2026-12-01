package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"project-player/server/database"
	"project-player/server/libraries"
)

// Ce qu'Onyx détient, tout ou rien : MediaHub supprime une demande sur cette
// réponse, une liste partielle ferait disparaître des demandes vivantes.

func execHoldings(t *testing.T, query string, args ...interface{}) int {
	t.Helper()
	res, err := database.DB.Exec(query, args...)
	if err != nil {
		t.Fatalf("%s : %v", query, err)
	}
	id, _ := res.LastInsertId()
	return int(id)
}

// setupHoldings ouvre une base, pose la clé et déclare une bibliothèque
// montée, dont il rend le dossier.
func setupHoldings(t *testing.T) string {
	t.Helper()
	setupDirectory(t)
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "film.mkv"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := libraries.Create("Films", libraries.KindMovies, root); err != nil {
		t.Fatalf("bibliothèque : %v", err)
	}
	return root
}

func seedHoldings(t *testing.T) {
	t.Helper()
	movie := func(title string, tmdbID int, path string) {
		execHoldings(t, `INSERT INTO medias (type, title, tmdb_id, file_path) VALUES ('movie', ?, ?, ?)`, title, tmdbID, path)
	}
	movie("Matrix", 603, "/films/matrix-1080.mkv")
	movie("Matrix", 603, "/films/matrix-2160.mkv")
	movie("Closer", 2148, "") // une fiche sans fichier n'est pas détenue
	movie("Vacances 2019", 0, "/famille/vacances.mkv")

	show := func(title string, tmdbID int) int {
		return execHoldings(t, `INSERT INTO medias (type, title, tmdb_id) VALUES ('show', ?, ?)`, title, tmdbID)
	}
	season := func(showID, number int) int {
		return execHoldings(t, `INSERT INTO medias (type, title, parent_id, season_number) VALUES ('season', 's', ?, ?)`, showID, number)
	}
	episode := func(seasonID, number int, path string) {
		execHoldings(t, `INSERT INTO medias (type, title, parent_id, episode_number, file_path) VALUES ('episode', 'e', ?, ?, ?)`, seasonID, number, path)
	}
	// La même série dans deux dossiers : ses épisodes s'additionnent, celui
	// qui est en double compte une fois.
	first, second := season(show("Trône", 1399), 1), season(show("Trône bis", 1399), 1)
	episode(first, 1, "/a/1.mkv")
	episode(first, 2, "/a/2.mkv")
	episode(first, 3, "")
	episode(second, 2, "/b/2.mkv")
	episode(second, 4, "/b/4.mkv")
	episode(season(show("Trône ter", 1399), 2), 1, "/c/1.mkv")
	season(show("Stranger", 66732), 1) // une saison sans épisode lisible
	unknown := season(show("Série sans fiche", 0), 1)
	episode(unknown, 1, "/d/1.mkv")
}

func askHoldings(t *testing.T, body string) *httptest.ResponseRecorder {
	t.Helper()
	return callWithKey(RequireMediaHubKey(MediaHubHoldings), http.MethodPost, "/api/integrations/mediahub/holdings", directoryKey, body)
}

func TestMediaHubContractHoldingsAnswerEveryTitleAsked(t *testing.T) {
	setupHoldings(t)
	seedHoldings(t)
	question, err := os.ReadFile(filepath.Join(mediaHubContractDir, "onyx_integration_holdings_request.json"))
	if err != nil {
		t.Fatal(err)
	}
	rec := askHoldings(t, string(question))
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	pinOnyxContract(t, "onyx_integration_holdings.json", rec.Body.Bytes(), nil)
}

func TestMediaHubHoldingsNeedTheIntegrationKey(t *testing.T) {
	setupHoldings(t)
	for _, key := range []string{"", "autre"} {
		rec := callWithKey(RequireMediaHubKey(MediaHubHoldings), http.MethodPost, "/", key, `{"movies":[603]}`)
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("clé %q : HTTP %d, attendu 401", key, rec.Code)
		}
	}
}

func TestMediaHubHoldingsRefuseAQuestionTheyCannotAnswer(t *testing.T) {
	setupHoldings(t)
	tooMany := make([]int, mediaHubHoldingsMax+1)
	for i := range tooMany {
		tooMany[i] = i + 1
	}
	long, _ := json.Marshal(mediaHubHoldingsRequest{Movies: tooMany})
	for _, body := range []string{``, `pas du json`, `{}`, `{"movies":[]}`, `{"movies":[0]}`, `{"shows":[-1]}`, `{"movies":["603"]}`, string(long)} {
		if rec := askHoldings(t, body); rec.Code != http.StatusBadRequest {
			t.Errorf("%.40s : HTTP %d, attendu 400", body, rec.Code)
		}
	}
}

// Une seule ligne illisible, même d'une autre saison, et rien ne se dit.
func TestMediaHubHoldingsFailOnOneUnreadableRow(t *testing.T) {
	setupHoldings(t)
	seedHoldings(t)
	show := execHoldings(t, `INSERT INTO medias (type, title, tmdb_id) VALUES ('show', 'Abîmée', 1399)`)
	season := execHoldings(t, `INSERT INTO medias (type, title, parent_id, season_number) VALUES ('season', 's', ?, 'abc')`, show)
	execHoldings(t, `INSERT INTO medias (type, title, parent_id, episode_number, file_path) VALUES ('episode', 'e', ?, 1, '/z/1.mkv')`, season)

	rec := askHoldings(t, `{"movies":[603],"shows":[1399]}`)
	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "tmdb_id") {
		t.Fatalf("HTTP %d %s : une lecture partielle ne doit rien rendre", rec.Code, rec.Body.String())
	}
}

// Un disque démonté ressemble à un disque vidé.
func TestMediaHubHoldingsSayNothingWhileALibraryIsOffline(t *testing.T) {
	root := setupHoldings(t)
	seedHoldings(t)
	if err := os.Remove(filepath.Join(root, "film.mkv")); err != nil {
		t.Fatal(err)
	}
	if rec := askHoldings(t, `{"movies":[603]}`); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("dossier vide : HTTP %d, attendu 503", rec.Code)
	}
	if err := os.Remove(root); err != nil {
		t.Fatal(err)
	}
	if rec := askHoldings(t, `{"movies":[603]}`); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("dossier absent : HTTP %d, attendu 503", rec.Code)
	}
}

func TestMediaHubHoldingsSayNothingWithoutALibrary(t *testing.T) {
	setupDirectory(t)
	seedHoldings(t)
	if rec := askHoldings(t, `{"movies":[603]}`); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("HTTP %d, attendu 503", rec.Code)
	}
}
