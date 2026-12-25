package indexer

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/tmdb"
	"project-player/server/tonight"
)

// Qui a fait un titre, qui y joue, de quoi il parle et ce que le public en
// pense : ce qui permet de proposer un titre proche de ceux qu'un compte aime
// (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir). Lu chez TMDB après le scan,
// comme les genres et par la même boucle : TMDB n'apprend que le numéro du titre.

const (
	// traitRecheck : la note d'une sortie récente bouge encore. Un titre qui a
	// déjà beaucoup de votes n'est plus relu.
	traitRecheck  = 30 * 24 * time.Hour
	settledVotes  = 500
	leadingRoles  = 8
	knownKeywords = 25
)

// titleTraits est une fiche telle qu'elle se range.
type titleTraits struct {
	tonight.Traits
	Rating float64
	Votes  int
}

// fetchTraits lit une fiche TMDB. Variable pour les tests.
var fetchTraits = func(ctx context.Context, mediaType string, tmdbID int) (titleTraits, error) {
	path := fmt.Sprintf("/movie/%d?append_to_response=credits,keywords", tmdbID)
	if mediaType == "show" {
		path = fmt.Sprintf("/tv/%d?append_to_response=credits,keywords", tmdbID)
	}
	resp, err := tmdb.GetContext(ctx, httpx.Standard, path)
	if err != nil {
		return titleTraits{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return titleTraits{}, errTitleNotFound
	}
	if resp.StatusCode != http.StatusOK {
		return titleTraits{}, fmt.Errorf("tmdb: status %d", resp.StatusCode)
	}
	return decodeTraits(json.NewDecoder(resp.Body))
}

// decodeTraits lit les deux formes de TMDB : un film range ses mots-clés sous
// « keywords » et son réalisateur dans l'équipe, une série les siens sous
// « results » et ses créateurs à part.
func decodeTraits(body *json.Decoder) (titleTraits, error) {
	type numbered struct {
		ID int `json:"id"`
	}
	var page struct {
		VoteAverage float64    `json:"vote_average"`
		VoteCount   int        `json:"vote_count"`
		Language    string     `json:"original_language"`
		Collection  *numbered  `json:"belongs_to_collection"`
		CreatedBy   []numbered `json:"created_by"`
		Credits     struct {
			Cast []numbered `json:"cast"`
			Crew []struct {
				ID  int    `json:"id"`
				Job string `json:"job"`
			} `json:"crew"`
		} `json:"credits"`
		Keywords struct {
			Movie []numbered `json:"keywords"`
			Show  []numbered `json:"results"`
		} `json:"keywords"`
	}
	if err := body.Decode(&page); err != nil {
		return titleTraits{}, fmt.Errorf("tmdb: decode traits: %w", err)
	}
	ids := func(from []numbered, most int) []int {
		var out []int
		for _, one := range from[:min(most, len(from))] {
			out = append(out, one.ID)
		}
		return out
	}
	out := titleTraits{Rating: page.VoteAverage, Votes: page.VoteCount}
	out.Language = page.Language
	if page.Collection != nil {
		out.Collection = page.Collection.ID
	}
	out.Makers = ids(page.CreatedBy, len(page.CreatedBy))
	for _, member := range page.Credits.Crew {
		if member.Job == "Director" {
			out.Makers = append(out.Makers, member.ID)
		}
	}
	// TMDB donne les rôles dans l'ordre du générique.
	out.Cast = ids(page.Credits.Cast, leadingRoles)
	out.Keywords = ids(append(page.Keywords.Movie, page.Keywords.Show...), knownKeywords)
	return out, nil
}

// RunTraitFiller lit les fiches manquantes tant qu'il en reste, puis attend la
// passe suivante ou un titre nouveau (wakeTitleFillers).
func RunTraitFiller(ctx context.Context) {
	runTitleFiller(ctx, "Title traits", traitWake, FillMissingTraits)
}

// FillMissingTraits lit au plus limit fiches, et renvoie combien ont été
// traitées. Une fiche qu'on n'a pas pu lire (réseau, TMDB indisponible) reste à
// lire.
func FillMissingTraits(ctx context.Context, limit int) (int, error) {
	stale := time.Now().UTC().Add(-traitRecheck).Format(time.DateTime)
	todo, err := listTitles(ctx, `
		SELECT DISTINCT m.type, m.tmdb_id
		FROM medias m
		LEFT JOIN title_traits t ON t.media_type = m.type AND t.tmdb_id = m.tmdb_id
		WHERE m.type IN ('movie', 'show') AND COALESCE(m.tmdb_id, 0) > 0
		  AND (t.tmdb_id IS NULL OR (t.votes < ? AND t.checked_at < ?))
		ORDER BY m.type, m.tmdb_id LIMIT ?`, settledVotes, stale, limit)
	if err != nil {
		return 0, fmt.Errorf("list titles without traits: %w", err)
	}
	done := 0
	for i, title := range todo {
		if i > 0 {
			select {
			case <-ctx.Done():
				return done, nil
			case <-time.After(genrePause):
			}
		}
		found, err := fetchTraits(ctx, title.mediaType, title.tmdbID)
		if errors.Is(err, tmdb.ErrNoKey) {
			return done, err
		}
		if err != nil && !errors.Is(err, errTitleNotFound) {
			continue
		}
		traits, err := json.Marshal(found.Traits)
		if err != nil {
			return done, fmt.Errorf("encode traits of %s %d: %w", title.mediaType, title.tmdbID, err)
		}
		if _, err := database.DB.ExecContext(ctx, `
			INSERT INTO title_traits (media_type, tmdb_id, traits, rating, votes) VALUES (?, ?, ?, ?, ?)
			ON CONFLICT (media_type, tmdb_id) DO UPDATE SET traits = excluded.traits,
				rating = excluded.rating, votes = excluded.votes, checked_at = CURRENT_TIMESTAMP`,
			title.mediaType, title.tmdbID, string(traits), found.Rating, found.Votes); err != nil {
			return done, fmt.Errorf("store traits of %s %d: %w", title.mediaType, title.tmdbID, err)
		}
		done++
	}
	return done, nil
}
