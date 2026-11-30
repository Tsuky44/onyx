package indexer

import (
	"os"
	"path/filepath"
	"testing"

	"project-player/server/database"
)

// Le scénario du bug : un épisode tout frais, regardé, puis remplacé par un
// REPACK ou une meilleure qualité. Sonarr supprime l'ancien avant que le
// nouveau n'arrive, et l'épisode repassait en « non vu ».

func setupCarryoverDB(t *testing.T) string {
	t.Helper()
	setupMovieDB(t)
	t.Setenv("TMDB_API_KEY", "")
	ResetDirScanCache()
	if _, err := database.DB.Exec(`INSERT INTO users (id, username, password_hash) VALUES (1, 'a', 'x')`); err != nil {
		t.Fatal(err)
	}
	return t.TempDir()
}

func episodeIDAt(t *testing.T, path string) int {
	t.Helper()
	var id int
	if err := database.DB.QueryRow(`SELECT id FROM medias WHERE file_path = ?`, filepath.ToSlash(path)).Scan(&id); err != nil {
		t.Fatalf("épisode %s introuvable : %v", path, err)
	}
	return id
}

func markFinished(t *testing.T, mediaID int) {
	t.Helper()
	if _, err := database.DB.Exec(`INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished, updated_at)
		VALUES (1, ?, 1400, 1, '2026-11-30 20:00:00.000000000')`, mediaID); err != nil {
		t.Fatal(err)
	}
}

func assertFinished(t *testing.T, mediaID int) {
	t.Helper()
	var finished bool
	var position int
	err := database.DB.QueryRow(`SELECT is_finished, current_position_seconds FROM progressions WHERE user_id = 1 AND media_id = ?`,
		mediaID).Scan(&finished, &position)
	if err != nil || !finished || position != 1400 {
		t.Fatalf("progression de %d perdue : finished=%v position=%d err=%v", mediaID, finished, position, err)
	}
}

func TestReplacedEpisodeKeepsItsWatchedStateWhenOldFileGoesFirst(t *testing.T) {
	root := setupCarryoverDB(t)
	season := filepath.Join(root, "Fresh Show", "Season 01")
	old := writeVideo(t, season, "Fresh.Show.S01E01.720p.WEB.mkv")
	scanSeries(root)
	oldID := episodeIDAt(t, old)
	markFinished(t, oldID)

	// L'ancien disparaît seul : la série, sans autre épisode, part avec lui.
	if err := os.Remove(old); err != nil {
		t.Fatal(err)
	}
	if err := cleanMissingMedias(root); err != nil {
		t.Fatal(err)
	}

	replacement := writeVideo(t, season, "Fresh.Show.S01E01.REPACK.1080p.WEB.mkv")
	ResetDirScanCache()
	scanSeries(root)
	newID := episodeIDAt(t, replacement)
	if newID == oldID {
		t.Fatalf("le test veut une ligne neuve, pas la même")
	}
	assertFinished(t, newID)

	var left int
	_ = database.DB.QueryRow(`SELECT COUNT(*) FROM progress_carryover`).Scan(&left)
	if left != 0 {
		t.Fatalf("la progression reprise reste mise de côté (%d ligne(s))", left)
	}
}

func TestReplacedEpisodeKeepsItsWatchedStateWhenNewFileComesFirst(t *testing.T) {
	root := setupCarryoverDB(t)
	season := filepath.Join(root, "Fresh Show", "Season 01")
	old := writeVideo(t, season, "Fresh.Show.S01E02.720p.WEB.mkv")
	scanSeries(root)
	oldID := episodeIDAt(t, old)
	markFinished(t, oldID)

	replacement := writeVideo(t, season, "Fresh.Show.S01E02.1080p.WEB.mkv")
	ResetDirScanCache()
	scanSeries(root)
	newID := episodeIDAt(t, replacement)

	if err := os.Remove(old); err != nil {
		t.Fatal(err)
	}
	if err := cleanMissingMedias(root); err != nil {
		t.Fatal(err)
	}
	assertFinished(t, newID)
}

func TestAnotherEpisodeDoesNotInheritTheRemovedOnesProgress(t *testing.T) {
	root := setupCarryoverDB(t)
	season := filepath.Join(root, "Fresh Show", "Season 01")
	old := writeVideo(t, season, "Fresh.Show.S01E03.mkv")
	writeVideo(t, season, "Fresh.Show.S01E04.mkv")
	scanSeries(root)
	markFinished(t, episodeIDAt(t, old))

	if err := os.Remove(old); err != nil {
		t.Fatal(err)
	}
	if err := cleanMissingMedias(root); err != nil {
		t.Fatal(err)
	}
	next := writeVideo(t, season, "Fresh.Show.S01E05.mkv")
	ResetDirScanCache()
	scanSeries(root)

	var count int
	_ = database.DB.QueryRow(`SELECT COUNT(*) FROM progressions WHERE media_id = ?`, episodeIDAt(t, next)).Scan(&count)
	if count != 0 {
		t.Fatalf("l'épisode 5 a hérité de la progression de l'épisode 3")
	}
}
