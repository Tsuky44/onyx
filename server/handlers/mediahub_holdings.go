package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"log"
	"net/http"

	"project-player/server/database"
	"project-player/server/indexer"
	"project-player/server/libraries"

	"github.com/julienschmidt/httprouter"
)

// Ce que la bibliothèque détient vraiment, pour les titres que MediaHub
// demande (ADR 2026-12-01-fytroz-ce-qu-onyx-detient-tout-ou-rien).
//
// MediaHub supprime une demande quand le titre n'est plus là : une réponse
// incomplète ferait disparaître des demandes vivantes. `/movies` et `/shows`
// sautent une ligne illisible et rendent le reste, ce qui convient à un écran
// et pas à ça. Ici c'est tout ou rien : au moindre doute, une erreur.

// mediaHubHoldingsMax borne les titres d'une question, films et séries
// confondus.
const mediaHubHoldingsMax = 500

type mediaHubHoldingsRequest struct {
	Movies []int `json:"movies"`
	Shows  []int `json:"shows"`
}

// mediaHubHeldMovie : Files vaut 0 quand aucun fichier ne porte cet
// identifiant.
type mediaHubHeldMovie struct {
	TMDBID int `json:"tmdb_id"`
	Files  int `json:"files"`
}

type mediaHubHeldSeason struct {
	SeasonNumber int `json:"season_number"`
	Episodes     int `json:"episodes"`
}

// mediaHubHeldShow ne liste que les saisons dont un épisode au moins a un
// fichier.
type mediaHubHeldShow struct {
	TMDBID  int                  `json:"tmdb_id"`
	Seasons []mediaHubHeldSeason `json:"seasons"`
}

// mediaHubUnidentified : les titres qui ont un fichier mais pas d'identifiant
// TMDB. « Closer », posé par Radarr et jamais reconnu, se lit dans Onyx sans
// qu'aucun identifiant ne le dise : MediaHub les compare par le nom avant de
// conclure à une absence.
type mediaHubUnidentified struct {
	Movies []string `json:"movies"`
	Shows  []string `json:"shows"`
}

// mediaHubHeldTotals : une bibliothèque vide se voit, au lieu de passer pour
// une bibliothèque où rien de ce qui est demandé ne se trouve.
type mediaHubHeldTotals struct {
	Movies   int `json:"movies"`
	Episodes int `json:"episodes"`
}

type mediaHubHoldings struct {
	Movies       []mediaHubHeldMovie  `json:"movies"`
	Shows        []mediaHubHeldShow   `json:"shows"`
	Unidentified mediaHubUnidentified `json:"unidentified"`
	Totals       mediaHubHeldTotals   `json:"totals"`
}

