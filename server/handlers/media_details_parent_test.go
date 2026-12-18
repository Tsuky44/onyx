package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"testing"

	"project-player/server/database"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// Le lecteur ouvert depuis la liste d'une saison ne connaît que le parent de
// l'épisode, la saison. Sa fiche doit être celle de la série : sinon pas de
// logo, et le titre de l'épisode s'affichait à la place du nom de la série.
func TestDetailsOfASeasonOrEpisodeAreThoseOfItsShow(t *testing.T) {
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "test.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	createTestUser(t, "lea", false, models.DefaultPermissions())
	t.Setenv("TMDB_API_KEY", "")
	insert := func(q string, args ...interface{}) int {
		t.Helper()
		res, err := database.DB.Exec(q, args...)
		if err != nil {
			t.Fatal(err)
		}
		id, _ := res.LastInsertId()
		return int(id)
	}
	showID := insert(`INSERT INTO medias (type, title, file_path) VALUES (?, 'Fresh Show', '')`, models.TypeShow)
	seasonID := insert(`INSERT INTO medias (type, title, parent_id, season_number) VALUES (?, 'Saison 1', ?, 1)`, models.TypeSeason, showID)
	episodeID := insert(`INSERT INTO medias (type, title, parent_id, season_number, episode_number) VALUES (?, 'Pilot', ?, 1, 1)`, models.TypeEpisode, seasonID)

	for _, id := range []int{seasonID, episodeID} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/api/media/"+strconv.Itoa(id)+"/details", nil)
		GetMediaDetails(rec, req, httprouter.Params{{Key: "id", Value: strconv.Itoa(id)}}, 1)
		if rec.Code != http.StatusOK {
			t.Fatalf("fiche de %d : HTTP %d (%s)", id, rec.Code, rec.Body.String())
		}
		var details models.MediaDetails
		if err := json.NewDecoder(rec.Body).Decode(&details); err != nil {
			t.Fatal(err)
		}
		if details.ID != showID || details.Type != models.TypeShow || details.Title != "Fresh Show" {
			t.Fatalf("fiche de %d : %+v, veut la série %d", id, details, showID)
		}
	}
}
