package handlers

import (
	"encoding/json"
	"net/http"

	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// Demander d'un coup les titres absents d'une saga (ADR
// 2026-12-30-fytroz-demander-une-saga-d-un-coup).

const (
	// collectionRequestFilms : les films de la saga, sans ce que l'assistant a
	// ajouté autour.
	collectionRequestFilms = "films"
	// collectionRequestAll : les films et les ajouts.
	collectionRequestAll = "all"
)

type collectionRequestBody struct {
	Scope string `json:"scope"`
}

// RequestCollectionTitles demande les titres d'une saga que le serveur n'a pas
// (POST /api/collection/:id/request). Le tri, l'envoi et le récapitulatif sont
// ceux d'une liste (requestListTitles) ; la route exige request_media.
func RequestCollectionTitles(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<10)
	var req collectionRequestBody
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil ||
		(req.Scope != collectionRequestFilms && req.Scope != collectionRequestAll) {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	hub := mediaHubClient(mediaHubHTTPClient)
	if !hub.Configured() {
		writeMediaHubFailure(w, "RequestCollectionTitles", mediahub.ErrNotConfigured)
		return
	}
	collection, ok := visibleCollection(w, r, ps, userID)
	if !ok {
		return
	}
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	result := requestListTitles(r.Context(), hub, account,
		collectionTitles(collection, req.Scope == collectionRequestAll), true, i18n.FromWriter(w))
	requestTrack.stir(userID)
	writeWatchListJSON(w, http.StatusOK, result)
}

// collectionTitles rend les titres d'une saga sous la forme que la demande
// groupée connaît, chacun une fois : l'assistant peut ranger le même titre dans
// deux catégories.
func collectionTitles(collection *models.CollectionDetails, withExtras bool) []models.WatchListItem {
	titles := collection.Parts
	if withExtras {
		titles = append([]models.CatalogItem{}, titles...)
		for _, group := range collection.Extras {
			titles = append(titles, group.Titles...)
		}
	}
	seen := make(map[string]bool, len(titles))
	items := make([]models.WatchListItem, 0, len(titles))
	for _, title := range titles {
		key := mediahub.AvailabilityKey(title.MediaType, title.TMDBID)
		if seen[key] {
			continue
		}
		seen[key] = true
		items = append(items, models.WatchListItem{
			MediaType: title.MediaType, TMDBID: title.TMDBID, Title: title.Title,
			PosterURL: title.PosterURL, MediaID: title.LocalID,
		})
	}
	return items
}
