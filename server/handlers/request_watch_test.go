package handlers

import (
	"testing"

	"project-player/server/database"
)

// La fiche d'une demande coche les épisodes que le compte a finis : ils se
// retrouvent par le numéro TMDB de la série, puis par saison et par épisode.
// Un épisode seulement commencé, celui d'un autre compte ou d'une autre série
// ne se coche pas.
func TestWatchedRequestEpisodesAreTheCallersFinishedOnes(t *testing.T) {
	seasonID, episodeIDs := setupWatchedBatchTestDB(t, 3)
	if _, err := database.DB.Exec(
		"UPDATE medias SET tmdb_id = 1399 WHERE id = (SELECT parent_id FROM medias WHERE id = ?)", seasonID,
	); err != nil {
		t.Fatalf("tmdb id: %v", err)
	}
	if _, err := database.DB.Exec(
		"INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished) VALUES (1, ?, 1000, 1), (1, ?, 120, 0)",
		episodeIDs[0], episodeIDs[1],
	); err != nil {
		t.Fatalf("insert progressions: %v", err)
	}

	watched := watchedRequestEpisodes(1399, 1)
	if len(watched) != 1 || len(watched[1]) != 1 || !watched[1][1] {
		t.Fatalf("got %v, want season 1 episode 1 only", watched)
	}
	if other := watchedRequestEpisodes(1399, 2); len(other) != 0 {
		t.Fatalf("another account must not inherit the progress, got %v", other)
	}
	if elsewhere := watchedRequestEpisodes(603, 1); len(elsewhere) != 0 {
		t.Fatalf("another title must stay empty, got %v", elsewhere)
	}
}

// Une saison rangée sans numéro garde celui de son titre, comme sur la fiche
// de la série (loadLocalSeasons).
func TestWatchedRequestEpisodesReadSeasonNumberFromTitle(t *testing.T) {
	seasonID, episodeIDs := setupWatchedBatchTestDB(t, 1)
	if _, err := database.DB.Exec(
		"UPDATE medias SET tmdb_id = 1399 WHERE id = (SELECT parent_id FROM medias WHERE id = ?)", seasonID,
	); err != nil {
		t.Fatalf("tmdb id: %v", err)
	}
	if _, err := database.DB.Exec(
		"UPDATE medias SET season_number = 0, title = 'Saison 2' WHERE id = ?", seasonID,
	); err != nil {
		t.Fatalf("season number: %v", err)
	}
	if _, err := database.DB.Exec(
		"INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished) VALUES (1, ?, 1000, 1)",
		episodeIDs[0],
	); err != nil {
		t.Fatalf("insert progression: %v", err)
	}

	if watched := watchedRequestEpisodes(1399, 1); !watched[2][1] {
		t.Fatalf("got %v, want season 2 episode 1", watched)
	}
}
