package handlers

import "project-player/server/episodeorder"

// FetchLibrarySeasonEpisodes rend les épisodes TMDB d'une saison numérotée
// comme les fichiers de la bibliothèque. Une série qui suit un groupe
// d'épisodes (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie) a des
// saisons que TMDB ne connaît pas : la saison 2 de Blue Box réunit les
// épisodes 26 à 37 de la saison 1 de diffusion. On lit ces saisons de
// diffusion (une fois chacune, en cache) et on renumérote dans le groupe.
// Sans groupe, ou pour une saison que le groupe ne liste pas, c'est
// FetchTMDBSeasonEpisodes tel quel.
func FetchLibrarySeasonEpisodes(tmdbID, seasonNumber int, lang mediaLanguage) []TMDBEpisodeSummary {
	if episodes, ok := groupSeasonEpisodes(tmdbID, seasonNumber, lang); ok {
		return episodes
	}
	return FetchTMDBSeasonEpisodes(tmdbID, seasonNumber, lang)
}

// groupSeasonEpisodes rend les épisodes d'une saison du groupe que la série
// suit, numérotés dans le groupe ; ok est faux quand la série suit l'ordre de
// diffusion ou que le groupe ne liste pas cette saison, et l'appelant lit
// alors TMDB tel quel.
func groupSeasonEpisodes(tmdbID, seasonNumber int, lang mediaLanguage) (episodes []TMDBEpisodeSummary, ok bool) {
	pairs := episodeorder.For(tmdbID).Season(seasonNumber)
	if len(pairs) == 0 {
		return nil, false
	}
	return episodesInGroupSeason(pairs, func(season int) []TMDBEpisodeSummary {
		return FetchTMDBSeasonEpisodes(tmdbID, season, lang)
	}), true
}

// FetchLibraryShowSeasons rend les saisons d'une série numérotées comme ses
// fichiers : celles du groupe qu'elle suit, sinon celles de TMDB
// (FetchTMDBShowSeasons). Une saison du groupe prend le nombre d'épisodes du
// groupe, et l'affiche, le résumé et la date de la saison de diffusion
// seulement quand elle en est le début : la saison 2 de Blue Box n'a pas à
// porter l'affiche ni la date de la saison 1 de diffusion.
func FetchLibraryShowSeasons(tmdbID int, lang mediaLanguage) []TMDBSeasonSummary {
	aired := FetchTMDBShowSeasons(tmdbID, lang)
	order := episodeorder.For(tmdbID)
	if order.IsAired() || len(aired) == 0 {
		return aired
	}
	return seasonsInGroup(order, aired, lang)
}

func seasonsInGroup(order episodeorder.Mapping, aired []TMDBSeasonSummary, lang mediaLanguage) []TMDBSeasonSummary {
	byNumber := make(map[int]TMDBSeasonSummary, len(aired))
	for _, season := range aired {
		byNumber[season.Number] = season
	}
	var out []TMDBSeasonSummary
	for number := 1; ; number++ {
		pairs := order.Season(number)
		if len(pairs) == 0 {
			break
		}
		season := TMDBSeasonSummary{Number: number, Name: lang.seasonLabel(number), EpisodeCount: len(pairs)}
		if first := pairs[0]; first[1] == 1 {
			if src, ok := byNumber[first[0]]; ok {
				season.Overview, season.PosterPath, season.AirDate = src.Overview, src.PosterPath, src.AirDate
			}
		}
		out = append(out, season)
	}
	if len(out) == 0 {
		// Un groupe sans saison 1 (ses saisons commencent à 0, ou ailleurs) :
		// mieux vaut les saisons de diffusion qu'une liste vide.
		return aired
	}
	return out
}

// episodesInGroupSeason assemble une saison du groupe à partir des saisons de
// diffusion que fetch rend. Un épisode que TMDB ne liste pas encore dans sa
// saison est omis, comme FetchTMDBSeasonEpisodes l'omettrait.
func episodesInGroupSeason(pairs [][2]int, fetch func(season int) []TMDBEpisodeSummary) []TMDBEpisodeSummary {
	aired := map[int]map[int]TMDBEpisodeSummary{}
	out := make([]TMDBEpisodeSummary, 0, len(pairs))
	for i, pair := range pairs {
		episodes, ok := aired[pair[0]]
		if !ok {
			episodes = map[int]TMDBEpisodeSummary{}
			for _, ep := range fetch(pair[0]) {
				episodes[ep.Number] = ep
			}
			aired[pair[0]] = episodes
		}
		ep, ok := episodes[pair[1]]
		if !ok {
			continue
		}
		ep.Number = i + 1
		out = append(out, ep)
	}
	return out
}
