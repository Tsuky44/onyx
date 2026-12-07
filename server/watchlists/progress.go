package watchlists

import (
	"database/sql"
	"fmt"

	"project-player/server/models"
)

// listProgress est ce que le compte qui lit a fait d'une liste (ADR-0159).
type listProgress struct {
	watched  int
	onServer int
	next     *models.WatchListNext
	// watchedItems sont les éléments (et non les fiches) que le compte a vus :
	// le détail d'une liste en tire l'indicateur `watched` de chaque titre.
	watchedItems map[int]bool
	// shows donne, par élément série, où le compte en est (ADR-0162).
	shows map[int]showStats
}

// showStats est l'avancement d'un compte dans une série : épisodes présents
// sur le disque, terminés, et le premier qui reste à voir (0/0 : tout est vu).
type showStats struct {
	total, finished         int
	nextSeason, nextEpisode int
}

// sqlChunk borne les paramètres d'une requête `IN (…)` : une liste porte
// jusqu'à MaxItemsPerList titres et la page en lit plusieurs.
const sqlChunk = 500

// progress calcule, pour chaque liste, combien de ses titres le serveur a,
// combien le compte en a vus et lequel regarder ensuite.
//
// Le serveur tranche, pas l'app : « vu » n'est pas un pourcentage de lecture.
//   - un film est vu quand sa progression est terminée (is_finished) ;
//   - une série est vue quand chacun de ses épisodes présents sur le disque
//     l'est. Les épisodes sans fichier ne comptent pas : ce sont des
//     emplacements TMDB que le serveur n'a pas, ils laisseraient une série
//     finie à un épisode près pour toujours (comme loadShowWatchStats) ;
//   - une saison rangée seule ne compte que ses propres épisodes : on peut
//     avoir vu la saison 1 sans avoir fini la série.
//
// Le prochain titre est le premier non vu dans l'ordre de la liste, parmi les
// titres que le serveur a : un titre à demander ne se lance pas. L'ordre de la
// liste est celui de ses catégories, puis des titres hors catégorie, chacun
// dans l'ordre choisi à la main, qui est celui de l'ajout tant que personne n'y
// a touché.
func (s *Store) progress(viewerID int, listIDs []int) (map[int]listProgress, error) {
	out := map[int]listProgress{}
	if len(listIDs) == 0 {
		return out, nil
	}
	type entry struct {
		listID int
		next   models.WatchListNext
		isShow bool
	}
	rows, err := s.db.Query(fmt.Sprintf(resolvedItems+`
		SELECT r.list_id, r.id, r.resolved_id, m.type, r.season_number,
			COALESCE(NULLIF(m.title, ''), r.title),
			COALESCE(NULLIF(m.poster_url, ''), r.poster_url),
			COALESCE(NULLIF(m.release_date, ''), r.release_date)
		FROM resolved r JOIN medias m ON m.id = r.resolved_id
		LEFT JOIN watch_list_sections sec ON sec.id = r.section_id
		WHERE r.resolved_id > 0
		ORDER BY r.list_id, sec.id IS NULL, sec.position, sec.id, r.position, r.id`, placeholders(len(listIDs))), intArgs(listIDs)...)
	if err != nil {
		return nil, fmt.Errorf("load watch list progress items: %w", err)
	}
	var entries []entry
	var movieIDs, showIDs []int
	for rows.Next() {
		var e entry
		var mediaType string
		if err := rows.Scan(&e.listID, &e.next.ID, &e.next.MediaID, &mediaType, &e.next.SeasonNumber,
			&e.next.Title, &e.next.PosterURL, &e.next.ReleaseDate); err != nil {
			rows.Close()
			return nil, fmt.Errorf("scan watch list progress item: %w", err)
		}
		e.isShow = mediaType == string(models.TypeShow)
		e.next.MediaType = "movie"
		if e.isShow {
			e.next.MediaType = "show"
			showIDs = append(showIDs, e.next.MediaID)
		} else {
			movieIDs = append(movieIDs, e.next.MediaID)
		}
		entries = append(entries, e)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("load watch list progress items: %w", err)
	}

	finishedMovies := map[int]bool{}
	for _, chunk := range chunks(movieIDs) {
		rows, err := s.db.Query(fmt.Sprintf(`
			SELECT media_id FROM progressions
			WHERE user_id = ? AND COALESCE(is_finished, 0) <> 0 AND media_id IN (%s)`,
			placeholders(len(chunk))), append([]interface{}{viewerID}, intArgs(chunk)...)...)
		if err != nil {
			return nil, fmt.Errorf("load finished movies: %w", err)
		}
		for rows.Next() {
			var id int
			if err := rows.Scan(&id); err != nil {
				rows.Close()
				return nil, fmt.Errorf("scan finished movie: %w", err)
			}
			finishedMovies[id] = true
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return nil, fmt.Errorf("load finished movies: %w", err)
		}
	}

	// L'avancement se lit par saison : une série entière additionne les
	// siennes, une saison rangée seule ne lit que la sienne. La clé est
	// {fiche de la série, saison}, la saison 0 portant le total de la série.
	type seasonKey struct{ show, season int }
	statsBySeason := map[seasonKey]showStats{}
	for _, chunk := range chunks(showIDs) {
		// Le premier épisode à voir est le plus petit numéro non terminé. La
		// saison est celle de l'épisode, à défaut celle de son dossier.
		rows, err := s.db.Query(fmt.Sprintf(`
			SELECT season.parent_id,
				COALESCE(NULLIF(e.season_number, 0), season.season_number, 0) AS season_no,
				COUNT(*),
				SUM(CASE WHEN COALESCE(p.is_finished, 0) <> 0 THEN 1 ELSE 0 END),
				MIN(CASE WHEN COALESCE(p.is_finished, 0) = 0 THEN COALESCE(e.episode_number, 0) END)
			FROM medias e
			JOIN medias season ON e.parent_id = season.id AND season.type = 'season'
			LEFT JOIN progressions p ON p.media_id = e.id AND p.user_id = ?
			WHERE e.type = 'episode' AND e.file_path IS NOT NULL AND e.file_path <> ''
			  AND season.parent_id IN (%s)
			GROUP BY season.parent_id, season_no
			ORDER BY season.parent_id, season_no`, placeholders(len(chunk))),
			append([]interface{}{viewerID}, intArgs(chunk)...)...)
		if err != nil {
			return nil, fmt.Errorf("load show progress: %w", err)
		}
		for rows.Next() {
			var id, season, available, finished int
			var nextEpisode sql.NullInt64
			if err := rows.Scan(&id, &season, &available, &finished, &nextEpisode); err != nil {
				rows.Close()
				return nil, fmt.Errorf("scan show progress: %w", err)
			}
			own := showStats{total: available, finished: finished}
			if nextEpisode.Valid {
				own.nextSeason, own.nextEpisode = season, int(nextEpisode.Int64)
			}
			// Deux dossiers peuvent porter la même saison : leurs épisodes
			// s'additionnent, le plus petit numéro à voir l'emporte.
			statsBySeason[seasonKey{id, season}] = statsBySeason[seasonKey{id, season}].plus(own, false)
			// Les saisons arrivent dans l'ordre : la première qui a un
			// épisode à voir donne celui de la série.
			statsBySeason[seasonKey{id, 0}] = statsBySeason[seasonKey{id, 0}].plus(own, season != 0)
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return nil, fmt.Errorf("load show progress: %w", err)
		}
	}

	for _, e := range entries {
		p := out[e.listID]
		p.onServer++
		watched := finishedMovies[e.next.MediaID]
		if e.isShow {
			st := statsBySeason[seasonKey{e.next.MediaID, e.next.SeasonNumber}]
			watched = st.total > 0 && st.finished >= st.total
			if st.total > 0 {
				if p.shows == nil {
					p.shows = map[int]showStats{}
				}
				p.shows[e.next.ID] = st
			}
		}
		if watched {
			p.watched++
			if p.watchedItems == nil {
				p.watchedItems = map[int]bool{}
			}
			p.watchedItems[e.next.ID] = true
		} else if p.next == nil {
			next := e.next
			p.next = &next
		}
		out[e.listID] = p
	}
	return out, nil
}

