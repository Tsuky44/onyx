package handlers

import (
	"cmp"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/indexer"
	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/safego"
	"project-player/server/titleindex"
	"project-player/server/ttlcache"

	"github.com/julienschmidt/httprouter"
)

// Les sagas : leur page, et leur place en tête d'une recherche (ADR
// 2026-12-30-fytroz-la-saga-dans-la-recherche).

// collectionTMDBClient joint TMDB ; un test le remplace.
var collectionTMDBClient = httpx.Standard

const (
	// maxCollectionMatches : au-delà, les sagas repousseraient les films.
	maxCollectionMatches = 3
	// Une lettre seule trouverait toutes les sagas.
	minCollectionQuery = 2
	maxCollectionQuery = 100
	// looseTitleRank : à partir de ce rang de titleindex.MatchRank, la requête
	// est au milieu d'un mot. Bon pour un film, trop vague pour une saga.
	looseTitleRank = 4
)

// Un nom et une image de saga ne bougent guère, et les mêmes reviennent à
// chaque lettre tapée.
var (
	collectionInfos    = ttlcache.New[models.CollectionInfo](24*time.Hour, 512)
	collectionSearches = ttlcache.New[[]models.CollectionInfo](6*time.Hour, 512)
)

// GetCollectionDetails rend une saga : ses films dans leur ordre de sortie, et
// ce que l'assistant a ajouté autour (GET /api/collection/:id). :id est celui
// de TMDB.
func GetCollectionDetails(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	collection, ok := visibleCollection(w, r, ps, userID)
	if !ok {
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(collection)
}

// visibleCollection lit la saga :id telle que le compte la voit, rattachée à la
// bibliothèque. Faux : l'échec est déjà écrit.
func visibleCollection(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) (*models.CollectionDetails, bool) {
	collectionID, ok := collectionIDParam(w, ps)
	if !ok {
		return nil, false
	}
	collection := indexer.FetchCollectionDetails(collectionTMDBClient, collectionID, languageOf(r).code)
	if collection == nil {
		writeJSONError(w, http.StatusNotFound, "Collection introuvable")
		return nil, false
	}
	child, ok := childLimit(w, userID)
	if !ok {
		return nil, false
	}
	extras, err := loadCollectionExtras(collectionID, collectionLanguage(r))
	if err == nil {
		collection.Extras, err = visibleGroups(child, extras)
	}
	if err == nil {
		attachLocalIDs(collection.Parts)
		collection.Parts, err = onlyVisibleCatalogItems(child, collection.Parts)
	}
	if err != nil {
		log.Printf("visibleCollection: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return nil, false
	}
	return collection, true
}

func collectionIDParam(w http.ResponseWriter, ps httprouter.Params) (int, bool) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || id <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de collection invalide")
		return 0, false
	}
	return id, true
}

