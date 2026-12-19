package handlers

import (
	"database/sql"
	"errors"
	"fmt"
	"log"
	"net/http"
	"sort"
	"strconv"

	"project-player/server/database"
	"project-player/server/indexer"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// ListWatchListSeasons rend les saisons d'une série qu'on peut ranger une à
// une dans une liste (GET /api/list-seasons?media_id= ou ?tmdb_id=) : celles
// de TMDB, chacune disant si le serveur en a au moins un épisode, ou à défaut
// celles du serveur (ADR 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
//
// La route ne demande pas le droit de demander un titre : ranger une saison
// dans une liste n'en est pas une, et /api/requests/media/:id le réclame.
// Les épisodes spéciaux (saison 0) n'y figurent pas : 0 veut dire « le titre
// entier » dans une liste.
func ListWatchListSeasons(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	q := r.URL.Query()
	mediaID, _ := strconv.Atoi(q.Get("media_id"))
	tmdbID, _ := strconv.Atoi(q.Get("tmdb_id"))
	if mediaID <= 0 && tmdbID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Paramètre media_id ou tmdb_id invalide")
		return
	}
	showID, tmdbID, err := watchListSeasonShow(mediaID, tmdbID)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusNotFound, "Série introuvable")
		return
	}
	if err != nil {
		log.Printf("ListWatchListSeasons: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if !mediaVisible(w, userID, showID) {
		return
	}
	held, err := heldSeasonEpisodes(showID)
	if err != nil {
		log.Printf("ListWatchListSeasons: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}

	lang := languageOf(r)
	seasons := []models.WatchListSeason{}
	listed := map[int]bool{}
	for _, s := range FetchTMDBShowSeasons(tmdbID, lang) {
		name := s.Name
		if name == "" {
			name = lang.seasonLabel(s.Number)
		}
		listed[s.Number] = true
		seasons = append(seasons, models.WatchListSeason{
			SeasonNumber: s.Number,
			Name:         name,
			EpisodeCount: s.EpisodeCount,
			AirDate:      s.AirDate,
			OnServer:     held[s.Number] > 0,
		})
	}
	// Une saison que le serveur a et que TMDB ne liste pas (série sans
	// correspondance, TMDB injoignable) reste rangeable.
	for number, count := range held {
		if listed[number] {
			continue
		}
		seasons = append(seasons, models.WatchListSeason{
			SeasonNumber: number,
			Name:         lang.seasonLabel(number),
			EpisodeCount: count,
			OnServer:     true,
		})
	}
	sort.Slice(seasons, func(i, j int) bool { return seasons[i].SeasonNumber < seasons[j].SeasonNumber })
	writeWatchListJSON(w, http.StatusOK, models.WatchListSeasons{Seasons: seasons})
}

// watchListSeasonShow rend la fiche du serveur (0 sans elle) et l'identifiant
// TMDB (0 sans lui) de la série désignée. sql.ErrNoRows : media_id ne désigne
// pas une série.
func watchListSeasonShow(mediaID, tmdbID int) (showID, showTMDB int, err error) {
	if mediaID > 0 {
		showID = indexer.ResolveCanonicalShowID(mediaID)
		var known sql.NullInt64
		err := database.DB.QueryRow(
			`SELECT tmdb_id FROM medias WHERE id = ? AND type = 'show'`, showID).Scan(&known)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return 0, 0, err
			}
			return 0, 0, fmt.Errorf("load list season show: %w", err)
		}
		return showID, int(known.Int64), nil
	}
	err = database.DB.QueryRow(
		`SELECT COALESCE(MIN(id), 0) FROM medias WHERE tmdb_id = ? AND type = 'show'`, tmdbID).Scan(&showID)
	if err != nil {
		return 0, 0, fmt.Errorf("find list season show: %w", err)
	}
	return showID, tmdbID, nil
}

// heldSeasonEpisodes compte, par numéro de saison, les épisodes d'une série
// qui ont un fichier. Même lecture du numéro que la résolution des éléments
// d'une liste (watchlists.resolvedItems) : celui de l'épisode, sinon celui de
// sa saison.
func heldSeasonEpisodes(showID int) (map[int]int, error) {
	held := map[int]int{}
	if showID <= 0 {
		return held, nil
	}
	rows, err := database.DB.Query(`
		SELECT COALESCE(NULLIF(e.season_number, 0), sn.season_number, 0) AS number, COUNT(*)
		FROM medias e
		JOIN medias sn ON e.parent_id = sn.id AND sn.type = 'season'
		WHERE sn.parent_id = ? AND e.type = 'episode'
		  AND e.file_path IS NOT NULL AND e.file_path <> ''
		GROUP BY number`, showID)
	if err != nil {
		return nil, fmt.Errorf("count held season episodes: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var number, count int
		if err := rows.Scan(&number, &count); err != nil {
			return nil, fmt.Errorf("scan held season episodes: %w", err)
		}
		if number > 0 {
			held[number] = count
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("count held season episodes: %w", err)
	}
	return held, nil
}
