package indexer

import (
	"context"
	"encoding/json"
	"errors"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"project-player/server/database"
	"project-player/server/tonight"
)

func TestDecodeTraitsReadsMoviesAndShows(t *testing.T) {
	movie, err := decodeTraits(json.NewDecoder(strings.NewReader(`{"vote_average":7.9,"vote_count":1200,"original_language":"fr",
		"belongs_to_collection":{"id":5},"credits":{"cast":[{"id":1},{"id":2}],"crew":[{"id":8,"job":"Producer"},{"id":9,"job":"Director"}]},
		"keywords":{"keywords":[{"id":30}]}}`)))
	if err != nil || movie.Rating != 7.9 || movie.Votes != 1200 || movie.Language != "fr" || movie.Collection != 5 ||
		!slices.Equal(movie.Makers, []int{9}) || !slices.Equal(movie.Cast, []int{1, 2}) || !slices.Equal(movie.Keywords, []int{30}) {
		t.Errorf("film = %+v, %v", movie, err)
	}
	show, err := decodeTraits(json.NewDecoder(strings.NewReader(`{"belongs_to_collection":null,"created_by":[{"id":4}],"keywords":{"results":[{"id":31}]}}`)))
	if err != nil || !slices.Equal(show.Makers, []int{4}) || !slices.Equal(show.Keywords, []int{31}) {
		t.Errorf("série = %+v, %v", show, err)
	}
}

func TestTraitFillerReadsEachTitleOnceAndRetriesFailures(t *testing.T) {
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "traits.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
	if _, err := database.DB.Exec(`INSERT INTO medias (type, title, tmdb_id) VALUES
		('movie', 'Alien', 1), ('movie', 'Alien 4K', 1), ('show', 'Bluey', 1), ('movie', 'en panne', 3), ('movie', 'fiche retirée', 4)`); err != nil {
		t.Fatal(err)
	}
	saved := fetchTraits
	t.Cleanup(func() { fetchTraits = saved })
	down := true
	fetchTraits = func(_ context.Context, mediaType string, id int) (titleTraits, error) {
		switch {
		case id == 3 && down:
			return titleTraits{}, errors.New("tmdb: status 503")
		case id == 4:
			return titleTraits{}, errTitleNotFound
		}
		return titleTraits{Traits: tonight.Traits{Makers: []int{id}}, Rating: 8, Votes: 10}, nil
	}
	fill := func(want int) {
		t.Helper()
		if done, err := FillMissingTraits(context.Background(), 10); err != nil || done != want {
			t.Fatalf("%d traités, %v ; attendu %d", done, err, want)
		}
	}
	fill(3)
	down = false
	fill(1)
	fill(0)
	// Peu de votes : la note se relit un mois plus tard.
	if _, err := database.DB.Exec(`UPDATE title_traits SET checked_at = '2020-01-01 00:00:00' WHERE tmdb_id = 1`); err != nil {
		t.Fatal(err)
	}
	fill(2)
}
