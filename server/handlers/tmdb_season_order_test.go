package handlers

import (
	"testing"

	"project-player/server/episodeorder"
)

// La saison 2 de Blue Box n'existe pas chez TMDB : elle se compose des
// épisodes 26 à 37 de la saison 1 de diffusion, renumérotés à partir de 1.
func TestAGroupSeasonIsBuiltFromItsAiredEpisodes(t *testing.T) {
	pairs := [][2]int{{1, 26}, {1, 27}, {1, 28}}
	calls := 0
	got := episodesInGroupSeason(pairs, func(season int) []TMDBEpisodeSummary {
		calls++
		return []TMDBEpisodeSummary{{Number: 26, Name: "Le 26 août"}, {Number: 28, Name: "Je sais"}}
	})
	if calls != 1 {
		t.Errorf("une saison de diffusion se lit une fois, %d lectures", calls)
	}
	if len(got) != 2 || got[0].Number != 1 || got[0].Name != "Le 26 août" || got[1].Number != 3 {
		t.Errorf("got %+v", got)
	}
}

func TestGroupSeasonsTakeTheirCountAndOnlyTheirOwnArtwork(t *testing.T) {
	var entries []episodeorder.Entry
	for e := 1; e <= 37; e++ {
		s, n := 1, e
		if e > 25 {
			s, n = 2, e-25
		}
		entries = append(entries, episodeorder.Entry{GroupSeason: s, GroupEpisode: n, Season: 1, Episode: e})
	}
	aired := []TMDBSeasonSummary{{Number: 1, EpisodeCount: 37, PosterPath: "/s1.jpg", AirDate: "2024-10-03"}}
	got := seasonsInGroup(episodeorder.NewMapping("seasons", entries), aired, mediaLanguage{code: "fr"})
	if len(got) != 2 {
		t.Fatalf("got %+v", got)
	}
	if got[0].EpisodeCount != 25 || got[0].PosterPath != "/s1.jpg" {
		t.Errorf("saison 1 = %+v", got[0])
	}
	if got[1].EpisodeCount != 12 || got[1].PosterPath != "" || got[1].AirDate != "" {
		t.Errorf("la saison 2 ne prend pas l'affiche de la saison 1 de diffusion, got %+v", got[1])
	}
}
