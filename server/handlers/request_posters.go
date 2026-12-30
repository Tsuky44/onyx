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

// requestPosterFromTMDB lit l'affiche et la date de sortie d'un titre dans la
// fiche que la recherche garde déjà un jour (tmdbTitleRows) : un titre cherché
// puis demandé ne coûte pas un second appel. La langue est celle de base : la
// même affiche sert tous les comptes. La date est celle du film, ou la
// première diffusion d'une série. Un serveur sans clé TMDB n'est pas une
// panne à journaliser.
func requestPosterFromTMDB(mediaType string, tmdbID int) (mediahub.TitleFacts, error) {
	if config.TMDBAPIKey() == "" {
		return mediahub.TitleFacts{}, nil
	}
	hit := titleindex.Hit{ID: tmdbID, MediaType: mediaType}
	row, err := cachedTMDBTitleRow(httpx.Standard, hit, baseMediaLanguage().tmdbLocale())
	if err != nil {
		return mediahub.TitleFacts{}, err
	}
	facts := mediahub.TitleFacts{ReleaseDate: row.ReleaseDate}
	if mediaType == "tv" {
		facts.ReleaseDate = row.FirstAirDate
	}
	if row.PosterPath != nil {
		facts.Poster = *row.PosterPath
	}
	if row.BackdropPath != nil {
		facts.Backdrop = *row.BackdropPath
	}
	return facts, nil
}
