// Package tonight choisit « une idée pour ce soir » : un film du serveur que le
// compte n'a pas vu, d'après les genres de ce qu'il a regardé (ADR
// 2026-12-25-fytroz-une-idee-pour-ce-soir).
//
// Rien ne sort du serveur : ni TMDB, ni assistant. L'idée est la même toute la
// journée, sur tous les appareils du compte et dans la notification du soir,
// jusqu'à ce qu'il en demande une autre ou voie le film.
package tonight

import (
	"database/sql"
	"errors"
	"fmt"
	"math/rand/v2"
	"sort"
	"strconv"
	"strings"
	"time"

	"project-player/server/parental"
)

const (
	// dayStartHour : à deux heures du matin, c'est encore « ce soir ». La même
	// heure que les journées du temps d'écran.
	dayStartHour = 6
	// restDays : un film proposé ne revient pas avant ce délai, tant que le
	// serveur en a d'autres.
	restDays = 30
	// maxTastes : les derniers titres vus, assez pour cerner des goûts, assez
	// peu pour suivre leur changement.
	maxTastes = 20
	// shortlist : l'idée est tirée parmi les mieux notés, sans quoi deux
	// personnes aux goûts proches verraient toujours les mêmes films dans le
	// même ordre.
	shortlist = 12
	// likeEnough : en dessous, « parce que vous avez regardé » serait un
	// prétexte, pas une raison.
	likeEnough = 0.5
)

// Idea est le film proposé. BecauseID est le titre vu qui l'explique, 0 quand
// aucun ne lui ressemble assez.
type Idea struct {
	MediaID   int
	BecauseID int
}

// draw tire un rang parmi n. Remplacé par les tests.
var draw = rand.IntN

// Day nomme la journée de now, dans le fuseau du serveur (TZ).
func Day(now time.Time) string {
	return now.Add(-dayStartHour * time.Hour).Format(time.DateOnly)
}

// filmKey est ce qui fait un seul film de plusieurs fichiers, comme les cartes
// de l'accueil : son numéro TMDB, ou l'opposé de son id quand il n'est pas
// identifié.
func filmKey(alias string) string {
	return "COALESCE(NULLIF(" + alias + ".tmdb_id, 0), -" + alias + ".id)"
}

// Of rend l'idée du jour du compte, choisie au premier appel. ok est faux quand
// le serveur n'a plus rien à lui proposer.
func Of(db *sql.DB, userID int, limit parental.Limit, now time.Time) (idea Idea, ok bool, err error) {
	idea, ok, err = current(db, userID, limit, now)
	if ok || err != nil {
		return idea, ok, err
	}
	candidates, err := candidatesFor(db, userID, limit, now)
	if err != nil || len(candidates) == 0 {
		return Idea{}, false, err
	}
	tastes, err := tastesOf(db, userID)
	if err != nil {
		return Idea{}, false, err
	}
	idea = choose(candidates, tastes)
	// Deux appareils qui ouvrent l'accueil ensemble : le second garde l'idée du
	// premier.
	if _, err := db.Exec(`
		INSERT INTO tonight_ideas (user_id, day, media_id, because_id) VALUES (?, ?, ?, NULLIF(?, 0))
		ON CONFLICT DO NOTHING`,
		userID, Day(now), idea.MediaID, idea.BecauseID); err != nil {
		return Idea{}, false, fmt.Errorf("save tonight idea: %w", err)
	}
	return current(db, userID, limit, now)
}

// Pass écarte l'idée du jour : la suivante sera une autre. mediaID est celle
// que la personne avait sous les yeux, dans l'un ou l'autre de ses fichiers ;
// une autre a pu la remplacer depuis un autre appareil, et celle-là n'a pas été
// refusée.
func Pass(db *sql.DB, userID, mediaID int, now time.Time) error {
	if _, err := db.Exec(`
		UPDATE tonight_ideas SET passed = 1
		WHERE user_id = ? AND day = ? AND media_id IN (
			SELECT m.id FROM medias m
			WHERE m.type = 'movie' AND `+filmKey("m")+` = (SELECT `+filmKey("own")+` FROM medias own WHERE own.id = ?))`,
		userID, Day(now), mediaID); err != nil {
		return fmt.Errorf("pass tonight idea: %w", err)
	}
	return nil
}

// ClaimAnnouncement réserve l'annonce du soir : vrai une seule fois par compte et
// par jour, même si le serveur redémarre ou si la personne demande une autre
// idée ensuite.
func ClaimAnnouncement(db *sql.DB, userID int, now time.Time) (bool, error) {
	result, err := db.Exec(`
		UPDATE tonight_ideas SET announced = 1
		WHERE user_id = ?1 AND day = ?2 AND passed = 0
		  AND NOT EXISTS (SELECT 1 FROM tonight_ideas said WHERE said.user_id = ?1 AND said.day = ?2 AND said.announced = 1)`,
		userID, Day(now))
	if err != nil {
		return false, fmt.Errorf("claim tonight announcement: %w", err)
	}
	claimed, err := result.RowsAffected()
	return claimed > 0, err
}

