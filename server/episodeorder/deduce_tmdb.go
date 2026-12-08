package episodeorder

import (
	"encoding/json"
	"fmt"
	"net/http"

	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/tmdb"
)

// FromFiles fait suivre à une série l'ordre que ses fichiers disent : celui,
// parmi l'ordre actuel, la diffusion TMDB et les groupes de la série, qui
// relie le plus de fichiers à un épisode de TMDB (BestOrder). files porte la
// saison et le numéro de chaque fichier, tels que la bibliothèque les a lus.
// changed dit si l'ordre a changé : l'appelant relit alors les épisodes chez
// TMDB. Sans réponse de TMDB rien n'est décidé, et l'erreur le dit.
func FromFiles(tmdbID int, files [][2]int) (changed bool, err error) {
	if tmdbID <= 0 || len(files) == 0 || database.DB == nil {
		return false, nil
	}
	aired, listed, err := fetchShow(tmdbID)
	if err != nil {
		return false, err
	}
	current := Mapping{}
	if groupID, err := groupIDOf(tmdbID); err != nil {
		return false, err
	} else if groupID != "" {
		if current, err = loadMapping(groupID); err != nil {
			// Sans le groupe actuel, on ne saurait pas ce qu'il relie : on
			// ne le remplace pas à l'aveugle.
			return false, fmt.Errorf("groupe actuel %s: %w", groupID, err)
		}
	}
	var groups []Mapping
	for _, g := range CandidateGroups(listed) {
		if m, err := loadMapping(g.ID); err == nil {
			groups = append(groups, m)
		}
		// Un groupe que TMDB ne rend pas maintenant n'est pas candidat cette
		// fois-ci : le prochain scan le reverra.
	}
	best, change := BestOrder(files, aired, current, groups)
	if !change {
		return false, nil
	}
	return Set(tmdbID, best.GroupID, SourceFiles)
}

// fetchShow lit chez TMDB la diffusion d'une série et la liste de ses groupes
// d'épisodes ; remplacé par les tests.
var fetchShow = func(tmdbID int) (Aired, []GroupSummary, error) {
	var show struct {
		Seasons []struct {
			SeasonNumber int `json:"season_number"`
			EpisodeCount int `json:"episode_count"`
		} `json:"seasons"`
	}
	if err := getJSON(fmt.Sprintf("/tv/%d", tmdbID), &show); err != nil {
		return nil, nil, err
	}
	aired := Aired{}
	for _, s := range show.Seasons {
		if s.SeasonNumber > 0 {
			aired[s.SeasonNumber] = s.EpisodeCount
		}
	}
	var groups struct {
		Results []struct {
			ID   string `json:"id"`
			Name string `json:"name"`
			Type int    `json:"type"`
		} `json:"results"`
	}
	if err := getJSON(fmt.Sprintf("/tv/%d/episode_groups", tmdbID), &groups); err != nil {
		return nil, nil, err
	}
	listed := make([]GroupSummary, 0, len(groups.Results))
	for _, g := range groups.Results {
		listed = append(listed, GroupSummary{ID: g.ID, Name: g.Name, Type: g.Type})
	}
	return aired, listed, nil
}

func getJSON(path string, out any) error {
	resp, err := tmdb.Get(httpx.Standard, path)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("tmdb %s: %s", path, resp.Status)
	}
	if err := json.NewDecoder(resp.Body).Decode(out); err != nil {
		return fmt.Errorf("tmdb %s: %w", path, err)
	}
	return nil
}
