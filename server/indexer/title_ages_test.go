package indexer

import (
	"context"
	"encoding/json"
	"errors"
	"path/filepath"
	"strings"
	"testing"

	"project-player/server/database"
	"project-player/server/parental"
)

func TestDecodeCertificationsReadsMoviesAndShows(t *testing.T) {
	movie := `{"adult":false,"release_dates":{"results":[
		{"iso_3166_1":"FR","release_dates":[{"certification":""},{"certification":"12"}]},
		{"iso_3166_1":"US","release_dates":[{"certification":"PG-13"}]}]}}`
	show := `{"content_ratings":{"results":[{"iso_3166_1":"US","rating":"TV-MA"}]}}`
	for body, want := range map[string]int{movie: 12, show: 17, `{"adult":true}`: 18} {
		certs, adult, err := decodeCertifications(json.NewDecoder(strings.NewReader(body)))
		if err != nil {
			t.Fatal(err)
		}
		if age, known := parental.MinAge(certs, adult); !known || age != want {
			t.Errorf("%s : %d, %v, attendu %d", body, age, known, want)
		}
	}
}

func TestAgeFillerReadsEachTitleOnceAndRetriesFailures(t *testing.T) {
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "ages.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
	if _, err := database.DB.Exec(`INSERT INTO medias (type, title, tmdb_id) VALUES
		('movie', 'Alien', 1), ('movie', 'Alien 4K', 1), ('show', 'Bluey', 1),
		('movie', 'trop récent', 2), ('movie', 'en panne', 3), ('movie', 'fiche retirée', 4), ('movie', 'vacances', 0)`); err != nil {
		t.Fatal(err)
	}

	saved := fetchCertifications
	t.Cleanup(func() { fetchCertifications = saved })
	down, asked := true, 0
	fetchCertifications = func(_ context.Context, mediaType string, id int) ([]parental.Certification, bool, error) {
		asked++
		switch {
		case mediaType == "show":
			return []parental.Certification{{Country: "US", Rating: "TV-Y"}}, false, nil
		case id == 1:
			return []parental.Certification{{Country: "FR", Rating: "16"}}, false, nil
		case id == 3 && down:
			return nil, false, errors.New("tmdb: status 503")
		case id == 4:
			return nil, false, errTitleNotFound
		}
		return nil, false, nil
	}
	fill := func(wantDone, wantAsked int) {
		t.Helper()
		asked = 0
		done, err := FillMissingAges(context.Background(), 10)
		if err != nil || done != wantDone || asked != wantAsked {
			t.Fatalf("passe : %d traités, %d demandés, %v ; attendu %d et %d", done, asked, err, wantDone, wantAsked)
		}
	}
	fill(4, 5) // les deux versions d'Alien ne font qu'une demande
	down = false
	fill(1, 1)
	fill(0, 0)

	var alien, bluey int
	if err := database.DB.QueryRow(`SELECT
		(SELECT min_age FROM title_ages WHERE media_type = 'movie' AND tmdb_id = 1),
		(SELECT min_age FROM title_ages WHERE media_type = 'show' AND tmdb_id = 1)`).Scan(&alien, &bluey); err != nil {
		t.Fatal(err)
	}
	if alien != 16 || bluey != 0 {
		t.Fatalf("âges = %d et %d", alien, bluey)
	}

	// Un titre sans classification est relu plus tard, un âge connu jamais.
	if _, err := database.DB.Exec(`UPDATE title_ages SET checked_at = '2020-01-01 00:00:00'`); err != nil {
		t.Fatal(err)
	}
	fill(3, 3)
}
