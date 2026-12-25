package tonight

import (
	"database/sql"
	"fmt"
	"path/filepath"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/parental"
)

const (
	thriller = 53
	comedy   = 35
	drama    = 18
	animated = 16
)

var evening = time.Date(2026, 12, 25, 19, 0, 0, 0, time.Local)

func openLibrary(t *testing.T) *sql.DB {
	t.Helper()
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "tonight.db")); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { database.DB.Close() })
	exec(t, `INSERT INTO users (id, username, password_hash, child_max_age) VALUES (1, 'lea', 'x', 0), (2, 'enfant', 'x', 10)`)
	// Le premier du classement, pour des attentes lisibles.
	old := draw
	draw = func(int) int { return 0 }
	t.Cleanup(func() { draw = old })
	return database.DB
}

func exec(t *testing.T, query string, args ...any) {
	t.Helper()
	if _, err := database.DB.Exec(query, args...); err != nil {
		t.Fatal(err)
	}
}

func addFilm(t *testing.T, id, tmdbID int, genres ...int) {
	t.Helper()
	exec(t, `INSERT INTO medias (id, type, title, file_path, poster_url, tmdb_id) VALUES (?, 'movie', ?, ?, '/p.jpg', ?)`,
		id, fmt.Sprintf("Film %d", id), fmt.Sprintf("/films/%d.mkv", id), tmdbID)
	for _, genre := range genres {
		exec(t, `INSERT INTO media_genres (media_id, genre_id) VALUES (?, ?)`, id, genre)
	}
}

func watch(t *testing.T, mediaID int, finished bool, at time.Time) {
	t.Helper()
	exec(t, `INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished, updated_at) VALUES (1, ?, 60, ?, ?)`,
		mediaID, finished, at.UTC().Format(time.DateTime))
}

func ideaOf(t *testing.T, db *sql.DB, userID int, now time.Time) (Idea, bool) {
	t.Helper()
	limit, err := parental.LimitOf(userID)
	if err != nil {
		t.Fatal(err)
	}
	idea, ok, err := Of(db, userID, limit, now)
	if err != nil {
		t.Fatal(err)
	}
	return idea, ok
}

func TestTheIdeaLooksLikeWhatTheAccountWatchedAndSaysWhy(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller, drama)
	addFilm(t, 2, 102, comedy)
	addFilm(t, 3, 103, thriller, drama)
	addFilm(t, 4, 104, comedy, animated)
	watch(t, 1, true, evening.AddDate(0, 0, -1))

	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != (Idea{MediaID: 3, BecauseID: 1}) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

