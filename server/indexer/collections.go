package indexer

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"strings"

	"project-player/server/medialang"
	"project-player/server/models"
	"project-player/server/tmdb"
)

// Les sagas de TMDB (« collections ») : leur page, et leur recherche par nom
// (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche).

type tmdbCollectionResponse struct {
	ID           int    `json:"id"`
	Name         string `json:"name"`
	Overview     string `json:"overview"`
	BackdropPath string `json:"backdrop_path"`
	PosterPath   string `json:"poster_path"`
	Parts        []struct {
		ID          int     `json:"id"`
		Title       string  `json:"title"`
		Name        string  `json:"name"`
		PosterPath  string  `json:"poster_path"`
		ReleaseDate string  `json:"release_date"`
		VoteAverage float64 `json:"vote_average"`
	} `json:"parts"`
}

func (c tmdbCollectionResponse) info() models.CollectionInfo {
	return models.CollectionInfo{
		ID:          c.ID,
		Name:        strings.TrimSpace(c.Name),
		BackdropURL: backdropURLFromPath(c.BackdropPath),
		PosterURL:   posterURLFromPath(c.PosterPath),
	}
}

// getTMDBJSON lit une réponse de TMDB dans out.
func getTMDBJSON(client *http.Client, pathAndQuery string, out any) error {
	resp, err := tmdb.Get(client, pathAndQuery)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("tmdb: HTTP %d", resp.StatusCode)
	}
	if err := json.NewDecoder(resp.Body).Decode(out); err != nil {
		return fmt.Errorf("tmdb: decode: %w", err)
	}
	return nil
}

func fetchCollection(client *http.Client, collectionID int, locale string) (tmdbCollectionResponse, error) {
	path := fmt.Sprintf("/collection/%d", collectionID)
	if locale != "" {
		path += "?language=" + locale
	}
	var out tmdbCollectionResponse
	if err := getTMDBJSON(client, path, &out); err != nil {
		return out, fmt.Errorf("collection %d: %w", collectionID, err)
	}
	return out, nil
}

// FetchCollectionInfo rend le nom et les images d'une saga.
func FetchCollectionInfo(client *http.Client, collectionID int, language string) (models.CollectionInfo, error) {
	found, err := fetchCollection(client, collectionID, medialang.TMDBLocale(language))
	if err != nil {
		return models.CollectionInfo{}, err
	}
	return found.info(), nil
}

// SearchCollections cherche des sagas par leur nom, dans l'ordre de TMDB.
func SearchCollections(client *http.Client, query, language string) ([]models.CollectionInfo, error) {
	params := url.Values{}
	params.Set("language", medialang.TMDBLocale(language))
	params.Set("include_adult", "false")
	params.Set("query", query)
	var page struct {
		Results []tmdbCollectionResponse `json:"results"`
	}
	if err := getTMDBJSON(client, "/search/collection?"+params.Encode(), &page); err != nil {
		return nil, fmt.Errorf("search collections: %w", err)
	}
	found := make([]models.CollectionInfo, 0, len(page.Results))
	for _, result := range page.Results {
		if result.ID > 0 && strings.TrimSpace(result.Name) != "" {
			found = append(found, result.info())
		}
	}
	return found, nil
}

// FilmMatch est un film que TMDB trouve pour une recherche.
type FilmMatch struct {
	ID            int    `json:"id"`
	Title         string `json:"title"`
	OriginalTitle string `json:"original_title"`
	// Votes dit s'il est connu. La popularité de TMDB, elle, change chaque jour.
	Votes int `json:"vote_count"`
}

// SearchFilms cherche des films par leur titre, dans l'ordre de TMDB.
func SearchFilms(client *http.Client, query, language string) ([]FilmMatch, error) {
	params := url.Values{}
	params.Set("language", medialang.TMDBLocale(language))
	params.Set("include_adult", "false")
	params.Set("query", query)
	var page struct {
		Results []FilmMatch `json:"results"`
	}
	if err := getTMDBJSON(client, "/search/movie?"+params.Encode(), &page); err != nil {
		return nil, fmt.Errorf("search films: %w", err)
	}
	return page.Results, nil
}

// FetchFilmCollection rend la saga d'un film, de numéro 0 quand il n'en a pas.
func FetchFilmCollection(client *http.Client, filmID int, language string) (models.CollectionInfo, error) {
	path := fmt.Sprintf("/movie/%d", filmID)
	if locale := medialang.TMDBLocale(language); locale != "" {
		path += "?language=" + locale
	}
	var film struct {
		Collection *tmdbCollectionResponse `json:"belongs_to_collection"`
	}
	if err := getTMDBJSON(client, path, &film); err != nil {
		return models.CollectionInfo{}, fmt.Errorf("collection of film %d: %w", filmID, err)
	}
	if film.Collection == nil {
		return models.CollectionInfo{}, nil
	}
	return film.Collection.info(), nil
}

// FetchCollectionDetails rend une saga et ses films dans leur ordre de sortie,
// ou nil.
func FetchCollectionDetails(client *http.Client, collectionID int, language string) *models.CollectionDetails {
	if tmdbAPIKey() == "" || collectionID <= 0 {
		return nil
	}
	loc, err := fetchCollection(client, collectionID, medialang.TMDBLocale(language))
	if err != nil {
		return nil
	}
	if loc.Overview == "" {
		// Pas de résumé dans cette langue : celui d'origine vaut mieux que rien,
		// et son absence ne prive pas de la saga.
		if fallback, err := fetchCollection(client, collectionID, ""); err == nil {
			loc.Overview = fallback.Overview
		}
	}

	info := loc.info()
	d := &models.CollectionDetails{
		ID:          info.ID,
		Name:        info.Name,
		Overview:    strings.TrimSpace(loc.Overview),
		BackdropURL: info.BackdropURL,
		PosterURL:   info.PosterURL,
		Parts:       make([]models.CatalogItem, 0, len(loc.Parts)),
	}
	// TMDB rend les films dans l'ordre où on les lui a saisis.
	SortByRelease(loc.Parts, func(i int) string { return loc.Parts[i].ReleaseDate })
	for _, p := range loc.Parts {
		d.Parts = append(d.Parts, models.CatalogItem{
			TMDBID:    p.ID,
			Title:     firstNonEmpty(p.Title, p.Name),
			PosterURL: posterURLFromPath(p.PosterPath),
			Year:      yearFromDate(p.ReleaseDate),
			MediaType: string(models.TypeMovie),
			Rating:    p.VoteAverage,
		})
	}
	return d
}

// SortByRelease range items du plus ancien au plus récent ; date rend la date
// de sortie (AAAA-MM-JJ) du titre de rang i. Un titre sans date n'est pas
// encore sorti : il finit.
func SortByRelease[T any](items []T, date func(i int) string) {
	sort.SliceStable(items, func(i, j int) bool {
		a, b := date(i), date(j)
		if a == "" || b == "" {
			return a != "" && b == ""
		}
		return a < b
	})
}
