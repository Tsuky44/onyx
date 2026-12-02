package handlers

import (
	"project-player/server/config"
	"project-player/server/httpx"
	"project-player/server/mediahub"
	"project-player/server/titleindex"
)

// requestPosters complète les affiches que le compagnon ne donne pas. nil tant
// que main ne l'a pas branché : les tests ne parlent pas à TMDB.
var requestPosters *mediahub.Posters

// StartRequestPosters branche le complément des affiches sur les listes de
// demandes. À appeler au démarrage, avant de servir.
func StartRequestPosters() { requestPosters = mediahub.NewPosters(requestPosterFromTMDB) }

// requestPosterFromTMDB lit l'affiche d'un titre dans la fiche que la recherche
// garde déjà un jour (tmdbTitleRows) : un titre cherché puis demandé ne coûte
// pas un second appel. La langue est celle de base : la même affiche sert tous
// les comptes. Un serveur sans clé TMDB n'est pas une panne à journaliser.
func requestPosterFromTMDB(mediaType string, tmdbID int) (string, error) {
	if config.TMDBAPIKey() == "" {
		return "", nil
	}
	hit := titleindex.Hit{ID: tmdbID, MediaType: mediaType}
	row, err := cachedTMDBTitleRow(httpx.Standard, hit, baseMediaLanguage().tmdbLocale())
	if err != nil || row.PosterPath == nil {
		return "", err
	}
	return *row.PosterPath, nil
}
