package indexer

import (
	"database/sql"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	"project-player/server/database"
)

// Un fichier remplacé — mise à niveau de qualité par Sonarr/Radarr, REPACK ou
// PROPER publié quelques heures après un épisode tout frais, renommage — n'a
// plus le même chemin. L'indexeur voit un fichier disparu et un fichier
// nouveau : la ligne de l'ancien est supprimée (et sa progression avec, par
// ON DELETE CASCADE), le nouveau reçoit une ligne neuve sans progression.
// L'épisode qu'on venait de regarder repassait ainsi en « non vu », et
// revenait dans « À reprendre » marqué « Nouveau ».
//
// L'ordre des deux événements n'est pas fiable (Sonarr supprime l'ancien
// avant de copier le nouveau, une copie entre disques prend des minutes, la
// surveillance traite la suppression seule). Plutôt que de parier sur le
// délai, la progression est mise de côté sous l'identité du média au moment de
// la suppression, et reprise par la ligne qui arrive avec la même identité.
// Voir l'ADR 2026-11-30-tsuky-progression-survit-au-remplacement-de-fichier.

// carryoverTTL borne la mise de côté : passé ce délai, le média a été retiré
// pour de bon et sa progression n'a plus de ligne à rejoindre.
const carryoverTTL = 30 * 24 * time.Hour

// replacementKey est ce qui reste vrai d'un média quand son fichier change :
// la série et le numéro pour un épisode, l'identifiant TMDB pour un film.
type replacementKey struct {
	movieTMDBID int
	showTMDBID  int
	showTitle   string
	season      int
	episode     int
}

func (k replacementKey) String() string {
	switch {
	case k.movieTMDBID > 0:
		return fmt.Sprintf("movie:%d", k.movieTMDBID)
	case k.showTMDBID > 0:
		return fmt.Sprintf("episode:tmdb:%d:%d:%d", k.showTMDBID, k.season, k.episode)
	default:
		return fmt.Sprintf("episode:title:%s:%d:%d", k.showTitle, k.season, k.episode)
	}
}

// replacementKeyOf lit l'identité de la ligne id. Un film sans TMDB ou un
// épisode sans numéro n'en a pas : rien ne dirait qu'un autre fichier est le
// même, et deviner rattacherait la progression au mauvais titre.
func replacementKeyOf(id int) (replacementKey, bool) {
	var mediaType, showTitle string
	var tmdbID, season, episode, showTMDBID int
	err := database.DB.QueryRow(`
		SELECT m.type, COALESCE(m.tmdb_id, 0), COALESCE(m.season_number, 0),
		       COALESCE(m.episode_number, 0), COALESCE(sh.tmdb_id, 0), COALESCE(sh.title, '')
		FROM medias m
		LEFT JOIN medias se ON se.id = m.parent_id AND se.type = 'season'
		LEFT JOIN medias sh ON sh.id = se.parent_id AND sh.type = 'show'
		WHERE m.id = ?`, id,
	).Scan(&mediaType, &tmdbID, &season, &episode, &showTMDBID, &showTitle)
	if err != nil {
		return replacementKey{}, false
	}
	switch mediaType {
	case "movie":
		if tmdbID > 0 {
			return replacementKey{movieTMDBID: tmdbID}, true
		}
	case "episode":
		showTitle = strings.ToLower(strings.TrimSpace(showTitle))
		if episode > 0 && (showTMDBID > 0 || showTitle != "") {
			return replacementKey{showTMDBID: showTMDBID, showTitle: showTitle, season: season, episode: episode}, true
		}
	}
	return replacementKey{}, false
}

// siblingsOf liste les autres lignes de la même identité, avec leur fichier.
func siblingsOf(k replacementKey, exceptID int) (map[int]string, error) {
	var rows *sql.Rows
	var err error
	if k.movieTMDBID > 0 {
		rows, err = database.DB.Query(`SELECT id, COALESCE(file_path, ''), 0, '' FROM medias
			WHERE type = 'movie' AND tmdb_id = ? AND id != ?`, k.movieTMDBID, exceptID)
	} else {
		// Le titre se compare ici et non en SQL : LOWER de SQLite ignore les
		// lettres accentuées, et replacementKeyOf a mis le titre en minuscules
		// avec Go.
		rows, err = database.DB.Query(`SELECT ep.id, COALESCE(ep.file_path, ''),
			       COALESCE(sh.tmdb_id, 0), COALESCE(sh.title, '')
			FROM medias ep
			JOIN medias se ON se.id = ep.parent_id AND se.type = 'season'
			JOIN medias sh ON sh.id = se.parent_id AND sh.type = 'show'
			WHERE ep.type = 'episode' AND ep.season_number = ? AND ep.episode_number = ?
			  AND ep.id != ?`, k.season, k.episode, exceptID)
	}
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[int]string{}
	for rows.Next() {
		var id, showTMDBID int
		var path, showTitle string
		if err := rows.Scan(&id, &path, &showTMDBID, &showTitle); err != nil {
			return nil, err
		}
		if k.movieTMDBID <= 0 {
			if k.showTMDBID > 0 && showTMDBID != k.showTMDBID {
				continue
			}
			if k.showTMDBID <= 0 && strings.ToLower(strings.TrimSpace(showTitle)) != k.showTitle {
				continue
			}
		}
		out[id] = path
	}
	return out, rows.Err()
}