// SearchCollections trouve les sagas d'une recherche
// (GET /api/collections?query=harry) : celles dont un film du serveur répond à
// la recherche, puis celles que leur nom désigne et dont le serveur a un film.
// Un compte qui peut demander un titre reçoit ensuite celles que le serveur n'a
// pas (awayCollections).
func SearchCollections(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	answer := models.CollectionSearch{Collections: []models.CollectionMatch{}}
	query := titleindex.Fold(r.URL.Query().Get("query"))
	if n := utf8.RuneCountInString(query); n < minCollectionQuery || n > maxCollectionQuery {
		writeWatchListJSON(w, http.StatusOK, answer)
		return
	}
	child, ok := childLimit(w, userID)
	if !ok {
		return
	}
	held, err := heldCollections(child)
	if err != nil {
		log.Printf("SearchCollections: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	user, err := LoadUser(userID)
	if err != nil {
		log.Printf("SearchCollections: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	language := languageOf(r).code
	// Les deux recherches partent ensemble : l'écran attend la plus longue, pas
	// leur somme.
	var known []models.CollectionInfo
	var wg sync.WaitGroup
	canRequest := !child.Restricted() && user.Permissions.Has(models.PermRequestMedia)
	if canRequest {
		wg.Add(1)
		go func() {
			defer safego.Recover("handlers/collections.go:knownCollections")
			defer wg.Done()
			known = knownCollections(query, language)
		}()
	}
	named := namedCollections(query, language)
	wg.Wait()

	candidates := matchCollections(query, held, named)
	answer.Collections = append(answer.Collections, withCollectionInfo(candidates, language)...)
	if room := maxCollectionMatches - len(answer.Collections); canRequest && room > 0 {
		away, err := markRelated(awayCollections(query, held, known, named, room))
		if err != nil {
			log.Printf("SearchCollections: %v", err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
			return
		}
		answer.Collections = append(answer.Collections, away...)
	}
	writeWatchListJSON(w, http.StatusOK, answer)
}

// heldCollection est une saga dont le serveur a au moins un film visible.
type heldCollection struct {
	// titles : les titres pliés (titleindex.Fold) de ses films, par numéro TMDB.
	titles map[int]string
}

// heldCollections lit les sagas du serveur, par numéro. Le numéro de la saga
// d'un film vient de title_traits, que l'indexeur remplit en tâche de fond.
func heldCollections(limit parental.Limit) (map[int]heldCollection, error) {
	rows, err := database.DB.Query(`
		SELECT m.tmdb_id, m.title, CAST(json_extract(t.traits, '$.collection') AS INTEGER) AS saga
		FROM medias m
		JOIN title_traits t ON t.media_type = 'movie' AND t.tmdb_id = m.tmdb_id
		WHERE m.type = 'movie' AND saga > 0` + limit.And("m"))
	if err != nil {
		return nil, fmt.Errorf("list held collections: %w", err)
	}
	defer rows.Close()
	held := map[int]heldCollection{}
	for rows.Next() {
		var tmdbID, saga int
		var title string
		if err := rows.Scan(&tmdbID, &title, &saga); err != nil {
			return nil, fmt.Errorf("scan held collection: %w", err)
		}
		if _, known := held[saga]; !known {
			held[saga] = heldCollection{titles: map[int]string{}}
		}
		held[saga].titles[tmdbID] = titleindex.Fold(title)
	}
	return held, rows.Err()
}

// namedCollections cherche des sagas par leur nom dans TMDB. Sans TMDB, la
// recherche s'en passe : les films du serveur suffisent souvent.
func namedCollections(query, language string) []models.CollectionInfo {
	key := language + "|" + query
	if found, ok := collectionSearches.Get(key); ok {
		return found
	}
	found, err := indexer.SearchCollections(collectionTMDBClient, query, language)
	if err != nil {
		log.Printf("SearchCollections: %v", err)
		return nil
	}
	collectionSearches.Put(key, found)
	for _, info := range found {
		collectionInfos.Put(collectionInfoKey(info.ID, language), info)
	}
	return found
}

type collectionCandidate struct {
	id, rank, matched, owned int
}

// matchCollections range les sagas du serveur qui répondent à query (déjà
// pliée) : la meilleure correspondance d'abord, puis celle dont le plus de
// films répondent.
func matchCollections(query string, held map[int]heldCollection, named []models.CollectionInfo) []collectionCandidate {
	names := make(map[int]string, len(named))
	for _, info := range named {
		names[info.ID] = titleindex.Fold(info.Name)
	}
	var found []collectionCandidate
	for id, collection := range held {
		c := collectionCandidate{id: id, rank: looseTitleRank, owned: len(collection.titles)}
		for _, title := range collection.titles {
			if rank, ok := titleindex.MatchRank(title, query); ok && rank < looseTitleRank {
				c.rank = min(c.rank, rank)
				c.matched++
			}
		}
		if rank, ok := titleindex.MatchRank(names[id], query); ok {
			c.rank = min(c.rank, rank)
		}
		// names[id] : TMDB a trouvé la saga, peut-être sous un autre nom.
		if _, isNamed := names[id]; isNamed || c.matched > 0 {
			found = append(found, c)
		}
	}
	slices.SortFunc(found, func(a, b collectionCandidate) int {
		return cmp.Or(cmp.Compare(a.rank, b.rank), cmp.Compare(b.matched, a.matched),
			cmp.Compare(b.owned, a.owned), cmp.Compare(a.id, b.id))
	})
	return found[:min(len(found), maxCollectionMatches)]
}

func collectionInfoKey(id int, language string) string {
	return language + "|" + strconv.Itoa(id)
}

// withCollectionInfo donne à chaque saga son nom et ses images. Une saga que
// TMDB ne rend pas est passée : sans nom, elle ne se montre pas.
func withCollectionInfo(candidates []collectionCandidate, language string) []models.CollectionMatch {
	infos := make([]models.CollectionInfo, len(candidates))
	var wg sync.WaitGroup
	for i, c := range candidates {
		key := collectionInfoKey(c.id, language)
		if info, ok := collectionInfos.Get(key); ok {
			infos[i] = info
			continue
		}
		wg.Add(1)
		go func() {
			defer safego.Recover("handlers/collections.go:withCollectionInfo")
			defer wg.Done()
			info, err := indexer.FetchCollectionInfo(collectionTMDBClient, c.id, language)
			if err != nil {
				log.Printf("SearchCollections: %v", err)
				return
			}
			collectionInfos.Put(key, info)
			infos[i] = info
		}()
	}
	wg.Wait()
	matches := make([]models.CollectionMatch, 0, len(candidates))
	for i, info := range infos {
		if strings.TrimSpace(info.Name) != "" {
			matches = append(matches, models.CollectionMatch{CollectionInfo: info, Owned: candidates[i].owned})
		}
	}
	return matches
}