// plus additionne l'avancement d'un lot d'épisodes à celui déjà compté.
// keepFirst garde le premier épisode à voir déjà trouvé (les saisons d'une
// série, lues dans l'ordre) ; sinon le plus petit numéro l'emporte (deux
// dossiers de la même saison).
func (st showStats) plus(more showStats, keepFirst bool) showStats {
	st.total += more.total
	st.finished += more.finished
	switch {
	case more.nextSeason == 0 && more.nextEpisode == 0:
	case st.nextSeason == 0 && st.nextEpisode == 0:
		st.nextSeason, st.nextEpisode = more.nextSeason, more.nextEpisode
	case !keepFirst && more.nextEpisode < st.nextEpisode:
		st.nextSeason, st.nextEpisode = more.nextSeason, more.nextEpisode
	}
	return st
}

// chunks découpe ids, sans doublon, en lots que SQLite accepte.
func chunks(ids []int) [][]int {
	seen := map[int]bool{}
	var unique []int
	for _, id := range ids {
		if !seen[id] {
			seen[id] = true
			unique = append(unique, id)
		}
	}
	var out [][]int
	for len(unique) > 0 {
		n := min(sqlChunk, len(unique))
		out = append(out, unique[:n])
		unique = unique[n:]
	}
	return out
}
