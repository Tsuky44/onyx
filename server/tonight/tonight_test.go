package tonight

import (
	"database/sql"
	"fmt"
	"math/rand/v2"
	"path/filepath"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"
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

func ideasOf(t *testing.T, db *sql.DB, userID int, now time.Time) []Idea {
	t.Helper()
	limit, err := parental.LimitOf(userID)
	if err != nil {
		t.Fatal(err)
	}
	ideas, err := Of(db, userID, limit, now)
	if err != nil {
		t.Fatal(err)
	}
	return ideas
}

// ideaOf rend la première idée.
func ideaOf(t *testing.T, db *sql.DB, userID int, now time.Time) (Idea, bool) {
	t.Helper()
	ideas := ideasOf(t, db, userID, now)
	if len(ideas) == 0 {
		return Idea{}, false
	}
	return ideas[0], true
}

func film(id, because int) Idea { return Idea{MediaID: id, BecauseID: because, Type: models.TypeMovie} }
func show(id, because int) Idea { return Idea{MediaID: id, BecauseID: because, Type: models.TypeShow} }

// addShow ajoute une série de deux épisodes : id+1 est la saison, id+2 et id+3
// les épisodes.
func addShow(t *testing.T, id, tmdbID int, genres ...int) {
	t.Helper()
	exec(t, `INSERT INTO medias (id, type, title, poster_url, tmdb_id) VALUES (?, 'show', ?, '/p.jpg', ?)`, id, fmt.Sprintf("Série %d", id), tmdbID)
	exec(t, `INSERT INTO medias (id, type, title, parent_id) VALUES (?, 'season', 'Saison 1', ?)`, id+1, id)
	exec(t, `INSERT INTO medias (id, type, title, parent_id) VALUES (?, 'episode', 'Un', ?), (?, 'episode', 'Deux', ?)`, id+2, id+1, id+3, id+1)
	for _, genre := range genres {
		exec(t, `INSERT INTO media_genres (media_id, genre_id) VALUES (?, ?)`, id, genre)
	}
}

func describe(t *testing.T, kind string, tmdbID int, traits string, rating float64, votes int) {
	t.Helper()
	exec(t, `INSERT INTO title_traits (media_type, tmdb_id, traits, rating, votes) VALUES (?, ?, ?, ?, ?)`, kind, tmdbID, traits, rating, votes)
}

func TestTheIdeaLooksLikeWhatTheAccountWatchedAndSaysWhy(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller, drama)
	addFilm(t, 2, 102, comedy)
	addFilm(t, 3, 103, thriller, drama)
	addFilm(t, 4, 104, comedy, animated)
	watch(t, 1, true, evening.AddDate(0, 0, -1))

	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != film(3, 1) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

// Un film ne se propose pas à cause d'une série, ni l'inverse : ce qu'on cherche
// dans une soirée de film n'est pas ce qu'on suit pendant des mois.
func TestFilmsFollowFilmsAndShowsFollowShows(t *testing.T) {
	db := openLibrary(t)
	addShow(t, 10, 900, comedy)
	addShow(t, 20, 901, comedy)
	addShow(t, 30, 902, thriller)
	addFilm(t, 1, 101, thriller)
	addFilm(t, 2, 900, comedy) // le même numéro TMDB que la série vue
	addFilm(t, 3, 103, thriller)
	addFilm(t, 4, 104, thriller)
	watch(t, 1, true, evening)
	watch(t, 12, true, evening)
	watch(t, 13, true, evening)

	ideas := ideasOf(t, db, 1, evening)
	if len(ideas) != Count || ideas[0].Type != models.TypeMovie || ideas[0].BecauseID != 1 ||
		ideas[1] != show(20, 10) || ideas[2].Type != models.TypeMovie || ideas[2].BecauseID != 1 {
		t.Errorf("idées = %+v", ideas)
	}
}

func TestTheThirdIdeaIsWhatTheAccountWatchesMost(t *testing.T) {
	db := openLibrary(t)
	addShow(t, 10, 900)
	addShow(t, 20, 901)
	addShow(t, 30, 902)
	addFilm(t, 1, 101)
	addFilm(t, 2, 102)
	watch(t, 12, true, evening)
	watch(t, 13, true, evening)
	ideas := ideasOf(t, db, 1, evening)
	if len(ideas) != Count || ideas[0].Type != models.TypeMovie || ideas[1].Type != models.TypeShow || ideas[2].Type != models.TypeShow {
		t.Errorf("idées = %+v", ideas)
	}
}

func TestAnIdeaIsReplacedWhereItWas(t *testing.T) {
	db := openLibrary(t)
	for id := 1; id <= 5; id++ {
		addFilm(t, id, 100+id)
	}
	addShow(t, 10, 900)
	addShow(t, 20, 901)
	before := ideasOf(t, db, 1, evening)
	if err := Pass(db, 1, before[1].MediaID, evening); err != nil {
		t.Fatal(err)
	}
	after := ideasOf(t, db, 1, evening)
	if len(after) != Count || after[0] != before[0] || after[2] != before[2] ||
		after[1].Type != models.TypeShow || after[1] == before[1] {
		t.Errorf("%+v devient %+v", before, after)
	}
}

// Une série commencée est dans « Reprendre », une série sans épisode n'a rien à
// lire.
func TestAStartedOrEmptyShowIsLeftOut(t *testing.T) {
	db := openLibrary(t)
	addShow(t, 10, 900)
	exec(t, `INSERT INTO medias (id, type, title, poster_url, tmdb_id) VALUES (50, 'show', 'Vide', '/p.jpg', 950)`)
	watch(t, 12, false, evening)
	if ideas := ideasOf(t, db, 1, evening); len(ideas) != 0 {
		t.Errorf("idées = %+v", ideas)
	}
}

// Une ressemblance lointaine classe le film, mais ne s'annonce pas comme une
// raison.
func TestAWeakLikenessIsNotAReason(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller, drama)
	addFilm(t, 2, 102, drama, comedy, animated)
	watch(t, 1, true, evening)
	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != film(2, 0) {
		t.Errorf("idée = %+v, %v", idea, ok)
	}
}

