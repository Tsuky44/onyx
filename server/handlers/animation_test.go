package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"project-player/server/database"
	"project-player/server/models"
)

// Les listes de films et de séries disent quels titres sont du genre TMDB
// Animation, pour le filtre de l'app (ADR 2026-12-15-tsuky-filtre-animation).
// Un titre dont les genres ne sont pas encore lus n'en est pas.
func TestLibraryListsFlagAnimationTitles(t *testing.T) {
	setupAuthDB(t)
	userID := createTestUser(t, "lea", false, models.DefaultPermissions())

	spirited := insertMediaRow(t, "movie", "Le Voyage de Chihiro", "/films/chihiro.mkv", 0)
	dune := insertMediaRow(t, "movie", "Dune", "/films/dune.mkv", 0)
	insertMediaRow(t, "movie", "Pas encore lu", "/films/new.mkv", 0)
	frieren := insertMediaRow(t, "show", "Frieren", "", 0)
	kaamelott := insertMediaRow(t, "show", "Kaamelott", "", 0)
	for _, g := range []struct{ media, genre int }{
		{spirited, tmdbGenreAnimation}, {spirited, 14},
		{dune, 878},
		{frieren, tmdbGenreAnimation},
		{kaamelott, 35},
	} {
		if _, err := database.DB.Exec(`INSERT INTO media_genres (media_id, genre_id) VALUES (?, ?)`, g.media, g.genre); err != nil {
			t.Fatalf("insert genre: %v", err)
		}
	}

	flags := func(handle AuthenticatedHandle) map[string]bool {
		t.Helper()
		rec := httptest.NewRecorder()
		handle(rec, httptest.NewRequest(http.MethodGet, "/api/list", nil), nil, userID)
		if rec.Code != http.StatusOK {
			t.Fatalf("list: %d %s", rec.Code, rec.Body.String())
		}
		var rows []struct {
			Title     string `json:"title"`
			Animation bool   `json:"animation"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &rows); err != nil {
			t.Fatal(err)
		}
		got := map[string]bool{}
		for _, row := range rows {
			got[row.Title] = row.Animation
		}
		return got
	}

	movies := flags(GetMovies)
	if !movies["Le Voyage de Chihiro"] || movies["Dune"] || movies["Pas encore lu"] || len(movies) != 3 {
		t.Errorf("movies = %v", movies)
	}
	shows := flags(GetShows)
	if !shows["Frieren"] || shows["Kaamelott"] || len(shows) != 2 {
		t.Errorf("shows = %v", shows)
	}
}
