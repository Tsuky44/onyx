package indexer

import (
	"database/sql"
	"fmt"
	"log"
	"sync"
	"time"

	"project-player/server/database"
	"project-player/server/episodeorder"
	"project-player/server/safego"
)

// La bibliothèque suit le rangement de ses fichiers (ADR
// 2026-12-08-tsuky-la-bibliotheque-suit-le-rangement-des-fichiers). Une série
// dont des épisodes n'ont pas trouvé leur fiche TMDB est peut-être rangée dans
// un autre découpage que la diffusion : Blue Box S02E05 n'existe pas chez TMDB,
// qui n'a qu'une saison, mais existe dans son groupe « Seasons ». Après chaque
// scan, Onyx cherche l'ordre qui relie ces fichiers à TMDB, sans rien demander
// à MediaHub.

// reconcileRetry : une série dont les fichiers restent sans fiche (un épisode
// que TMDB n'a pas encore) n'est pas relue à chaque scan, seulement quand son
// nombre d'épisodes sans fiche change, ou une fois cette durée passée.
const reconcileRetry = 12 * time.Hour

var reconcile = struct {
	run   sync.Mutex
	mu    sync.Mutex
	tried map[int]reconcileAttempt
}{tried: map[int]reconcileAttempt{}}

type reconcileAttempt struct {
	at        time.Time
	unmatched int
}

// ReconcileEpisodeOrdersAsync fait reconcileEpisodeOrders sur toute la
// bibliothèque, en tâche de fond : c'est la fin d'un scan complet.
func ReconcileEpisodeOrdersAsync() {
	if tmdbAPIKey() == "" {
		return
	}
	go safego.Run("episode order from files", func() { reconcileEpisodeOrders(nil) })
}

// reconcileEpisodeOrders cherche l'ordre que suivent les séries des épisodes
// donnés, ou de toute la bibliothèque quand episodeIDs est nil. Seules les
// séries qui ont des épisodes sans fiche TMDB sont regardées. Elle bloque :
// l'appelant est déjà en tâche de fond (file d'après-scan du moniteur). Lancée
// depuis le scan lui-même, elle survivait aux tests qui réinitialisent la
// base, et `go test -race` le relevait.
func reconcileEpisodeOrders(episodeIDs []int) {
	if tmdbAPIKey() == "" || (episodeIDs != nil && len(episodeIDs) == 0) {
		return
	}
	reconcile.run.Lock()
	defer reconcile.run.Unlock()
	shows, err := showsWithUnmatchedEpisodes(episodeIDs)
	if err != nil {
		log.Printf("TMDB: ordre des épisodes d'après les fichiers: %v", err)
		return
	}
	for _, tmdbID := range shows {
		if err := reconcileShowEpisodeOrder(tmdbID, time.Now()); err != nil {
			log.Printf("TMDB: ordre des épisodes de tv %d d'après les fichiers: %v", tmdbID, err)
		}
	}
}

func reconcileShowEpisodeOrder(tmdbID int, now time.Time) error {
	episodes, err := showEpisodes(tmdbID)
	if err != nil {
		return err
	}
	files := make([][2]int, 0, len(episodes))
	var unmatched []showEpisode
	for _, ep := range episodes {
		files = append(files, [2]int{ep.season, ep.number})
		if !ep.matched {
			unmatched = append(unmatched, ep)
		}
	}
	if len(unmatched) == 0 || !shouldReconcile(tmdbID, len(unmatched), now) {
		return nil
	}

	changed, err := episodeorder.FromFiles(tmdbID, files)
	if err != nil {
		// TMDB muet : la série se relira au prochain scan, pas dans 12 h.
		forgetReconcileAttempt(tmdbID)
		return err
	}
	if changed {
		log.Printf("TMDB: tv %d suit maintenant l'ordre de ses fichiers (%q)", tmdbID, episodeorder.For(tmdbID).GroupID)
		reenrichEpisodes(tmdbID, episodes)
		return nil
	}
	// Même ordre : des épisodes indexés avant que l'ordre ne soit connu
	// gardent « Épisode N » tant qu'on ne les relit pas.
	reenrichEpisodes(tmdbID, unmatched)
	return nil
}

func shouldReconcile(tmdbID, unmatched int, now time.Time) bool {
	reconcile.mu.Lock()
	defer reconcile.mu.Unlock()
	last, ok := reconcile.tried[tmdbID]
	if ok && last.unmatched == unmatched && now.Sub(last.at) < reconcileRetry {
		return false
	}
	reconcile.tried[tmdbID] = reconcileAttempt{at: now, unmatched: unmatched}
	return true
}

func forgetReconcileAttempt(tmdbID int) {
	reconcile.mu.Lock()
	defer reconcile.mu.Unlock()
	delete(reconcile.tried, tmdbID)
}

// showsWithUnmatchedEpisodes rend les séries identifiées chez TMDB dont un
// épisode n'a pas de fiche : parmi les épisodes donnés, ou partout.
func showsWithUnmatchedEpisodes(episodeIDs []int) ([]int, error) {
	const query = `
		SELECT DISTINCT show_m.tmdb_id
		FROM medias ep
		JOIN medias season ON ep.parent_id = season.id AND season.type = 'season'
		JOIN medias show_m ON season.parent_id = show_m.id AND show_m.type = 'show'
		WHERE ep.type = 'episode' AND COALESCE(ep.tmdb_id, 0) = 0 AND COALESCE(show_m.tmdb_id, 0) > 0`
	if episodeIDs == nil {
		return queryInts(query)
	}
	seen := map[int]bool{}
	var shows []int
	for _, id := range episodeIDs {
		found, err := queryInts(query+` AND ep.id = ?`, id)
		if err != nil {
			return nil, err
		}
		for _, tmdbID := range found {
			if !seen[tmdbID] {
				seen[tmdbID] = true
				shows = append(shows, tmdbID)
			}
		}
	}
	return shows, nil
}

func queryInts(query string, args ...any) ([]int, error) {
	rows, err := database.DB.Query(query, args...)
	if err != nil {
		return nil, fmt.Errorf("séries à épisodes sans fiche: %w", err)
	}
	defer rows.Close()
	var out []int
	for rows.Next() {
		var v sql.NullInt64
		if err := rows.Scan(&v); err != nil {
			return nil, fmt.Errorf("séries à épisodes sans fiche: %w", err)
		}
		if v.Valid {
			out = append(out, int(v.Int64))
		}
	}
	return out, rows.Err()
}