func TestWithoutHistoryThereIsStillAnIdea(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101)
	if idea, ok := ideaOf(t, db, 1, evening); !ok || idea != film(1, 0) {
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
	for id := 1; id <= 6; id++ {
		addFilm(t, id, 100+id)
	}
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

// Deux thrillers se valent par leur genre : celui du réalisateur et des sujets
// que la personne aime passe devant.
func TestWhoMadeItAndWhatItIsAboutDecideBetweenEqualGenres(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller)
	addFilm(t, 2, 102, thriller)
	addFilm(t, 3, 103, thriller)
	addFilm(t, 4, 104, thriller)
	describe(t, "movie", 101, `{"makers":[7],"cast":[70,71],"keywords":[1,2,3]}`, 7, 1000)
	describe(t, "movie", 102, `{"makers":[8],"cast":[80],"keywords":[4]}`, 7, 1000)
	describe(t, "movie", 103, `{"makers":[7],"cast":[70],"keywords":[2,3]}`, 7, 1000)
	describe(t, "movie", 104, `{"makers":[9]}`, 7, 1000)
	watch(t, 1, true, evening)
	if idea, _ := ideaOf(t, db, 1, evening); idea != film(3, 1) {
		t.Errorf("idée = %+v", idea)
	}
}

// Trente thrillers vus il y a deux ans pèsent plus que la comédie d'hier : c'est
// tout l'historique qui parle, pas la dernière soirée.
func TestTheWholeHistoryCounts(t *testing.T) {
	db := openLibrary(t)
	for id := 100; id < 130; id++ {
		addFilm(t, id, id, thriller)
		watch(t, id, true, evening.AddDate(-2, 0, 0))
	}
	addFilm(t, 1, 1, comedy)
	watch(t, 1, true, evening.AddDate(0, 0, -1))
	addFilm(t, 2, 2, comedy)
	addFilm(t, 3, 3, thriller)
	history, err := historyOf(db, 1, models.TypeMovie, evening)
	if err != nil || len(history) != 31 {
		t.Fatalf("%d titres, %v", len(history), err)
	}
	taste := profileOf(history, func(s seen) (title, float64) { return s.title, s.weight })
	library := profileOf([]candidate{{title: title{genres: []int{comedy}}}, {title: title{genres: []int{thriller}}}},
		func(c candidate) (title, float64) { return c.title, 1 })
	if taste.affinity(title{genres: []int{thriller}}, library) <= taste.affinity(title{genres: []int{comedy}}, library) {
		t.Error("la comédie d'hier l'emporte sur trente thrillers")
	}
}

