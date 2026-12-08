package indexer

import (
	"path/filepath"
	"reflect"
	"testing"
	"time"

	"project-player/server/database"
)

func TestOnlyShowsWithEpisodesWithoutTMDBRecordAreReconciled(t *testing.T) {
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "order.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
	insert := func(mediaType string, parent, tmdbID, season, episode int) int {
		t.Helper()
		res, err := database.DB.Exec(`INSERT INTO medias (type, title, parent_id, tmdb_id, season_number, episode_number)
			VALUES (?, 'x', NULLIF(?, 0), ?, ?, ?)`, mediaType, parent, tmdbID, season, episode)
		if err != nil {
			t.Fatalf("insert: %v", err)
		}
		id, _ := res.LastInsertId()
		return int(id)
	}
	blueBox := insert("show", 0, 207347, 0, 0)
	s2 := insert("season", blueBox, 0, 2, 0)
	unmatched := insert("episode", s2, 0, 2, 5)
	other := insert("show", 0, 1399, 0, 0)
	s1 := insert("season", other, 0, 1, 0)
	matched := insert("episode", s1, 63056, 1, 1)

	if got, err := showsWithUnmatchedEpisodes(nil); err != nil || !reflect.DeepEqual(got, []int{207347}) {
		t.Errorf("toute la bibliothèque = %v, %v ; want [207347]", got, err)
	}
	if got, _ := showsWithUnmatchedEpisodes([]int{matched}); len(got) != 0 {
		t.Errorf("un épisode avec sa fiche ne fait rien relire : %v", got)
	}
	if got, _ := showsWithUnmatchedEpisodes([]int{unmatched, unmatched}); !reflect.DeepEqual(got, []int{207347}) {
		t.Errorf("épisodes ajoutés = %v", got)
	}
	episodes, err := showEpisodes(207347)
	if err != nil || len(episodes) != 1 || episodes[0].season != 2 || episodes[0].number != 5 || episodes[0].matched {
		t.Errorf("showEpisodes = %+v, %v", episodes, err)
	}
}

func TestAShowStillWithoutRecordIsNotReadAgainAtEveryScan(t *testing.T) {
	now := time.Now()
	t.Cleanup(func() { forgetReconcileAttempt(42) })
	if !shouldReconcile(42, 3, now) {
		t.Fatal("première fois : lue")
	}
	if shouldReconcile(42, 3, now.Add(time.Hour)) {
		t.Error("même nombre d'épisodes sans fiche une heure après : pas relue")
	}
	if !shouldReconcile(42, 4, now.Add(time.Hour)) {
		t.Error("un épisode sans fiche de plus : relue")
	}
	if !shouldReconcile(42, 4, now.Add(13*time.Hour)) {
		t.Error("après 12 h : relue")
	}
}