// MediaHubHoldings répond, pour chaque identifiant TMDB demandé, ce qui a un
// fichier (POST /api/integrations/mediahub/holdings). POST parce que la liste
// ne tient pas dans une adresse : rien n'est écrit.
//
// Le catalogue fait foi, pas le disque : un fichier effacé à la main reste
// « détenu » jusqu'au parcours qui le retire, avec les garde-fous de
// l'indexeur. Se tromper dans ce sens ne supprime rien chez MediaHub.
func MediaHubHoldings(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	var req mediaHubHoldingsRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	movies, moviesOK := distinctTMDBIDs(req.Movies)
	shows, showsOK := distinctTMDBIDs(req.Shows)
	if !moviesOK || !showsOK || len(movies)+len(shows) == 0 || len(movies)+len(shows) > mediaHubHoldingsMax {
		writeJSONError(w, http.StatusBadRequest, "Identifiant TMDB invalide")
		return
	}

	if !holdingsAreSettled() {
		writeJSONError(w, http.StatusServiceUnavailable, "La bibliothèque n'est pas en état de répondre")
		return
	}
	holdings, err := loadMediaHubHoldings(movies, shows)
	if err != nil {
		log.Printf("MediaHubHoldings: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	// Un parcours parti pendant la lecture a pu retirer des lignes sous elle.
	if indexer.IsScanning() {
		writeJSONError(w, http.StatusServiceUnavailable, "La bibliothèque n'est pas en état de répondre")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(holdings)
}

// holdingsAreSettled dit si le catalogue peut affirmer une absence : aucun
// parcours en cours, et chaque dossier de bibliothèque monté et non vide. Un
// disque démonté ressemble à un disque vidé.
func holdingsAreSettled() bool {
	if indexer.IsScanning() {
		return false
	}
	libs, err := libraries.List()
	if err != nil {
		log.Printf("MediaHubHoldings: %v", err)
		return false
	}
	for _, lib := range libs {
		if !indexer.LibraryRootMounted(lib.Path) {
			log.Printf("MediaHubHoldings: library root %s looks offline", lib.Path)
			return false
		}
	}
	return len(libs) > 0
}

// distinctTMDBIDs retire les doublons ; faux pour un identifiant impossible.
func distinctTMDBIDs(ids []int) ([]int, bool) {
	seen := make(map[int]bool, len(ids))
	distinct := make([]int, 0, len(ids))
	for _, id := range ids {
		if id <= 0 {
			return nil, false
		}
		if !seen[id] {
			seen[id] = true
			distinct = append(distinct, id)
		}
	}
	return distinct, true
}

// loadMediaHubHoldings lit tout dans une transaction : les films, les séries
// et les totaux disent le même instant du catalogue.
func loadMediaHubHoldings(movies, shows []int) (mediaHubHoldings, error) {
	var out mediaHubHoldings
	tx, err := database.DB.BeginTx(context.Background(), &sql.TxOptions{ReadOnly: true})
	if err != nil {
		return out, err
	}
	defer tx.Rollback()

	if out.Movies, err = heldMovies(tx, movies); err != nil {
		return out, err
	}
	if out.Shows, err = heldShows(tx, shows); err != nil {
		return out, err
	}
	if out.Unidentified.Movies, err = unidentifiedTitles(tx, `
		SELECT DISTINCT title FROM medias
		WHERE type = 'movie' AND COALESCE(file_path, '') <> '' AND COALESCE(tmdb_id, 0) <= 0
		ORDER BY title`); err != nil {
		return out, err
	}
	// Un épisode sans série rattachée compte parmi les non identifiés, sous
	// son propre titre : il est lisible, et rien ne dit de quelle série.
	if out.Unidentified.Shows, err = unidentifiedTitles(tx, `
		SELECT DISTINCT COALESCE(show_m.title, ep.title) AS label
		FROM medias ep
		LEFT JOIN medias season ON season.id = ep.parent_id AND season.type = 'season'
		LEFT JOIN medias show_m ON show_m.id = season.parent_id AND show_m.type = 'show'
		WHERE ep.type = 'episode' AND COALESCE(ep.file_path, '') <> '' AND COALESCE(show_m.tmdb_id, 0) <= 0
		ORDER BY label`); err != nil {
		return out, err
	}
	err = tx.QueryRow(`
		SELECT COUNT(CASE WHEN type = 'movie' THEN 1 END), COUNT(CASE WHEN type = 'episode' THEN 1 END)
		FROM medias WHERE COALESCE(file_path, '') <> ''`).Scan(&out.Totals.Movies, &out.Totals.Episodes)
	return out, err
}

// heldMovies répond pour chaque identifiant demandé, dans l'ordre demandé.
func heldMovies(tx *sql.Tx, ids []int) ([]mediaHubHeldMovie, error) {
	held := make([]mediaHubHeldMovie, 0, len(ids))
	if len(ids) == 0 {
		return held, nil
	}
	files := make(map[int]int, len(ids))
	rows, err := tx.Query(`
		SELECT tmdb_id, COUNT(*) FROM medias
		WHERE type = 'movie' AND COALESCE(file_path, '') <> '' AND tmdb_id IN (`+sqlPlaceholders(len(ids))+`)
		GROUP BY tmdb_id`, anyIDs(ids)...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id, count int
		if err := rows.Scan(&id, &count); err != nil {
			return nil, err
		}
		files[id] = count
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for _, id := range ids {
		held = append(held, mediaHubHeldMovie{TMDBID: id, Files: files[id]})
	}
	return held, nil
}

// heldShows compte les épisodes lisibles de chaque saison. Une série répartie
// sur deux dossiers additionne ses épisodes, et un épisode en deux exemplaires
// compte une fois ; un épisode sans numéro compte pour lui-même.
func heldShows(tx *sql.Tx, ids []int) ([]mediaHubHeldShow, error) {
	held := make([]mediaHubHeldShow, 0, len(ids))
	if len(ids) == 0 {
		return held, nil
	}
	seasons := make(map[int][]mediaHubHeldSeason, len(ids))
	rows, err := tx.Query(`
		SELECT show_m.tmdb_id, COALESCE(season.season_number, 0) AS number,
		       COUNT(DISTINCT CASE WHEN COALESCE(ep.episode_number, 0) > 0 THEN ep.episode_number ELSE -ep.id END)
		FROM medias ep
		JOIN medias season ON season.id = ep.parent_id AND season.type = 'season'
		JOIN medias show_m ON show_m.id = season.parent_id AND show_m.type = 'show'
		WHERE ep.type = 'episode' AND COALESCE(ep.file_path, '') <> ''
		  AND show_m.tmdb_id IN (`+sqlPlaceholders(len(ids))+`)
		GROUP BY show_m.tmdb_id, number
		ORDER BY show_m.tmdb_id, number`, anyIDs(ids)...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id int
		var season mediaHubHeldSeason
		if err := rows.Scan(&id, &season.SeasonNumber, &season.Episodes); err != nil {
			return nil, err
		}
		seasons[id] = append(seasons[id], season)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for _, id := range ids {
		show := mediaHubHeldShow{TMDBID: id, Seasons: []mediaHubHeldSeason{}}
		show.Seasons = append(show.Seasons, seasons[id]...)
		held = append(held, show)
	}
	return held, nil
}

func unidentifiedTitles(tx *sql.Tx, query string) ([]string, error) {
	titles := []string{}
	rows, err := tx.Query(query)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var title string
		if err := rows.Scan(&title); err != nil {
			return nil, err
		}
		titles = append(titles, title)
	}
	return titles, rows.Err()
}

func anyIDs(ids []int) []interface{} {
	args := make([]interface{}, len(ids))
	for i, id := range ids {
		args[i] = id
	}
	return args
}
