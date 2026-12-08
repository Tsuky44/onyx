package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"

	"project-player/server/episodeorder"
	"project-player/server/httpx"
	"project-player/server/mediahub"
	"project-player/server/models"
	"project-player/server/tmdb"
)

// requestSeasonInfo est une saison de la fiche de demande
// (GET /api/requests/media/:id).
type requestSeasonInfo struct {
	Number       int    `json:"number"`
	Name         string `json:"name"`
	EpisodeCount int    `json:"episodeCount"`
	PosterPath   string `json:"posterPath,omitempty"`
	AirDate      string `json:"airDate,omitempty"`
	Overview     string `json:"overview,omitempty"`
	Status       string `json:"status"`

	// AvailableEpisodes : les épisodes que la bibliothèque détient, pour
	// dire combien il en reste à venir.
	AvailableEpisodes int `json:"availableEpisodes,omitempty"`

	// WatchedEpisodes : ceux que le compte a finis (watchedRequestEpisodes).
	WatchedEpisodes int `json:"watchedEpisodes,omitempty"`

	// Requested : MediaHub suit déjà la saison (demandée, en cours, en
	// partie là). Le statut final peut dire « partielle » sans que rien
	// reste à demander : une saison qui sort, dont les épisodes à venir
	// arrivent d'eux-mêmes.
	Requested bool `json:"requested,omitempty"`

	// Resendable : la saison est demandée mais n'est jamais partie chez le
	// gestionnaire ; la redemander l'y envoie.
	Resendable bool `json:"resendable,omitempty"`

	requestState mediahub.RequestState
}

// fetchRequestShowSeasons rend les saisons d'une série pour la fiche de
// demande, et ses épisodes suivant et précédent, numérotés dans l'ordre
// qu'elle suit : celui que MediaHub a choisi (ADR
// 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub), que
// l'appelant a lu avant. Blue Box y est deux saisons, 25 + 12, comme sur les
// plateformes, et non la saison de 37 épisodes de la diffusion TMDB. Rien
// quand TMDB ne répond pas.
func fetchRequestShowSeasons(tmdbID int, lang mediaLanguage) (seasons []requestSeasonInfo, next, last *models.EpisodeAirRef) {
	resp, err := tmdb.Get(httpx.Catalog, fmt.Sprintf("/tv/%d?language=%s", tmdbID, lang.tmdbLocale()))
	if err != nil {
		return nil, nil, nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, nil, nil
	}
	type airRef struct {
		AirDate       string `json:"air_date"`
		EpisodeNumber int    `json:"episode_number"`
		SeasonNumber  int    `json:"season_number"`
	}
	var tvResp struct {
		NextEpisodeToAir *airRef `json:"next_episode_to_air"`
		LastEpisodeToAir *airRef `json:"last_episode_to_air"`
		Seasons          []struct {
			SeasonNumber int     `json:"season_number"`
			Name         string  `json:"name"`
			Overview     string  `json:"overview"`
			EpisodeCount int     `json:"episode_count"`
			PosterPath   *string `json:"poster_path"`
			AirDate      string  `json:"air_date"`
		} `json:"seasons"`
	}
	if json.NewDecoder(resp.Body).Decode(&tvResp) != nil {
		return nil, nil, nil
	}

	aired := make([]TMDBSeasonSummary, 0, len(tvResp.Seasons))
	for _, s := range tvResp.Seasons {
		if s.SeasonNumber <= 0 {
			continue
		}
		poster := ""
		if s.PosterPath != nil {
			poster = *s.PosterPath
		}
		aired = append(aired, TMDBSeasonSummary{
			Number:       s.SeasonNumber,
			Name:         s.Name,
			EpisodeCount: s.EpisodeCount,
			PosterPath:   poster,
			AirDate:      s.AirDate,
			Overview:     strings.TrimSpace(s.Overview),
		})
	}

	order := episodeorder.For(tmdbID)
	if !order.IsAired() && len(aired) > 0 {
		aired = seasonsInGroup(order, aired, lang)
	}
	for _, s := range aired {
		seasons = append(seasons, requestSeasonInfo{
			Number:       s.Number,
			Name:         s.Name,
			EpisodeCount: s.EpisodeCount,
			PosterPath:   s.PosterPath,
			AirDate:      s.AirDate,
			Overview:     s.Overview,
			Status:       "unknown",
		})
	}

	ref := func(air *airRef) *models.EpisodeAirRef {
		if air == nil || air.AirDate == "" {
			return nil
		}
		season, episode := order.InGroup(air.SeasonNumber, air.EpisodeNumber)
		return &models.EpisodeAirRef{AirDate: air.AirDate, EpisodeNumber: episode, SeasonNumber: season}
	}
	return seasons, ref(tvResp.NextEpisodeToAir), ref(tvResp.LastEpisodeToAir)
}

// requestEpisodeInfo est un épisode de la fiche de demande
// (GET /api/requests/media/:id/seasons/:num/episodes).
type requestEpisodeInfo struct {
	ID          int     `json:"id"`
	Number      int     `json:"number"`
	Name        string  `json:"name"`
	Overview    string  `json:"overview"`
	StillPath   string  `json:"stillPath,omitempty"`
	AirDate     string  `json:"airDate,omitempty"`
	Runtime     int     `json:"runtime,omitempty"`
	VoteAverage float64 `json:"rating"`
	// Watched : le compte a fini cet épisode dans la bibliothèque.
	Watched bool `json:"watched,omitempty"`
}

type requestSeasonEpisodes struct {
	TMDBID       int                  `json:"tmdbId"`
	SeasonNumber int                  `json:"seasonNumber"`
	Episodes     []requestEpisodeInfo `json:"episodes"`
}

// requestEpisodesInGroup rend les épisodes d'une saison du groupe que la
// série suit, pour la fiche de demande ; ok est faux quand la série suit
// l'ordre de diffusion ou que le groupe ne liste pas la saison. La saison 2
// de Blue Box n'existe pas chez TMDB : ce sont les épisodes 26 à 37 de sa
// saison 1, renumérotés 1 à 12.
func requestEpisodesInGroup(tmdbID, seasonNumber int, lang mediaLanguage, watched map[int]bool) (episodes []requestEpisodeInfo, ok bool) {
	inGroup, ok := groupSeasonEpisodes(tmdbID, seasonNumber, lang)
	if !ok {
		return nil, false
	}
	episodes = make([]requestEpisodeInfo, 0, len(inGroup))
	for _, ep := range inGroup {
		episodes = append(episodes, requestEpisodeInfo{
			ID:          ep.ID,
			Number:      ep.Number,
			Name:        ep.Name,
			Overview:    ep.Overview,
			StillPath:   ep.StillPath,
			AirDate:     ep.AirDate,
			Runtime:     ep.Runtime,
			VoteAverage: ep.Rating,
			Watched:     watched[ep.Number],
		})
	}
	return episodes, true
}
