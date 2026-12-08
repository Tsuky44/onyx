package indexer

import (
	"fmt"
	"log"
	"time"

	"project-player/server/database"
	"project-player/server/safego"
)

// RefreshShowEpisodeOrder relit chez TMDB chaque épisode des séries de cet
// identifiant, après que leur ordre a changé (ADR
// 2026-12-07-tsuky-ordre-des-episodes-d-une-serie). Un fichier S02E05 indexé
// avant qu'Onyx ne sache que Blue Box suit le groupe « Seasons » portait
// « Épisode 5 » et aucune fiche : il devient l'épisode 30 de la diffusion,
// avec son titre, son image et sa date. En tâche de fond : une saison entière
// coûte un appel TMDB par épisode.
func RefreshShowEpisodeOrder(showTMDBID int) {
	if showTMDBID <= 0 || tmdbAPIKey() == "" {
		return
	}
	go safego.Run("episode order refresh", func() {
		if err := refreshShowEpisodeOrder(showTMDBID); err != nil {
			log.Printf("TMDB: ordre des épisodes de tv %d: %v", showTMDBID, err)
		}
	})
}

func refreshShowEpisodeOrder(showTMDBID int) error {
	episodes, err := showEpisodes(showTMDBID)
	if err != nil {
		return err
	}
	reenrichEpisodes(showTMDBID, episodes)
	return nil
}

// showEpisode est un épisode indexé d'une série, numéroté comme son fichier ;
// matched dit s'il a trouvé sa fiche TMDB.
type showEpisode struct {
	id, season, number int
	matched            bool
}

// showEpisodes rend les épisodes indexés des séries de cet identifiant TMDB
// dont la saison et le numéro se lisent.
func showEpisodes(showTMDBID int) ([]showEpisode, error) {
	rows, err := database.DB.Query(`
		SELECT ep.id, COALESCE(ep.file_path, ''), ep.title, season.title,
		       COALESCE(ep.season_number, 0), COALESCE(ep.episode_number, 0),
		       COALESCE(ep.tmdb_id, 0)
		FROM medias ep
		JOIN medias season ON ep.parent_id = season.id AND season.type = 'season'
		JOIN medias show_m ON season.parent_id = show_m.id AND show_m.type = 'show'
		WHERE ep.type = 'episode' AND show_m.tmdb_id = ?`, showTMDBID)
	if err != nil {
		return nil, fmt.Errorf("épisodes: %w", err)
	}
	defer rows.Close()
	var episodes []showEpisode
	for rows.Next() {
		var id, storedSeason, storedEpisode, episodeTMDBID int
		var filePath, title, seasonTitle string
		if err := rows.Scan(&id, &filePath, &title, &seasonTitle, &storedSeason, &storedEpisode, &episodeTMDBID); err != nil {
			return nil, fmt.Errorf("lecture d'un épisode: %w", err)
		}
		season, number := resolveEpisodeNumbers(filePath, title, seasonTitle, storedSeason, storedEpisode)
		if season > 0 && number > 0 {
			episodes = append(episodes, showEpisode{id, season, number, episodeTMDBID > 0})
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("lecture des épisodes: %w", err)
	}
	return episodes, nil
}

// reenrichEpisodes relit chez TMDB les épisodes donnés, dans l'ordre que la
// série suit maintenant.
func reenrichEpisodes(showTMDBID int, episodes []showEpisode) {
	for _, ep := range episodes {
		if err := reenrichEpisode(ep.id, showTMDBID, ep.season, ep.number); err != nil {
			log.Printf("TMDB: ordre des épisodes de tv %d, épisode %d: %v", showTMDBID, ep.id, err)
		}
		time.Sleep(120 * time.Millisecond)
	}
}

// reenrichEpisode est enrichEpisodeFromTMDB qui remplace aussi la date et
// l'identifiant TMDB : sous un autre ordre, le même fichier est un autre
// épisode de la diffusion. Rien ne change quand TMDB ne répond pas.
func reenrichEpisode(episodeID, showTMDBID, seasonNum, episodeNum int) error {
	title, overview, posterURL, airDate, episodeTMDBID := fetchTMDBEpisode(showTMDBID, seasonNum, episodeNum)
	if episodeTMDBID == 0 {
		return nil
	}
	if title == "" {
		title = fallbackEpisodeTitle(seasonNum, episodeNum)
	}
	_, err := database.DB.Exec(`
		UPDATE medias SET
			title = ?,
			overview = CASE WHEN ? != '' THEN ? ELSE overview END,
			poster_url = CASE WHEN ? != '' THEN ? ELSE poster_url END,
			release_date = CASE WHEN ? != '' THEN ? ELSE release_date END,
			tmdb_id = ?
		WHERE id = ? AND type = 'episode'`,
		title, overview, overview, posterURL, posterURL, airDate, airDate, episodeTMDBID, episodeID)
	if err != nil {
		return fmt.Errorf("mise à jour: %w", err)
	}
	return nil
}