// current relit l'idée déjà choisie. Quand elle ne tient plus (le compte a vu le
// film, ou n'y a plus droit), elle est écartée : l'index n'en laisse qu'une
// ouverte par jour, et la suivante ne pourrait pas s'enregistrer.
func current(db *sql.DB, userID int, limit parental.Limit, now time.Time) (Idea, bool, error) {
	var idea Idea
	var holds bool
	err := db.QueryRow(`
		SELECT t.media_id, COALESCE(t.because_id, 0), COALESCE((NOT EXISTS (
			SELECT 1 FROM progressions p JOIN medias w ON w.id = p.media_id AND w.type = 'movie'
			WHERE p.user_id = ?1 AND p.is_finished = 1 AND `+filmKey("w")+` = `+filmKey("m")+`)`+limit.And("m")+`), 0)
		FROM tonight_ideas t JOIN medias m ON m.id = t.media_id
		WHERE t.user_id = ?1 AND t.day = ?2 AND t.passed = 0`,
		userID, Day(now)).Scan(&idea.MediaID, &idea.BecauseID, &holds)
	if errors.Is(err, sql.ErrNoRows) {
		return Idea{}, false, nil
	}
	if err != nil {
		return Idea{}, false, fmt.Errorf("load tonight idea: %w", err)
	}
	if !holds {
		return Idea{}, false, Pass(db, userID, idea.MediaID, now)
	}
	return idea, true, nil
}

// title est un titre et ses genres TMDB.
type title struct {
	id     int
	genres map[int]bool
}

// candidatesFor rend les films que le compte n'a ni vus ni commencés. Ceux
// proposés ces derniers jours ne reviennent que si le serveur n'a rien d'autre,
// et ceux d'aujourd'hui jamais.
func candidatesFor(db *sql.DB, userID int, limit parental.Limit, now time.Time) ([]title, error) {
	since := Day(now.AddDate(0, 0, -restDays))
	for _, from := range []string{since, Day(now)} {
		found, err := loadTitles(db, `
			SELECT MAX(m.id), COALESCE(GROUP_CONCAT(g.genre_id), '')
			FROM medias m LEFT JOIN media_genres g ON g.media_id = m.id
			WHERE m.type = 'movie' AND COALESCE(m.poster_url, '') != ''`+limit.And("m")+`
			  AND `+filmKey("m")+` NOT IN (
				SELECT `+filmKey("w")+` FROM progressions p JOIN medias w ON w.id = p.media_id AND w.type = 'movie'
				WHERE p.user_id = ?1 AND (p.is_finished = 1 OR p.current_position_seconds > 0))
			  AND `+filmKey("m")+` NOT IN (
				SELECT `+filmKey("w")+` FROM tonight_ideas t JOIN medias w ON w.id = t.media_id
				WHERE t.user_id = ?1 AND t.day >= ?2)
			GROUP BY `+filmKey("m"), userID, from)
		if err != nil || len(found) > 0 {
			return found, err
		}
	}
	return nil, nil
}

// tastesOf rend les derniers films terminés et les dernières séries dont un
// épisode l'a été, le plus récent d'abord.
func tastesOf(db *sql.DB, userID int) ([]title, error) {
	return loadTitles(db, `
		WITH seen(id, at) AS (
			SELECT m.id, p.updated_at FROM progressions p
			JOIN medias m ON m.id = p.media_id AND m.type = 'movie'
			WHERE p.user_id = ?1 AND p.is_finished = 1
			UNION ALL
			SELECT sn.parent_id, p.updated_at FROM progressions p
			JOIN medias e ON e.id = p.media_id AND e.type = 'episode'
			JOIN medias sn ON sn.id = e.parent_id AND sn.type = 'season'
			WHERE p.user_id = ?1 AND p.is_finished = 1 AND sn.parent_id IS NOT NULL
		), latest AS (
			SELECT id, MAX(at) AS at FROM seen GROUP BY id ORDER BY MAX(at) DESC, id DESC LIMIT ?2
		)
		SELECT l.id, COALESCE((SELECT GROUP_CONCAT(genre_id) FROM media_genres WHERE media_id = l.id), '')
		FROM latest l ORDER BY l.at DESC, l.id DESC`, userID, maxTastes)
}

func loadTitles(db *sql.DB, query string, args ...any) ([]title, error) {
	rows, err := db.Query(query, args...)
	if err != nil {
		return nil, fmt.Errorf("load titles for tonight: %w", err)
	}
	defer rows.Close()
	var out []title
	for rows.Next() {
		var t title
		var genres string
		if err := rows.Scan(&t.id, &genres); err != nil {
			return nil, fmt.Errorf("scan title for tonight: %w", err)
		}
		t.genres = map[int]bool{}
		for _, text := range strings.Split(genres, ",") {
			if id, err := strconv.Atoi(text); err == nil {
				t.genres[id] = true
			}
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

// choose tire l'idée parmi les films les plus proches des goûts. candidates
// n'est pas vide. Sans goûts connus, tous se valent et le tirage décide.
func choose(candidates, tastes []title) Idea {
	type scored struct {
		Idea
		score float64
	}
	ranked := make([]scored, len(candidates))
	for i, candidate := range candidates {
		ranked[i].MediaID = candidate.id
		best := 0.0
		for rank, taste := range tastes {
			like := likeness(candidate.genres, taste.genres)
			// Le dernier titre vu compte double du vingtième.
			weighted := like * (1 - float64(rank)/float64(2*maxTastes))
			ranked[i].score += weighted
			if like >= likeEnough && weighted > best {
				best, ranked[i].BecauseID = weighted, taste.id
			}
		}
	}
	// À score égal (aucun goût, mêmes genres), l'ordre de la base ferait
	// toujours sortir les derniers fichiers ajoutés.
	for i := len(ranked) - 1; i > 0; i-- {
		j := draw(i + 1)
		ranked[i], ranked[j] = ranked[j], ranked[i]
	}
	sort.SliceStable(ranked, func(i, j int) bool { return ranked[i].score > ranked[j].score })
	return ranked[draw(min(shortlist, len(ranked)))].Idea
}

// likeness est la part de genres communs entre deux titres, de 0 à 1.
func likeness(a, b map[int]bool) float64 {
	common := 0
	for id := range a {
		if b[id] {
			common++
		}
	}
	if common == 0 {
		return 0
	}
	return float64(common) / float64(len(a)+len(b)-common)
}
