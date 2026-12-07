package handlers

import (
	"project-player/server/calendar"
	"project-player/server/episodeorder"
)

// Le programme TMDB du calendrier est dans l'ordre de diffusion ; une série
// qui suit un groupe d'épisodes (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie)
// a ses fichiers, et doit avoir ses numéros affichés, dans l'ordre du groupe :
// Blue Box S02E09 et non S01E34. Les identifiants des sorties restent ceux de
// la diffusion, stables quel que soit l'ordre choisi.

// calendarEpisodeOrders lit en une requête l'ordre des séries du calendrier.
func calendarEpisodeOrders(interests []calendar.Interest) map[int]episodeorder.Mapping {
	var ids []int
	for _, it := range interests {
		if it.Kind == calendar.KindShow {
			ids = append(ids, it.TMDBID)
		}
	}
	return episodeorder.ForShows(ids)
}

// presenceInAiredOrder renumérote dans l'ordre de diffusion les épisodes que
// la bibliothèque détient, pour les reconnaître dans le programme TMDB.
func presenceInAiredOrder(presence calendar.Presence, orders map[int]episodeorder.Mapping) calendar.Presence {
	for tmdbID, order := range orders {
		held := presence.Episodes[tmdbID]
		if len(held) == 0 {
			continue
		}
		aired := make(map[[2]int]int, len(held))
		for key, mediaID := range held {
			season, episode := order.Aired(key[0], key[1])
			aired[[2]int{season, episode}] = mediaID
		}
		presence.Episodes[tmdbID] = aired
	}
	return presence
}

// numberInSeriesOrder affiche saison et épisode dans l'ordre de la série.
func numberInSeriesOrder(entries []calendar.Entry, followed []calendar.FollowedShow, orders map[int]episodeorder.Mapping) {
	if len(orders) == 0 {
		return
	}
	for i := range entries {
		order, ok := orders[entries[i].TMDBID]
		if !ok || entries[i].Kind != calendar.KindShow {
			continue
		}
		entries[i].SeasonNumber, entries[i].EpisodeNumber = order.InGroup(entries[i].SeasonNumber, entries[i].EpisodeNumber)
	}
	for i := range followed {
		order, ok := orders[followed[i].TMDBID]
		if !ok || followed[i].NextEpisode == 0 {
			continue
		}
		followed[i].NextSeason, followed[i].NextEpisode = order.InGroup(followed[i].NextSeason, followed[i].NextEpisode)
	}
}
