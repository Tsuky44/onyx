package handlers

import (
	"encoding/json"
	"net/http"

	"project-player/server/models"
	"project-player/server/watchlists"

	"github.com/julienschmidt/httprouter"
)

// L'ajout groupé à une liste et son annulation (ADR
// 2026-12-07-fytroz-un-assistant-compose-une-liste) : la proposition de
// l'assistant entre d'un seul geste, catégories comprises.

// watchListBatchBodyLimit : deux cents titres et leurs affiches tiennent dans
// une trentaine de kilo-octets.
const watchListBatchBodyLimit = 128 << 10

type watchListBatchRequest struct {
	Sections []watchListBatchSection `json:"sections"`
	// ReplaceSeries : une série entière déjà dans la liste en sort quand le
	// lot range au moins une de ses saisons.
	ReplaceSeries bool `json:"replace_series"`
}

type watchListBatchSection struct {
	// Name vide : hors catégorie.
	Name  string                 `json:"name"`
	Items []watchListItemRequest `json:"items"`
}

// AddWatchListBatch range des titres par catégories dans une liste que le
// compte peut remplir (POST /api/lists/:id/batch). Tout entre, ou rien.
func AddWatchListBatch(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, watchListBatchBodyLimit)
	var req watchListBatchRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	sections := make([]watchlists.BatchSection, 0, len(req.Sections))
	for _, sec := range req.Sections {
		titles := make([]watchlists.BatchTitle, 0, len(sec.Items))
		for _, item := range sec.Items {
			titles = append(titles, watchlists.BatchTitle{
				MediaID: item.MediaID,
				Season:  item.Season,
				Catalog: watchlists.CatalogTitle{
					MediaType:   item.MediaType,
					TMDBID:      item.TMDBID,
					Title:       item.Title,
					PosterPath:  item.PosterPath,
					ReleaseDate: item.ReleaseDate,
				},
			})
		}
		sections = append(sections, watchlists.BatchSection{Name: sec.Name, Titles: titles})
	}
	add := watchListStore().AddBatch
	if req.ReplaceSeries {
		add = watchListStore().AddBatchReplacing
	}
	batch, err := add(userID, listID, sections)
	if err != nil {
		writeWatchListError(w, "AddWatchListBatch", err)
		return
	}
	added := []string{}
	for _, sec := range req.Sections {
		for _, item := range sec.Items {
			added = append(added, item.Title)
		}
	}
	noticeListChanged(userID, listID, added, nil)
	writeWatchListJSON(w, http.StatusOK, batch)
}

// UndoWatchListBatch défait un ajout groupé (POST /api/lists/:id/batch/undo) :
// le corps est le résultat de l'ajout, renvoyé tel quel.
func UndoWatchListBatch(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, watchListBatchBodyLimit)
	var req models.WatchListBatch
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if err := watchListStore().UndoBatch(userID, listID, req); err != nil {
		writeWatchListError(w, "UndoWatchListBatch", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}
