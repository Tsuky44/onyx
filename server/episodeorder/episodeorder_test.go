package episodeorder

import (
	"path/filepath"
	"testing"

	"project-player/server/database"
)

// Blue Box : TMDB diffuse une saison de 37 épisodes, le groupe « Seasons »
// (celui de Netflix et des releases) en fait deux, 25 + 12.
func blueBoxSeasons() []Entry {
	var entries []Entry
	for e := 1; e <= 37; e++ {
		season, episode := 1, e
		if e > 25 {
			season, episode = 2, e-25
		}
		entries = append(entries, Entry{GroupSeason: season, GroupEpisode: episode, Season: 1, Episode: e})
	}
	return entries
}

func TestAFileNumberedInTheGroupIsReadAsItsAiredEpisode(t *testing.T) {
	m := NewMapping("seasons", blueBoxSeasons())
	cases := []struct{ s, e, wantS, wantE int }{
		{2, 5, 1, 30},  // rangé par sorraa dans l'ordre du groupe
		{1, 12, 1, 12}, // même numéro dans les deux ordres
		{1, 30, 1, 30}, // rangé avant le renommage : déjà la diffusion
		{3, 1, 3, 1},   // inconnu du groupe : inchangé
	}
	for _, c := range cases {
		if s, e := m.Aired(c.s, c.e); s != c.wantS || e != c.wantE {
			t.Errorf("Aired(S%02dE%02d) = S%02dE%02d, want S%02dE%02d", c.s, c.e, s, e, c.wantS, c.wantE)
		}
	}
	if s, e := m.InGroup(1, 34); s != 2 || e != 9 {
		t.Errorf("InGroup(S01E34) = S%02dE%02d, want S02E09", s, e)
	}
	if got := m.Season(2); len(got) != 12 || got[0] != [2]int{1, 26} {
		t.Errorf("Season(2) = %v", got)
	}
}

func TestTheZeroMappingIsTheAiredOrder(t *testing.T) {
	var m Mapping
	if !m.IsAired() {
		t.Fatal("le zéro doit être l'ordre de diffusion")
	}
	if s, e := m.Aired(2, 5); s != 2 || e != 5 {
		t.Errorf("Aired = S%02dE%02d", s, e)
	}
}

func TestTheAnnouncedOrderIsStoredAndReadBack(t *testing.T) {
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "test.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
	fetched := 0
	previous := fetchGroup
	fetchGroup = func(groupID string) ([]Entry, error) {
		fetched++
		return blueBoxSeasons(), nil
	}
	t.Cleanup(func() { fetchGroup = previous; groupCache.Delete("seasons") })

	if changed, err := Set(207347, "seasons", SourceManager); err != nil || !changed {
		t.Fatalf("Set = %v, %v", changed, err)
	}
	if changed, _ := Set(207347, "seasons", SourceManager); changed {
		t.Error("le même ordre annoncé deux fois ne change rien")
	}
	if s, e := For(207347).Aired(2, 5); s != 1 || e != 30 {
		t.Errorf("For.Aired = S%02dE%02d", s, e)
	}
	if got := ForShows([]int{207347, 1}); len(got) != 1 || got[207347].GroupID != "seasons" {
		t.Errorf("ForShows = %v", got)
	}
	For(207347)
	if fetched != 1 {
		t.Errorf("le groupe se lit une fois chez TMDB puis en cache, %d lectures", fetched)
	}
	if changed, _ := Set(207347, "", SourceManager); !changed || !For(207347).IsAired() {
		t.Error("un groupe vide remet l'ordre de diffusion")
	}
}
