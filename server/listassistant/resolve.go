package listassistant

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"sync"

	"project-player/server/safego"
)

// Title est un titre que TMDB reconnaît : ce qu'il faut pour le ranger dans
// une liste.
type Title struct {
	TMDBID int
	// MediaType : « movie » ou « show », comme dans une liste.
	MediaType   string
	Title       string
	ReleaseDate string
	PosterPath  string
	// Season : une seule saison de la série ; 0, le titre entier.
	Season int
}

// Section est une catégorie de la proposition, une fois ses titres vérifiés.
type Section struct {
	Name   string
	Titles []Title
}

// Resolver retrouve dans TMDB les titres d'une proposition. Get lit TMDB : en
// service, tmdb.GetContext sur un client de httpx.
type Resolver struct {
	Get func(ctx context.Context, pathAndQuery string) (*http.Response, error)
	// Locale : la langue des titres rendus (« fr-FR »).
	Locale string
	// HasSeason dit si TMDB connaît cette saison de la série. Une saison
	// inventée disparaît comme un titre inconnu. nil : aucune vérification.
	HasSeason func(tmdbID, season int) bool
}

// resolveWorkers borne les recherches menées de front : assez pour qu'une
// saga de vingt films se vérifie en une seconde, sans approcher la limite de
// TMDB (une cinquantaine de requêtes par seconde).
const resolveWorkers = 6

// Resolve vérifie chaque titre de la proposition, dans son ordre. Un titre que
// TMDB ne connaît pas disparaît (unresolved les compte), comme un doublon : le
// même film proposé sous deux titres ne revient qu'une fois. Une catégorie
// vidée disparaît avec ses titres.
func (r Resolver) Resolve(ctx context.Context, draft Draft) (sections []Section, unresolved int) {
	type job struct{ section, index int }
	var jobs []job
	found := make([][]*Title, len(draft.Sections))
	for i, sec := range draft.Sections {
		found[i] = make([]*Title, len(sec.Titles))
		for j := range sec.Titles {
			jobs = append(jobs, job{i, j})
		}
	}

	queue := make(chan job)
	var wg sync.WaitGroup
	for w := 0; w < resolveWorkers; w++ {
		wg.Add(1)
		go safego.Run("listassistant resolve", func() {
			defer wg.Done()
			for j := range queue {
				// Chaque travailleur écrit sa propre case : pas de verrou.
				found[j.section][j.index] = r.find(ctx, draft.Sections[j.section].Titles[j.index])
			}
		})
	}
	for _, j := range jobs {
		queue <- j
	}
	close(queue)
	wg.Wait()

	seen := map[string]bool{}
	for i, sec := range draft.Sections {
		out := Section{Name: sec.Name, Titles: []Title{}}
		for _, t := range found[i] {
			if t == nil {
				unresolved++
				continue
			}
			key := fmt.Sprintf("%s:%d:%d", t.MediaType, t.TMDBID, t.Season)
			if seen[key] {
				continue
			}
			seen[key] = true
			out.Titles = append(out.Titles, *t)
		}
		if len(out.Titles) > 0 {
			sections = append(sections, out)
		}
	}
	return sections, unresolved
}

type tmdbHit struct {
	ID            int     `json:"id"`
	Title         string  `json:"title"`
	Name          string  `json:"name"`
	OriginalTitle string  `json:"original_title"`
	OriginalName  string  `json:"original_name"`
	ReleaseDate   string  `json:"release_date"`
	FirstAirDate  string  `json:"first_air_date"`
	PosterPath    *string `json:"poster_path"`
}

// find cherche un titre : d'abord dans son année, puis sans elle (le modèle se
// trompe volontiers d'un an, et TMDB date une série de sa première diffusion).
// Une erreur de réseau vaut un titre introuvable : la proposition arrive sans
// lui plutôt que pas du tout.
func (r Resolver) find(ctx context.Context, t DraftTitle) *Title {
	var hit *Title
	if t.Year > 0 {
		hit = r.search(ctx, t, true)
	}
	if hit == nil {
		hit = r.search(ctx, t, false)
	}
	if hit == nil || t.Season == 0 || hit.MediaType != "show" {
		return hit
	}
	if r.HasSeason != nil && !r.HasSeason(hit.TMDBID, int(t.Season)) {
		return nil
	}
	hit.Season = int(t.Season)
	return hit
}

func (r Resolver) search(ctx context.Context, t DraftTitle, withYear bool) *Title {
	path, yearParam, mediaType := "/search/movie", "year", "movie"
	if t.Kind == "tv" {
		path, yearParam, mediaType = "/search/tv", "first_air_date_year", "show"
	}
	query := url.Values{}
	query.Set("language", r.Locale)
	query.Set("include_adult", "false")
	query.Set("query", t.Title)
	if withYear {
		query.Set(yearParam, fmt.Sprint(int(t.Year)))
	}
	resp, err := r.Get(ctx, path+"?"+query.Encode())
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var page struct {
		Results []tmdbHit `json:"results"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&page); err != nil || len(page.Results) == 0 {
		return nil
	}

	// TMDB classe par pertinence, mais « Thor » y précède parfois une suite ou
	// un homonyme : parmi les premiers, celui qui porte exactement le titre,
	// et la bonne année, passe devant.
	best, bestScore := 0, -1
	for i, hit := range page.Results {
		if i == 5 {
			break
		}
		score := 0
		for _, name := range []string{hit.Title, hit.Name, hit.OriginalTitle, hit.OriginalName} {
			if name != "" && strings.EqualFold(name, t.Title) {
				score += 2
				break
			}
		}
		if t.Year > 0 && strings.HasPrefix(hit.date(), fmt.Sprint(int(t.Year))) {
			score++
		}
		if score > bestScore {
			best, bestScore = i, score
		}
	}
	hit := page.Results[best]
	title := hit.Title
	if title == "" {
		title = hit.Name
	}
	if hit.ID <= 0 || title == "" {
		return nil
	}
	poster := ""
	if hit.PosterPath != nil {
		poster = *hit.PosterPath
	}
	return &Title{TMDBID: hit.ID, MediaType: mediaType, Title: title, ReleaseDate: hit.date(), PosterPath: poster}
}

func (h tmdbHit) date() string {
	if h.ReleaseDate != "" {
		return h.ReleaseDate
	}
	return h.FirstAirDate
}
