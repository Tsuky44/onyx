// Package tonight choisit « des idées pour ce soir » : deux ou trois titres du
// serveur que le compte n'a pas vus, des films d'après ses films et des séries
// d'après ses séries (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir).
//
// L'historique ne sort pas du serveur : ni TMDB, ni assistant ne l'apprennent.
// Le choix part de tout ce que le compte a vu (history.go) et de ce qu'on sait
// des titres (taste.go). Les idées sont les mêmes toute
// la journée, sur tous les appareils du compte et dans la notification du soir,
// jusqu'à ce qu'il en demande une autre ou voie le titre.
package tonight

import (
	"database/sql"
	"fmt"
	"math/rand/v2"
	"time"

	"project-player/server/models"
	"project-player/server/parental"
)

const (
	// dayStartHour : à deux heures du matin, c'est encore « ce soir ». La même
	// heure que les journées du temps d'écran.
	dayStartHour = 6
	// restDays : un titre proposé ne revient pas avant ce délai, tant que le
	// serveur en a d'autres.
	restDays = 30
)

// Count est le nombre d'idées d'une soirée : un choix, sans devenir une rangée de
// plus. Un petit serveur en a parfois moins.
const Count = 3

// Idea est un titre proposé. BecauseID est le titre vu qui l'explique, un film
// pour un film et une série pour une série, 0 quand aucun ne lui ressemble assez.
type Idea struct {
	MediaID   int
	BecauseID int
	Type      models.MediaType
}

// draw tire un rang parmi n. Remplacé par les tests.
var draw = rand.IntN

// Day nomme la journée de now, dans le fuseau du serveur (TZ).
func Day(now time.Time) string {
	return now.Add(-dayStartHour * time.Hour).Format(time.DateOnly)
}

// titleKey est ce qui fait un seul titre de plusieurs fiches, comme les cartes de
// l'accueil : son numéro TMDB, ou l'opposé de son id quand il n'est pas
// identifié. Un film et une série peuvent porter le même numéro : elle ne se
// compare qu'entre titres du même type.
func titleKey(alias string) string {
	return "COALESCE(NULLIF(" + alias + ".tmdb_id, 0), -" + alias + ".id)"
}

// playedFrom rend le FROM ... WHERE des titres de ce type que le compte ?1 a
// lus : p est la progression, w le titre. Une série l'est par ses épisodes, rangés
// dans une saison ou posés directement sous elle.
func playedFrom(kind models.MediaType) string {
	if kind == models.TypeShow {
		return `
			FROM progressions p
			JOIN medias e ON e.id = p.media_id AND e.type = 'episode'
			JOIN medias up ON up.id = e.parent_id
			JOIN medias w ON w.id = CASE up.type WHEN 'season' THEN up.parent_id ELSE up.id END AND w.type = 'show'
			WHERE p.user_id = ?1`
	}
	return `
			FROM progressions p JOIN medias w ON w.id = p.media_id AND w.type = 'movie'
			WHERE p.user_id = ?1`
}

// Of rend les idées du jour du compte, choisies au premier appel, dans l'ordre où
// elles se montrent. Vide quand le serveur n'a plus rien à lui proposer.
func Of(db *sql.DB, userID int, limit parental.Limit, now time.Time) ([]Idea, error) {
	open, err := current(db, userID, limit, now)
	if err != nil {
		return nil, err
	}
	if len(open) < Count {
		if err := fill(db, userID, limit, now, open); err != nil {
			return nil, err
		}
		if open, err = current(db, userID, limit, now); err != nil {
			return nil, err
		}
	}
	ideas := make([]Idea, 0, Count)
	for slot := range Count {
		if idea, ok := open[slot]; ok {
			ideas = append(ideas, idea)
		}
	}
	return ideas, nil
}

// fill choisit une idée pour chaque place libre. Une idée écartée est remplacée à
// sa place : à l'écran, les autres ne bougent pas.
func fill(db *sql.DB, userID int, limit parental.Limit, now time.Time, open map[int]Idea) error {
	tastes := map[models.MediaType][]seen{}
	for _, kind := range []models.MediaType{models.TypeMovie, models.TypeShow} {
		found, err := historyOf(db, userID, kind, now)
		if err != nil {
			return err
		}
		tastes[kind] = found
	}
	for slot, kind := range kindsFor(tastes) {
		if _, taken := open[slot]; taken {
			continue
		}
		other := models.TypeShow
		if kind == models.TypeShow {
			other = models.TypeMovie
		}
		// Un serveur sans séries propose trois films, et l'inverse.
		for _, kind := range []models.MediaType{kind, other} {
			candidates, err := candidatesFor(db, userID, kind, limit, now)
			if err != nil {
				return err
			}
			if len(candidates) == 0 {
				continue
			}
			idea := choose(candidates, tastes[kind])
			// Deux appareils qui ouvrent l'accueil ensemble : le second garde les
			// idées du premier.
			if _, err := db.Exec(`
				INSERT INTO tonight_ideas (user_id, day, slot, media_id, because_id) VALUES (?, ?, ?, ?, NULLIF(?, 0))
				ON CONFLICT DO NOTHING`,
				userID, Day(now), slot, idea.MediaID, idea.BecauseID); err != nil {
				return fmt.Errorf("save tonight idea: %w", err)
			}
			break
		}
	}
	return nil
}

