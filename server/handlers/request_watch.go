package handlers

import (
	"log"

	"project-player/server/database"
)

// Ce que le compte a déjà vu d'une série, sur sa fiche de demande.
//
// La fiche d'une demande dessine les saisons et les épisodes de TMDB, pas ceux
// de la bibliothèque : rien n'y disait où on en était d'une série qu'on suit
// au fil des demandes. Les épisodes vus se retrouvent par leur numéro de
// saison et d'épisode, les seuls repères communs à TMDB et à la bibliothèque.

// watchedRequestEpisodes rend, par numéro de saison puis d'épisode, les
// épisodes de la série TMDB que le compte a finis. Vide quand la série n'est
// pas dans la bibliothèque ou que rien n'est vu ; une base muette aussi : la
// fiche se passe de ce repère plutôt que d'échouer.
//
// Même règle que loadSeasonWatchStats : un épisode sans fichier est un
// emplacement TMDB et ne compte pas.
func watchedRequestEpisodes(tmdbID, userID int) map[int]map[int]bool {
	watched := map[int]map[int]bool{}
	rows, err := database.DB.Query(`
		SELECT COALESCE(season.season_number, 0), season.title, COALESCE(ep.episode_number, 0)
		FROM medias ep
		JOIN medias season ON ep.parent_id = season.id AND season.type = 'season'
		JOIN medias show ON season.parent_id = show.id AND show.type = 'show'
		JOIN progressions p ON p.media_id = ep.id AND p.user_id = ?
		WHERE ep.type = 'episode'
		  AND ep.file_path IS NOT NULL AND ep.file_path != ''
		  AND p.is_finished != 0
		  AND show.tmdb_id = ?`, userID, tmdbID)
	if err != nil {
		log.Printf("Request watch: %v", err)
		return watched
	}
	defer rows.Close()

	for rows.Next() {
		var season, episode int
		var seasonTitle string
		if err := rows.Scan(&season, &seasonTitle, &episode); err != nil {
			log.Printf("Request watch scan: %v", err)
			continue
		}
		// Comme loadLocalSeasons : une saison sans numéro le tire de son titre.
		if season <= 0 {
			season = seasonNumberFromTitle(seasonTitle)
		}
		if episode <= 0 {
			continue
		}
		if watched[season] == nil {
			watched[season] = map[int]bool{}
		}
		watched[season][episode] = true
	}
	if err := rows.Err(); err != nil {
		log.Printf("Request watch rows: %v", err)
	}
	return watched
}
