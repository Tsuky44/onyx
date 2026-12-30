package handlers

import (
	"fmt"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/parental"
)

// La suite d'une saga dans « Reprendre » (ADR
// 2026-12-30-fytroz-la-suite-d-une-saga-dans-reprendre).

// setupSagaRow pose une saga de quatre films, rangés en base dans le désordre,
// le deuxième en deux copies, et un film sans saga.
func setupSagaRow(t *testing.T) childWorld {
	t.Helper()
	world := setupChildWorld(t)
	for _, stmt := range []string{
		`INSERT INTO medias (id, type, title, file_path, duration, tmdb_id, release_date) VALUES
			(604, 'movie', 'Volet 4', '/v4.mkv', 6000, 9004, '2007-01-01'),
			(602, 'movie', 'Volet 2', '/v2.mkv', 6000, 9002, '2003-01-01'),
			(612, 'movie', 'Volet 2', '/v2-4k.mkv', 6000, 9002, '2003-01-01'),
			(601, 'movie', 'Volet 1', '/v1.mkv', 6000, 9001, '2001-01-01'),
			(603, 'movie', 'Volet 3', '/v3.mkv', 6000, 9003, '2005-01-01'),
			(650, 'movie', 'Sans saga', '/s.mkv', 6000, 9050, '2002-01-01')`,
		`INSERT INTO title_traits (media_type, tmdb_id, traits) VALUES
			('movie', 9001, '{"collection":77}'), ('movie', 9002, '{"collection":77}'),
			('movie', 9003, '{"collection":77}'), ('movie', 9004, '{"collection":77}'),
			('movie', 9050, '{}')`,
		`INSERT INTO title_ages (media_type, tmdb_id, min_age) VALUES
			('movie', 9001, 0), ('movie', 9002, 16), ('movie', 9003, 0), ('movie', 9004, 0)`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	return world
}

// watch note ce que le compte a regardé d'un film, il y a ago.
func watch(t *testing.T, userID, mediaID, position int, finished bool, ago time.Duration) {
	t.Helper()
	if _, err := database.DB.Exec(`
		INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished, updated_at)
		VALUES (?, ?, ?, ?, ?) ON CONFLICT(user_id, media_id) DO UPDATE SET
			current_position_seconds = excluded.current_position_seconds,
			is_finished = excluded.is_finished, updated_at = excluded.updated_at`,
		userID, mediaID, position, finished, time.Now().UTC().Add(-ago)); err != nil {
		t.Fatal(err)
	}
}

func resumeRow(t *testing.T, userID int, child parental.Limit) []models.HomeMediaItem {
	t.Helper()
	items, err := buildContinueWatching(userID, 10, child)
	if err != nil {
		t.Fatal(err)
	}
	return items
}

func rowTitles(items []models.HomeMediaItem) string {
	var titles []string
	for _, item := range items {
		title := item.Title
		if item.NextInSaga {
			title += " (suite)"
		}
		titles = append(titles, title)
	}
	return fmt.Sprint(titles)
}

func TestFinishingASagaFilmBringsTheNextOne(t *testing.T) {
	user := setupSagaRow(t).parent

	watch(t, user, 601, 3000, false, 3*time.Hour)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[Volet 1]" {
		t.Fatalf("film en cours : %s", got)
	}

	watch(t, user, 601, 5900, true, 2*time.Hour)
	watch(t, user, 650, 5900, true, time.Hour)
	row := resumeRow(t, user, parental.Limit{})
	if got := rowTitles(row); got != "[Volet 2 (suite)]" {
		t.Fatalf("premier film terminé : %s", got)
	}
	if row[0].CurrentPositionSeconds != 0 || row[0].IsFinished {
		t.Fatalf("la suite n'est pas commencée : %+v", row[0])
	}

	// Lancée puis regardée, elle reste une seule fois, comme film en cours.
	watch(t, user, row[0].ID, 3000, false, time.Hour)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[Volet 2]" {
		t.Fatalf("suite commencée : %s", got)
	}

	// Une seule des deux copies est vue : le film l'est.
	watch(t, user, row[0].ID, 5900, true, 30*time.Minute)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[Volet 3 (suite)]" {
		t.Fatalf("deuxième film terminé : %s", got)
	}

	watch(t, user, 604, 5900, true, 40*time.Minute)
	watch(t, user, 603, 5900, true, 10*time.Minute)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[]" {
		t.Fatalf("saga finie : %s", got)
	}
}

func TestTheNextSagaFilmFollowsWhatTheAccountWatches(t *testing.T) {
	user := setupSagaRow(t).parent
	watch(t, user, 601, 5900, true, 2*time.Hour)

	// Passé au troisième film sans voir le deuxième : c'est lui, la suite.
	watch(t, user, 603, 3000, false, time.Hour)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[Volet 3]" {
		t.Fatalf("un autre film de la saga est en cours : %s", got)
	}
	watch(t, user, 603, 5900, true, time.Hour)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[Volet 4 (suite)]" {
		t.Fatalf("la suite part du dernier film terminé : %s", got)
	}

	// Retirée de la rangée, elle n'y revient pas, et le film d'après non plus.
	if err := hideContinueWatchingEntry(user, continueWatchingMovieKey(604)); err != nil {
		t.Fatal(err)
	}
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[]" {
		t.Fatalf("suite retirée : %s", got)
	}
}

func TestAnOldSagaDoesNotComeBack(t *testing.T) {
	user := setupSagaRow(t).parent
	watch(t, user, 601, 5900, true, sagaNextWindow+48*time.Hour)
	if got := rowTitles(resumeRow(t, user, parental.Limit{})); got != "[]" {
		t.Fatalf("film terminé il y a plus de deux mois : %s", got)
	}
}

func TestAChildIsOnlyOfferedTheSagaFilmsItMaySee(t *testing.T) {
	child := setupSagaRow(t).child
	limit, err := parental.LimitOf(child)
	if err != nil {
		t.Fatal(err)
	}
	watch(t, child, 601, 5900, true, time.Hour)
	if got := rowTitles(resumeRow(t, child, limit)); got != "[Volet 3 (suite)]" {
		t.Fatalf("le deuxième film est réservé aux plus de 16 ans : %s", got)
	}
}
