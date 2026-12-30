package handlers

import (
	"cmp"
	"fmt"
	"log"
	"slices"
	"strings"
	"sync"
	"time"

	"project-player/server/database"
	"project-player/server/indexer"
	"project-player/server/models"
	"project-player/server/safego"
	"project-player/server/titleindex"
	"project-player/server/ttlcache"
)

// Les sagas d'une recherche dont le serveur n'a aucun film (ADR
// 2026-12-30-fytroz-la-saga-dans-la-recherche).

// knownFilms : combien de films, parmi les plus connus, disent leur saga.
const knownFilms = 5

var collectionKnown = ttlcache.New[[]models.CollectionInfo](6*time.Hour, 512)

// knownCollections rend les sagas des films les plus connus qui répondent à
// query (déjà pliée), la plus connue d'abord.
//
// TMDB cherche aussi des sagas par leur nom, mais ne dit pas lesquelles sont
// connues : « harry » y donnait Harry Palmer avant Harry Potter.
func knownCollections(query, language string) []models.CollectionInfo {
	key := language + "|" + query
	if found, ok := collectionKnown.Get(key); ok {
		return found
	}
	films, err := indexer.SearchFilms(collectionTMDBClient, query, language)
	if err != nil {
		log.Printf("SearchCollections: %v", err)
		return nil
	}
	films = slices.DeleteFunc(films, func(f indexer.FilmMatch) bool {
		return !namesQuery(f.Title, query) && !namesQuery(f.OriginalTitle, query)
	})
	slices.SortStableFunc(films, func(a, b indexer.FilmMatch) int { return cmp.Compare(b.Votes, a.Votes) })
	films = films[:min(len(films), knownFilms)]

	sagas := make([]models.CollectionInfo, len(films))
	failed := make([]bool, len(films))
	var wg sync.WaitGroup
	for i, film := range films {
		wg.Add(1)
		go func() {
			defer safego.Recover("handlers/collections_away.go:knownCollections")
			defer wg.Done()
			saga, err := indexer.FetchFilmCollection(collectionTMDBClient, film.ID, language)
			if err != nil {
				log.Printf("SearchCollections: %v", err)
				failed[i] = true
				return
			}
			sagas[i] = saga
		}()
	}
	wg.Wait()
	sagas = slices.DeleteFunc(sagas, func(s models.CollectionInfo) bool { return s.ID <= 0 || s.Name == "" })
	// Une réponse incomplète ne se garde pas : la frappe suivante réessaie.
	if !slices.Contains(failed, true) {
		collectionKnown.Put(key, sagas)
	}
	return sagas
}

// namesQuery dit si un titre répond à query autrement qu'au milieu d'un mot.
func namesQuery(title, query string) bool {
	rank, ok := titleindex.MatchRank(titleindex.Fold(title), query)
	return ok && rank < looseTitleRank
}

// awayCollections choisit au plus limit sagas que le serveur n'a pas : les plus
// connues, puis celles que leur nom seul désigne. Sans affiche, une saga ne se
// montre pas.
func awayCollections(query string, held map[int]heldCollection, known, named []models.CollectionInfo, limit int) []models.CollectionInfo {
	var away []models.CollectionInfo
	add := func(info models.CollectionInfo) {
		_, isHeld := held[info.ID]
		seen := slices.ContainsFunc(away, func(other models.CollectionInfo) bool { return other.ID == info.ID })
		if len(away) < limit && !isHeld && !seen && info.PosterURL != "" {
			away = append(away, info)
		}
	}
	for _, info := range known {
		add(info)
	}
	for _, info := range named {
		if namesQuery(info.Name, query) {
			add(info)
		}
	}
	return away
}

// markRelated signale les sagas dont un titre du serveur porte le nom : avoir la
// série Harry Potter suffit pour que la saga reste en tête. Réservé aux comptes
// sans limite d'âge, puisqu'il lit toute la bibliothèque.
func markRelated(sagas []models.CollectionInfo) ([]models.CollectionMatch, error) {
	if len(sagas) == 0 {
		return nil, nil
	}
	rows, err := database.DB.Query(`SELECT title FROM medias WHERE type IN ('movie', 'show')`)
	if err != nil {
		return nil, fmt.Errorf("list titles near a collection: %w", err)
	}
	defer rows.Close()
	matches := make([]models.CollectionMatch, len(sagas))
	names := make([]string, len(sagas))
	for i, info := range sagas {
		matches[i].CollectionInfo = info
		names[i] = sagaUniverse(info.Name)
	}
	for rows.Next() {
		var title string
		if err := rows.Scan(&title); err != nil {
			return nil, fmt.Errorf("scan title near a collection: %w", err)
		}
		title = titleindex.Fold(title)
		for i, name := range names {
			matches[i].Related = matches[i].Related || inUniverse(title, name)
		}
	}
	return matches, rows.Err()
}

// sagaWords finissent le nom d'une saga dans les langues de TMDB, une fois pliés :
// « Harry Potter - Saga », « Harry Potter Collection », « Harry Potter Filmreihe ».
var sagaWords = []string{"saga", "collection", "filmreihe", "coleccion", "collezione", "colecao"}

// sagaUniverse rend le nom plié d'une saga, sans le mot qui la dit saga.
func sagaUniverse(name string) string {
	words := strings.Fields(titleindex.Fold(name))
	for len(words) > 1 && slices.Contains(sagaWords, words[len(words)-1]) {
		words = words[:len(words)-1]
	}
	return strings.Join(words, " ")
}

// inUniverse dit si title, plié, porte le nom de la saga. Un nom d'un seul mot
// doit être le titre entier : « Ted Lasso » n'est pas de la saga « Ted ».
func inUniverse(title, universe string) bool {
	return title == universe ||
		(strings.Contains(universe, " ") && strings.HasPrefix(title, universe+" "))
}
