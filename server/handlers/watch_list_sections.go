package handlers

import (
	"encoding/json"
	"net/http"

	"github.com/julienschmidt/httprouter"
)

// Les catégories d'une liste et l'ordre de ses titres (ADR
// 2026-12-06-fytroz-les-listes-se-rangent-par-categories). Les règles tiennent
// dans le package watchlists : ici, on décode et on traduit les erreurs.

type watchListSectionRequest struct {
	Name string `json:"name"`
}

type watchListSectionOrderRequest struct {
	SectionIDs []int `json:"section_ids"`
}

// watchListArrangeRequest range item_ids, dans cet ordre, dans la catégorie
// section_id (0 : hors catégorie).
type watchListArrangeRequest struct {
	SectionID int   `json:"section_id"`
	ItemIDs   []int `json:"item_ids"`
}

// decodeWatchListBody lit le corps JSON d'une écriture sur une liste.
func decodeWatchListBody(w http.ResponseWriter, r *http.Request, into interface{}) bool {
	r.Body = http.MaxBytesReader(w, r.Body, watchListBodyLimit)
	if err := json.NewDecoder(r.Body).Decode(into); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return false
	}
	return true
}

// CreateWatchListSection ajoute une catégorie à la fin d'une liste que le
// compte peut remplir (POST /api/lists/:id/sections).
func CreateWatchListSection(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	var req watchListSectionRequest
	if !decodeWatchListBody(w, r, &req) {
		return
	}
	section, err := watchListStore().CreateSection(userID, listID, req.Name)
	if err != nil {
		writeWatchListError(w, "CreateWatchListSection", err)
		return
	}
	writeWatchListJSON(w, http.StatusCreated, section)
}

// OrderWatchListSections range les catégories d'une liste dans l'ordre donné
// (PUT /api/lists/:id/sections).
func OrderWatchListSections(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	var req watchListSectionOrderRequest
	if !decodeWatchListBody(w, r, &req) {
		return
	}
	if err := watchListStore().OrderSections(userID, listID, req.SectionIDs); err != nil {
		writeWatchListError(w, "OrderWatchListSections", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}

// RenameWatchListSection renomme une catégorie
// (PUT /api/lists/:id/sections/:section).
func RenameWatchListSection(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	sectionID, ok := listIDParam(w, ps, "section")
	if !ok {
		return
	}
	var req watchListSectionRequest
	if !decodeWatchListBody(w, r, &req) {
		return
	}
	if err := watchListStore().RenameSection(userID, listID, sectionID, req.Name); err != nil {
		writeWatchListError(w, "RenameWatchListSection", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}

// DeleteWatchListSection supprime une catégorie ; ses titres restent dans la
// liste, hors catégorie (DELETE /api/lists/:id/sections/:section).
func DeleteWatchListSection(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	sectionID, ok := listIDParam(w, ps, "section")
	if !ok {
		return
	}
	if err := watchListStore().DeleteSection(userID, listID, sectionID); err != nil {
		writeWatchListError(w, "DeleteWatchListSection", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}

// ArrangeWatchListItems range des titres dans une catégorie, dans l'ordre
// donné (PUT /api/lists/:id/items).
func ArrangeWatchListItems(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	var req watchListArrangeRequest
	if !decodeWatchListBody(w, r, &req) {
		return
	}
	if err := watchListStore().ArrangeItems(userID, listID, req.SectionID, req.ItemIDs); err != nil {
		writeWatchListError(w, "ArrangeWatchListItems", err)
		return
	}
	writeWatchListJSON(w, http.StatusOK, statusResponse{Status: "ok"})
}
