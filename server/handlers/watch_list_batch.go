package handlers

import (
	"encoding/json"
	"net/http"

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
}

type watchListBatchSection struct {
	// Name vide : hors catégorie.
	Name  string                 `json:"name"`
	Items []watchListItemRequest `json:"items"`
}

type watchListBatchUndoRequest struct {
	ItemIDs    []int `json:"item_ids"`
	SectionIDs []int `json:"section_ids"`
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
	batch, err := watchListStore().AddBatch(userID, listID, sections)
	if err != nil {
		writeWatchListError(w, "AddWatchListBatch", err)
		return
	}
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
	var req watchListBatchUndoRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if err := watchListStore().RemoveBatch(userID, listID, req.ItemIDs, req.SectionIDs); err != nil {
		writeWatchListError(w, "UndoWatchListBatch", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}
