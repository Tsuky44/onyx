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
	"project-player/server/parental"
	"project-player/server/tmdb"
)

// L'âge conseillé d'un titre, lu chez TMDB après le scan comme ses genres, et
// par la même boucle. Voir le package parental et l'ADR
// 2026-12-18-fytroz-profil-enfant.

// ageRecheck : un titre sans classification est souvent trop récent pour en
// avoir une. Il est relu après ce délai ; un âge connu ne l'est plus.
const ageRecheck = 30 * 24 * time.Hour

// errTitleNotFound : la fiche n'existe plus chez TMDB, son âge reste inconnu.
var errTitleNotFound = errors.New("tmdb: title not found")

// fetchCertifications lit les classifications d'une fiche TMDB, et si TMDB la
// range parmi les titres pour adultes. Variable pour les tests.
var fetchCertifications = func(ctx context.Context, mediaType string, tmdbID int) (certifications []parental.Certification, adult bool, err error) {
	path := fmt.Sprintf("/movie/%d?append_to_response=release_dates", tmdbID)
	if mediaType == "show" {
		path = fmt.Sprintf("/tv/%d?append_to_response=content_ratings", tmdbID)
	}
	resp, err := tmdb.GetContext(ctx, httpx.Standard, path)
	if err != nil {
		return nil, false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return nil, false, errTitleNotFound
	}
	if resp.StatusCode != http.StatusOK {
		return nil, false, fmt.Errorf("tmdb: status %d", resp.StatusCode)
	}
	return decodeCertifications(json.NewDecoder(resp.Body))
}

// decodeCertifications lit les deux formes de TMDB : un film a plusieurs
// sorties par pays, chacune avec sa classification ; une série en a une seule.
func decodeCertifications(body *json.Decoder) ([]parental.Certification, bool, error) {
	var title struct {
		Adult        bool `json:"adult"`
		ReleaseDates struct {
			Results []struct {
				Country  string `json:"iso_3166_1"`
				Releases []struct {
					Certification string `json:"certification"`
				} `json:"release_dates"`
			} `json:"results"`
		} `json:"release_dates"`
		ContentRatings struct {
			Results []struct {
				Country string `json:"iso_3166_1"`
				Rating  string `json:"rating"`
			} `json:"results"`
		} `json:"content_ratings"`
	}
	if err := body.Decode(&title); err != nil {
		return nil, false, fmt.Errorf("tmdb: decode certifications: %w", err)
	}
	var out []parental.Certification
	for _, country := range title.ReleaseDates.Results {
		for _, release := range country.Releases {
			out = append(out, parental.Certification{Country: country.Country, Rating: release.Certification})
		}
	}
	for _, country := range title.ContentRatings.Results {
		out = append(out, parental.Certification{Country: country.Country, Rating: country.Rating})
	}
	return out, title.Adult, nil
}

// RunAgeFiller lit les âges manquants tant qu'il en reste, puis attend la passe
// suivante ou un titre nouveau (wakeTitleFillers).
func RunAgeFiller(ctx context.Context) {
	runTitleFiller(ctx, "Title ages", ageWake, FillMissingAges)
}

// FillMissingAges lit l'âge d'au plus limit titres de la bibliothèque qui n'en
// ont pas, et renvoie combien ont été traités. Un titre qu'on n'a pas pu lire
// (réseau, TMDB indisponible) reste à lire.
func FillMissingAges(ctx context.Context, limit int) (int, error) {
	todo, err := titlesWithoutAge(ctx, limit)
	if err != nil {
		return 0, err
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
		certifications, adult, err := fetchCertifications(ctx, title.mediaType, title.tmdbID)
		if errors.Is(err, tmdb.ErrNoKey) {
			return done, err
		}
		if err != nil && !errors.Is(err, errTitleNotFound) {
			continue
		}
		var minAge any
		if age, known := parental.MinAge(certifications, adult); known {
			minAge = age
		}
		if _, err := database.DB.ExecContext(ctx, `
			INSERT INTO title_ages (media_type, tmdb_id, min_age) VALUES (?, ?, ?)
			ON CONFLICT (media_type, tmdb_id) DO UPDATE SET
				min_age = excluded.min_age, checked_at = CURRENT_TIMESTAMP`,
			title.mediaType, title.tmdbID, minAge); err != nil {
			return done, fmt.Errorf("store age of %s %d: %w", title.mediaType, title.tmdbID, err)
		}
		done++
	}
	return done, nil
}

type titleIdentity struct {
	mediaType string
	tmdbID    int
}

func titlesWithoutAge(ctx context.Context, limit int) ([]titleIdentity, error) {
	stale := time.Now().UTC().Add(-ageRecheck).Format(time.DateTime)
	todo, err := listTitles(ctx, `
		SELECT DISTINCT m.type, m.tmdb_id
		FROM medias m
		LEFT JOIN title_ages a ON a.media_type = m.type AND a.tmdb_id = m.tmdb_id
		WHERE m.type IN ('movie', 'show') AND COALESCE(m.tmdb_id, 0) > 0
		  AND (a.tmdb_id IS NULL OR (a.min_age IS NULL AND a.checked_at < ?))
		ORDER BY m.type, m.tmdb_id LIMIT ?`, stale, limit)
	if err != nil {
		return nil, fmt.Errorf("list titles without age: %w", err)
	}
	return todo, nil
}

// listTitles lit des couples (type, numéro TMDB).
func listTitles(ctx context.Context, query string, args ...any) ([]titleIdentity, error) {
	rows, err := database.DB.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var todo []titleIdentity
	for rows.Next() {
		var title titleIdentity
		if err := rows.Scan(&title.mediaType, &title.tmdbID); err != nil {
			return nil, fmt.Errorf("scan title: %w", err)
		}
		todo = append(todo, title)
	}
	return todo, rows.Err()
}