// upsertNewerProgress écrit la progression lue par source sur mediaID ; la
// plus récente des deux gagne, comme pour une lecture rejouée hors ligne.
// « WHERE true » lève l'ambiguïté de SQLite entre la jointure et l'UPSERT.
const upsertNewerProgress = `
	INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished, updated_at)
	%s
	ON CONFLICT(user_id, media_id) DO UPDATE SET
		current_position_seconds = excluded.current_position_seconds,
		is_finished = excluded.is_finished,
		updated_at = excluded.updated_at
	WHERE progressions.updated_at IS NULL OR progressions.updated_at < excluded.updated_at`

// carryProgressBeforeRemoval met de côté la progression de la ligne id, que
// l'indexeur s'apprête à supprimer parce que son fichier a disparu. Si une
// autre version du même média est déjà sur le disque, elle la reçoit tout de
// suite ; sinon elle attend la ligne qui arrivera avec la même identité.
func carryProgressBeforeRemoval(id int) {
	var count int
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM progressions WHERE media_id = ?`, id).Scan(&count); err != nil || count == 0 {
		return
	}
	key, ok := replacementKeyOf(id)
	if !ok {
		return
	}
	siblings, err := siblingsOf(key, id)
	if err != nil {
		log.Printf("Indexer: progression de %d non reportée (%v)", id, err)
		return
	}
	for siblingID, path := range siblings {
		if path == "" {
			continue
		}
		if _, err := os.Stat(path); err != nil {
			continue
		}
		if _, err := database.DB.Exec(fmt.Sprintf(upsertNewerProgress, `
			SELECT user_id, ?, current_position_seconds, is_finished, updated_at
			FROM progressions WHERE media_id = ? AND true`), siblingID, id); err != nil {
			log.Printf("Indexer: progression de %d non reportée sur %d (%v)", id, siblingID, err)
		}
		return
	}

	now := time.Now().UTC()
	if _, err := database.DB.Exec(`DELETE FROM progress_carryover WHERE removed_at < ?`,
		now.Add(-carryoverTTL).Unix()); err != nil {
		log.Printf("Indexer: purge des progressions mises de côté impossible (%v)", err)
	}
	if _, err := database.DB.Exec(`
		INSERT INTO progress_carryover (identity, user_id, current_position_seconds, is_finished, updated_at, removed_at)
		SELECT ?, user_id, current_position_seconds, is_finished, updated_at, ?
		FROM progressions WHERE media_id = ? AND true
		ON CONFLICT(identity, user_id) DO UPDATE SET
			current_position_seconds = excluded.current_position_seconds,
			is_finished = excluded.is_finished,
			updated_at = excluded.updated_at,
			removed_at = excluded.removed_at
		WHERE progress_carryover.updated_at IS NULL OR progress_carryover.updated_at <= excluded.updated_at`,
		key.String(), now.Unix(), id); err != nil {
		log.Printf("Indexer: progression de %d non mise de côté (%v)", id, err)
	}
}

// adoptCarriedProgress donne à la ligne id, tout juste indexée, la
// progression qu'avait l'ancien fichier du même média.
func adoptCarriedProgress(id int) {
	key, ok := replacementKeyOf(id)
	if !ok {
		return
	}
	identity := key.String()
	cutoff := time.Now().UTC().Add(-carryoverTTL).Unix()
	if _, err := database.DB.Exec(fmt.Sprintf(upsertNewerProgress, `
		SELECT user_id, ?, current_position_seconds, is_finished, updated_at
		FROM progress_carryover WHERE identity = ? AND removed_at >= ? AND true`),
		id, identity, cutoff); err != nil {
		log.Printf("Indexer: progression mise de côté non reprise par %d (%v)", id, err)
		return
	}
	if _, err := database.DB.Exec(`DELETE FROM progress_carryover WHERE identity = ?`, identity); err != nil {
		log.Printf("Indexer: progression mise de côté non effacée pour %s (%v)", identity, err)
	}
}
