package episodeorder

import (
	"errors"
	"path/filepath"
	"reflect"
	"testing"

	"project-player/server/database"
)

// Fichiers de Blue Box rangés comme Netflix : S01E01-S01E25 puis S02E01-S02E09.
func blueBoxFiles() [][2]int {
	var files [][2]int
	for e := 1; e <= 25; e++ {
		files = append(files, [2]int{1, e})
	}
	for e := 1; e <= 9; e++ {
		files = append(files, [2]int{2, e})
	}
	return files
}

var blueBoxAired = Aired{1: 37}

// Un groupe « absolu » : une seule saison de 37, que les fichiers S02 ne
// placent pas.
func absoluteGroup() Mapping {
	var entries []Entry
	for e := 1; e <= 37; e++ {
		entries = append(entries, Entry{GroupSeason: 1, GroupEpisode: e, Season: 1, Episode: e})
	}
	return NewMapping("absolute", entries)
}

func TestFilesRangedInTwoSeasonsChooseTheGroupThatHasThem(t *testing.T) {
	seasons := NewMapping("seasons", blueBoxSeasons())
	best, changed := BestOrder(blueBoxFiles(), blueBoxAired, Mapping{}, []Mapping{absoluteGroup(), seasons})
	if !changed || best.GroupID != "seasons" {
		t.Fatalf("BestOrder = %q, %v ; want seasons, true", best.GroupID, changed)
	}
	if got := Resolved(blueBoxFiles(), blueBoxAired, best); got != 34 {
		t.Errorf("le groupe relie %d fichiers, want 34", got)
	}
}

func TestFilesThatFitSeveralOrdersKeepTheCurrentOne(t *testing.T) {
	var firstSeason [][2]int
	for e := 1; e <= 25; e++ {
		firstSeason = append(firstSeason, [2]int{1, e})
	}
	seasons := NewMapping("seasons", blueBoxSeasons())
	if _, changed := BestOrder(firstSeason, blueBoxAired, Mapping{}, []Mapping{seasons}); changed {
		t.Error("la saison 1 seule va à la diffusion comme au groupe : la diffusion reste")
	}
	if best, changed := BestOrder(firstSeason, blueBoxAired, seasons, []Mapping{seasons}); changed || best.GroupID != "seasons" {
		t.Error("la saison 1 seule va au groupe déjà suivi : il reste")
	}
}

func TestFilesNumberedAbsolutelyChooseTheGroupInOneSeason(t *testing.T) {
	// Deux saisons de 12 chez TMDB, fichiers S01E13-S01E24 : rangés en une
	// seule saison de 24.
	aired := Aired{1: 12, 2: 12}
	var entries []Entry
	for e := 1; e <= 24; e++ {
		season, episode := 1, e
		if e > 12 {
			season, episode = 2, e-12
		}
		entries = append(entries, Entry{GroupSeason: 1, GroupEpisode: e, Season: season, Episode: episode})
	}
	var files [][2]int
	for e := 13; e <= 24; e++ {
		files = append(files, [2]int{1, e})
	}
	best, changed := BestOrder(files, aired, Mapping{}, []Mapping{NewMapping("one-season", entries)})
	if !changed || best.GroupID != "one-season" {
		t.Fatalf("BestOrder = %q, %v", best.GroupID, changed)
	}
}

func TestCandidateGroupsPreferSeasonsThenDigitalThenProduction(t *testing.T) {
	listed := []GroupSummary{
		{ID: "dvd", Name: "DVD", Type: 3},
		{ID: "prod", Name: "Production", Type: 6},
		{ID: "digital", Name: "Netflix", Type: 4},
		{ID: "seasons", Name: " Saisons ", Type: 1},
	}
	var got []string
	for _, g := range CandidateGroups(listed) {
		got = append(got, g.ID)
	}
	if want := []string{"seasons", "digital", "prod", "dvd"}; !reflect.DeepEqual(got, want) {
		t.Errorf("CandidateGroups = %v, want %v", got, want)
	}
}

func initOrderDB(t *testing.T) {
	t.Helper()
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "order.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
}

func stubTMDB(t *testing.T, aired Aired, listed []GroupSummary, groups map[string][]Entry) {
	t.Helper()
	previousShow, previousGroup := fetchShow, fetchGroup
	fetchShow = func(int) (Aired, []GroupSummary, error) { return aired, listed, nil }
	fetchGroup = func(id string) ([]Entry, error) {
		if entries, ok := groups[id]; ok {
			return entries, nil
		}
		return nil, errors.New("inconnu")
	}
	t.Cleanup(func() {
		fetchShow, fetchGroup = previousShow, previousGroup
		for id := range groups {
			groupCache.Delete(id)
		}
	})
}

func TestTheLibraryFollowsItsFilesWithoutMediaHub(t *testing.T) {
	initOrderDB(t)
	stubTMDB(t, blueBoxAired, []GroupSummary{{ID: "seasons", Name: "Seasons", Type: 1}},
		map[string][]Entry{"seasons": blueBoxSeasons()})

	changed, err := FromFiles(207347, blueBoxFiles())
	if err != nil || !changed {
		t.Fatalf("FromFiles = %v, %v", changed, err)
	}
	if s, e := For(207347).Aired(2, 5); s != 1 || e != 30 {
		t.Errorf("S02E05 se lit S%02dE%02d, want S01E30", s, e)
	}
	if changed, _ := FromFiles(207347, blueBoxFiles()); changed {
		t.Error("les mêmes fichiers ne changent plus rien")
	}
}

func TestAnOrderTheFilesGaveIsNotUndoneByAnAnnouncement(t *testing.T) {
	initOrderDB(t)
	stubTMDB(t, blueBoxAired, nil, map[string][]Entry{"seasons": blueBoxSeasons()})

	if _, err := Set(207347, "seasons", SourceFiles); err != nil {
		t.Fatal(err)
	}
	for _, source := range []string{SourceMediaHub, SourceManager} {
		if changed, _ := Set(207347, "", source); changed {
			t.Errorf("%s a remplacé l'ordre des fichiers", source)
		}
	}
	if got, _ := StoredGroup(207347); got != "seasons" {
		t.Errorf("StoredGroup = %q", got)
	}

	// Des fichiers rangés dans la diffusion restent une ligne : MediaHub ne
	// remet pas le groupe.
	if changed, _ := Set(207347, "", SourceFiles); !changed {
		t.Fatal("les fichiers changent leur propre ordre")
	}
	if changed, _ := Set(207347, "seasons", SourceMediaHub); changed || !For(207347).IsAired() {
		t.Error("MediaHub a remis le groupe sur des fichiers rangés dans la diffusion")
	}
}
