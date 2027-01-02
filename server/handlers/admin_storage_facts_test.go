package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"project-player/server/database"
	"project-player/server/libraries"
	"project-player/server/models"
)

func readAdminStorage(t *testing.T, admin int) adminStorageList {
	t.Helper()
	rec := httptest.NewRecorder()
	AdminStorage(rec, httptest.NewRequest(http.MethodGet, "/api/admin/storage", nil), nil, admin)
	var list adminStorageList
	if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil || rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	return list
}

func TestAdminStorageSaysWhatEachTitleIs(t *testing.T) {
	setupDirectory(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	heat := insertMediaRow(t, "movie", "Heat", "/films/heat.mkv", 0)
	show := insertMediaRow(t, "show", "Dark", "", 0)
	s1 := insertMediaRow(t, "season", "Saison 1", "", show)
	insertMediaRow(t, "season", "Saison 2", "", show)
	insertMediaRow(t, "episode", "E1", "/tv/Dark/S01/e1.mkv", s1)
	insertMediaRow(t, "episode", "E2", "/tv/Dark/S01/e2.mkv", s1)
	if _, err := database.DB.Exec(`UPDATE medias SET release_date = '1995-12-15', duration = 10200 WHERE id IN (?, ?)`, heat, show); err != nil {
		t.Fatalf("update medias: %v", err)
	}

	items := readAdminStorage(t, admin).Items
	if got := items[0]; got.ReleaseDate != "1995-12-15" || got.Duration != 10200 || got.SeasonCount != 0 {
		t.Errorf("film = %+v", got)
	}
	// Une saison sans fichier ne pèse rien : elle ne se compte pas.
	if got := items[1]; got.SeasonCount != 1 || got.EpisodeCount != 2 || got.Duration != 0 {
		t.Errorf("série = %+v", got)
	}
}

func TestStorageKnowsWhenThoseWhoAskedHaveFinished(t *testing.T) {
	setupDirectory(t)
	lea := createTestUser(t, "Lea", false, models.DefaultPermissions())
	max := createTestUser(t, "max", false, models.DefaultPermissions())
	film := insertMediaRow(t, "movie", "Heat", "/films/heat.mkv", 0)
	show := insertMediaRow(t, "show", "Dark", "", 0)
	season := insertMediaRow(t, "season", "Saison 1", "", show)
	e1 := insertMediaRow(t, "episode", "E1", "/tv/Dark/S01/e1.mkv", season)
	e2 := insertMediaRow(t, "episode", "E2", "/tv/Dark/S01/e2.mkv", season)
	// Un épisode peut pendre directement à sa série.
	e3 := insertMediaRow(t, "episode", "E3", "/tv/Dark/e3.mkv", show)
	addProgress(t, lea, film, 0, true, "2026-01-01 10:00:00")
	addProgress(t, max, film, 900, false, "2026-01-01 10:00:00")
	for _, episode := range []int{e1, e2, e3} {
		addProgress(t, lea, episode, 0, true, "2026-01-01 10:00:00")
	}
	addProgress(t, max, e1, 0, true, "2026-01-01 10:00:00")

	watched, err := loadStorageWatched()
	if err != nil {
		t.Fatal(err)
	}
	line := func(id int, kind string, files int, requesters ...string) adminStorageItem {
		item := adminStorageItem{mediaHubStorageItem: mediaHubStorageItem{ID: id, Type: kind, EpisodeCount: files}}
		for _, name := range requesters {
			item.Requests = append(item.Requests, adminStorageRequest{Requester: name})
		}
		return item
	}
	for name, c := range map[string]struct {
		item adminStorageItem
		want bool
	}{
		"film fini, nom écrit autrement":     {line(film, "movie", 0, "lea"), true},
		"film commencé seulement":            {line(film, "movie", 0, "max"), false},
		"un demandeur sur deux":              {line(film, "movie", 0, "lea", "max"), false},
		"jamais demandé":                     {line(film, "movie", 0), false},
		"demandeur sans nom":                 {line(film, "movie", 0, "lea", ""), false},
		"demandeur sans compte ici":          {line(film, "movie", 0, "zoe"), false},
		"série finie":                        {line(show, "show", 3, "Lea"), true},
		"série à moitié":                     {line(show, "show", 3, "max"), false},
		"un épisode arrivé depuis":           {line(show, "show", 4, "Lea"), false},
		"série sans fichier, rien à libérer": {line(show, "show", 0, "Lea"), false},
	} {
		if got := watched.seenByRequesters(c.item); got != c.want {
			t.Errorf("%s : %v, attendu %v", name, got, c.want)
		}
	}
}

func TestAdminStorageMeasuresTheDiskOfFilmsAndShows(t *testing.T) {
	setupDirectory(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	if space := readAdminStorage(t, admin).Space; space != nil {
		t.Fatalf("sans bibliothèque, rien à mesurer : %+v", space)
	}
	root := t.TempDir()
	if _, err := libraries.Create("Films", libraries.KindMovies, root); err != nil {
		t.Fatal(err)
	}
	one := readAdminStorage(t, admin).Space
	if one == nil || one.TotalBytes == 0 || one.FreeBytes > one.TotalBytes {
		t.Fatalf("place = %+v", one)
	}
	// Deux bibliothèques sur le même disque : une seule place, pas deux.
	if _, err := libraries.Create("Séries", libraries.KindShows, t.TempDir()); err != nil {
		t.Fatal(err)
	}
	if two := readAdminStorage(t, admin).Space; two == nil || two.TotalBytes != one.TotalBytes {
		t.Fatalf("place = %+v, attendu %+v", two, one)
	}
}