func TestAWatchedShowCountsAsATaste(t *testing.T) {
	db := openLibrary(t)
	exec(t, `INSERT INTO medias (id, type, title, tmdb_id, parent_id) VALUES
		(10, 'show', 'Série', 900, NULL), (11, 'season', 'Saison 1', 0, 10), (12, 'episode', 'Épisode 1', 0, 11)`)
	exec(t, `INSERT INTO media_genres (media_id, genre_id) VALUES (10, ?)`, comedy)
	addFilm(t, 1, 101, thriller)
	addFilm(t, 2, 102, comedy)
	watch(t, 12, true, evening)

	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != (Idea{MediaID: 2, BecauseID: 10}) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

// Une ressemblance lointaine classe le film, mais ne s'annonce pas comme une
// raison.
func TestAWeakLikenessIsNotAReason(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller, drama)
	addFilm(t, 2, 102, drama, comedy, animated)
	watch(t, 1, true, evening)
	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != (Idea{MediaID: 2}) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

func TestWithoutHistoryThereIsStillAnIdea(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != (Idea{MediaID: 1}) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

// Vu dans un autre fichier, commencé, ou sans affiche : jamais proposé.
func TestSeenStartedOrBareFilmsAreLeftOut(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, drama)
	addFilm(t, 2, 101, drama) // le même film, en 4K
	addFilm(t, 3, 103, drama)
	addFilm(t, 4, 0, drama)
	exec(t, `UPDATE medias SET poster_url = '' WHERE id = 4`)
	watch(t, 1, true, evening)
	watch(t, 3, false, evening)
	if idea, ok := ideaOf(t, db, 1, evening); ok {
		t.Errorf("idée = %+v", idea)
	}
}

func TestTheIdeaHoldsAllDayAndChangesTheNext(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	addFilm(t, 2, 102)
	first, _ := ideaOf(t, db, 1, evening)
	draw = func(n int) int { return n - 1 }
	// Deux heures du matin : la même soirée.
	for _, later := range []time.Duration{time.Hour, 7 * time.Hour} {
		if again, _ := ideaOf(t, db, 1, evening.Add(later)); again != first {
			t.Errorf("%v plus tard : %+v au lieu de %+v", later, again, first)
		}
	}
	if next, ok := ideaOf(t, db, 1, evening.AddDate(0, 0, 1)); !ok || next.MediaID == first.MediaID {
		t.Errorf("le lendemain : %+v, %v", next, ok)
	}
	// Tout a été proposé récemment : un film revient plutôt que rien.
	if back, ok := ideaOf(t, db, 1, evening.AddDate(0, 0, 2)); !ok {
		t.Errorf("le surlendemain : %+v", back)
	}
}

func TestPassingGivesAnotherIdeaUntilThereIsNone(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	addFilm(t, 2, 101) // le même film, autre fichier : l'app a pu montrer celui-là
	addFilm(t, 3, 103)
	seen := map[int]bool{}
	for range 2 {
		idea, ok := ideaOf(t, db, 1, evening)
		if !ok || seen[idea.MediaID] {
			t.Fatalf("idée = %+v, %v après %v", idea, ok, seen)
		}
		seen[idea.MediaID] = true
		shown := idea.MediaID
		if shown == 2 {
			shown = 1
		}
		if err := Pass(db, 1, shown, evening); err != nil {
			t.Fatal(err)
		}
	}
	if idea, ok := ideaOf(t, db, 1, evening); ok {
		t.Errorf("encore une idée : %+v", idea)
	}
}

func TestAFilmWatchedMeanwhileMakesRoomForAnother(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	addFilm(t, 2, 102)
	first, _ := ideaOf(t, db, 1, evening)
	watch(t, first.MediaID, true, evening)
	if next, ok := ideaOf(t, db, 1, evening); !ok || next.MediaID == first.MediaID {
		t.Errorf("idée = %+v, %v", next, ok)
	}
}

func TestAChildOnlyGetsFilmsOfTheirAge(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	addFilm(t, 2, 102)
	addFilm(t, 3, 103) // âge inconnu : caché
	exec(t, `UPDATE medias SET manual_age = 16 WHERE id = 1`)
	exec(t, `UPDATE medias SET manual_age = 6 WHERE id = 2`)
	if idea, ok := ideaOf(t, db, 2, evening); !ok || idea.MediaID != 2 {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
	// Un parent relève l'âge du film déjà choisi : il disparaît.
	exec(t, `UPDATE medias SET manual_age = 16 WHERE id = 2`)
	if idea, ok := ideaOf(t, db, 2, evening); ok {
		t.Errorf("idée = %+v", idea)
	}
}

func TestTheEveningIsAnnouncedOnce(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	addFilm(t, 2, 102)
	claim := func(now time.Time) bool {
		t.Helper()
		claimed, err := ClaimAnnouncement(db, 1, now)
		if err != nil {
			t.Fatal(err)
		}
		return claimed
	}
	if claim(evening) {
		t.Error("rien à annoncer, et pourtant")
	}
	idea, _ := ideaOf(t, db, 1, evening)
	if !claim(evening) || claim(evening) {
		t.Error("attendu une seule annonce")
	}
	if err := Pass(db, 1, idea.MediaID, evening); err != nil {
		t.Fatal(err)
	}
	ideaOf(t, db, 1, evening)
	if claim(evening) {
		t.Error("« Autre idée » a relancé la notification")
	}
}