// kindsFor donne le type de chaque place : un film, une série, puis ce que le
// compte regarde le plus.
func kindsFor(tastes map[models.MediaType][]seen) [Count]models.MediaType {
	third := models.TypeMovie
	if len(tastes[models.TypeShow]) > len(tastes[models.TypeMovie]) {
		third = models.TypeShow
	}
	return [Count]models.MediaType{models.TypeMovie, models.TypeShow, third}
}

// Pass écarte une idée du jour : une autre prendra sa place. mediaID est celle
// que la personne avait sous les yeux, dans l'un ou l'autre de ses fichiers ;
// une autre a pu la remplacer depuis un autre appareil, et celle-là n'a pas été
// refusée.
func Pass(db *sql.DB, userID, mediaID int, now time.Time) error {
	if _, err := db.Exec(`
		UPDATE tonight_ideas SET passed = 1
		WHERE user_id = ? AND day = ? AND media_id IN (
			SELECT m.id FROM medias m JOIN medias own ON own.type = m.type AND `+titleKey("own")+` = `+titleKey("m")+`
			WHERE own.id = ?)`,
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

// current relit les idées déjà choisies, par place. Celle qui ne tient plus (le
// compte a vu le titre, ou n'y a plus droit) est écartée : l'index n'en laisse
// qu'une par place, et la suivante ne pourrait pas s'enregistrer.
func current(db *sql.DB, userID int, limit parental.Limit, now time.Time) (map[int]Idea, error) {
	watched := func(kind models.MediaType) string {
		return titleKey("m") + ` IN (SELECT ` + titleKey("w") + playedFrom(kind) + ` AND p.is_finished = 1)`
	}
	rows, err := db.Query(`
		SELECT t.slot, t.media_id, COALESCE(t.because_id, 0), m.type,
			COALESCE((NOT CASE m.type WHEN 'show' THEN `+watched(models.TypeShow)+` ELSE `+watched(models.TypeMovie)+` END`+limit.And("m")+`), 0)
		FROM tonight_ideas t JOIN medias m ON m.id = t.media_id
		WHERE t.user_id = ?1 AND t.day = ?2 AND t.passed = 0`,
		userID, Day(now))
	if err != nil {
		return nil, fmt.Errorf("load tonight ideas: %w", err)
	}
	defer rows.Close()
	open := map[int]Idea{}
	var stale []int
	for rows.Next() {
		var slot int
		var idea Idea
		var holds bool
		if err := rows.Scan(&slot, &idea.MediaID, &idea.BecauseID, &idea.Type, &holds); err != nil {
			return nil, fmt.Errorf("scan tonight idea: %w", err)
		}
		if holds {
			open[slot] = idea
		} else {
			stale = append(stale, idea.MediaID)
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("load tonight ideas: %w", err)
	}
	rows.Close()
	for _, mediaID := range stale {
		if err := Pass(db, userID, mediaID, now); err != nil {
			return nil, err
		}
	}
	return open, nil
}

// hasEpisodes écarte une série sans rien à lire.
const hasEpisodes = ` AND EXISTS (
				SELECT 1 FROM medias c WHERE c.parent_id = m.id AND (c.type = 'episode'
					OR EXISTS (SELECT 1 FROM medias e WHERE e.parent_id = c.id AND e.type = 'episode')))`

// candidatesFor rend les titres de ce type que le compte n'a ni vus ni commencés.
// Ceux proposés ces derniers jours ne reviennent que si le serveur n'a rien
// d'autre, et ceux d'aujourd'hui jamais.
func candidatesFor(db *sql.DB, userID int, kind models.MediaType, limit parental.Limit, now time.Time) ([]candidate, error) {
	playable := ""
	if kind == models.TypeShow {
		playable = hasEpisodes
	}
	since := Day(now.AddDate(0, 0, -restDays))
	for _, from := range []string{since, Day(now)} {
		found, err := loadCandidates(db, `
			WHERE m.type = ?3 AND COALESCE(m.poster_url, '') != ''`+limit.And("m")+playable+`
			  AND `+titleKey("m")+` NOT IN (
				SELECT `+titleKey("w")+playedFrom(kind)+` AND (p.is_finished = 1 OR p.current_position_seconds > 0))
			  AND `+titleKey("m")+` NOT IN (
				SELECT `+titleKey("w")+` FROM tonight_ideas t JOIN medias w ON w.id = t.media_id AND w.type = ?3
				WHERE t.user_id = ?1 AND t.day >= ?2)`, userID, from, string(kind))
		if err != nil || len(found) > 0 {
			return found, err
		}
	}
	return nil, nil
}