func TestAnAbandonedFilmCountsAgainstItsKind(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, comedy)
	addFilm(t, 2, 102, thriller)
	exec(t, `UPDATE medias SET duration = 6000`)
	watch(t, 1, false, evening.AddDate(0, -3, 0))
	watch(t, 2, true, evening.AddDate(0, 0, -1))
	history, err := historyOf(db, 1, models.TypeMovie, evening)
	if err != nil || len(history) != 2 || history[0].weight <= 0 || history[1].weight >= 0 {
		t.Errorf("historique = %+v, %v", history, err)
	}
	// Commencé hier : on n'en conclut rien.
	exec(t, `UPDATE progressions SET updated_at = ? WHERE media_id = 1`, evening.UTC().Format(time.DateTime))
	if history, _ = historyOf(db, 1, models.TypeMovie, evening); len(history) != 1 {
		t.Errorf("historique = %+v", history)
	}
}

func TestASagaIsProposedInOrder(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller)
	addFilm(t, 2, 102, thriller)
	addFilm(t, 3, 103, thriller)
	for id, year := range map[int]string{1: "2001-01-01", 2: "2003-01-01", 3: "2005-01-01"} {
		exec(t, `UPDATE medias SET release_date = ? WHERE id = ?`, year, id)
		describe(t, "movie", 100+id, `{"collection":5}`, 6+float64(id), 5000)
	}
	watch(t, 1, true, evening)
	if ideas := ideasOf(t, db, 1, evening); len(ideas) != 2 || ideas[0] != film(2, 1) {
		t.Errorf("idées = %+v", ideas)
	}
}

// Sans historique, l'avis du public départage, et trois votes ne font pas un
// chef-d'œuvre.
func TestWithoutHistoryTheBestRatedLeads(t *testing.T) {
	db := openLibrary(t)
	for id, votes := range map[int]int{1: 3, 2: 9000, 3: 9000} {
		addFilm(t, id, 100+id)
		describe(t, "movie", 100+id, `{}`, map[int]float64{1: 10, 2: 8.4, 3: 5}[id], votes)
	}
	if idea, _ := ideaOf(t, db, 1, evening); idea.MediaID != 2 {
		t.Errorf("idée = %+v", idea)
	}
}

func TestATitleOfTheAccountsOwnListsComesFirst(t *testing.T) {
	db := openLibrary(t)
	addFilm(t, 1, 101, thriller)
	addFilm(t, 2, 102, thriller)
	exec(t, `INSERT INTO watch_lists (id, owner_id, kind, name, created_at, updated_at) VALUES (1, 1, 'watch_later', '', 0, 0), (2, 2, 'custom', 'à un autre', 0, 0)`)
	exec(t, `INSERT INTO watch_list_items (list_id, media_type, media_id, added_at) VALUES (1, 'movie', 1, 0), (2, 'movie', 2, 0)`)
	if idea, _ := ideaOf(t, db, 1, evening); idea.MediaID != 1 {
		t.Errorf("idée = %+v", idea)
	}
}

// Une grande bibliothèque et des années d'historique : le choix se fait pendant
// que l'accueil s'ouvre.
func TestChoosingStaysQuickOnALargeLibrary(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2))
	some := func(n, from int) []int {
		out := make([]int, n)
		for i := range out {
			out[i] = random.IntN(from)
		}
		return out
	}
	one := func(id int) title {
		return title{id: id, genres: some(3, 19), decade: 190 + random.IntN(13),
			Traits: Traits{Makers: some(1, 2000), Cast: some(8, 9000), Keywords: some(20, 6000)}}
	}
	candidates := make([]candidate, 8000)
	for i := range candidates {
		candidates[i] = candidate{title: one(i + 1), rating: 6, votes: 500}
	}
	history := make([]seen, 2000)
	for i := range history {
		history[i] = seen{title: one(10000 + i), weight: 1}
	}
	start := time.Now()
	choose(candidates, history)
	if took := time.Since(start); took > 2*time.Second {
		t.Errorf("%v pour choisir", took)
	} else {
		t.Log(took)
	}
}
