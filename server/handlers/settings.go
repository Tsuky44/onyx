package handlers

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"

	"project-player/server/config"
	"project-player/server/indexer"
	"project-player/server/medialang"

	"github.com/julienschmidt/httprouter"
)

// GetSettings returns public server settings (GET /api/settings).
func GetSettings(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(config.Snapshot())
}

// UpdateSettings persists partial settings updates (PUT /api/settings).
func UpdateSettings(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	w.Header().Set("Content-Type", "application/json")

	var req config.UpdateRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}

	// Avant toute écriture : un refus ne laisse pas la moitié de la requête
	// enregistrée.
	if err := config.CheckRequestServiceNeedsTMDB(req); err != nil {
		writeJSONError(w, http.StatusConflict, "Une clé TMDB est nécessaire pour activer les demandes : enregistrez-la d'abord.")
		return
	}

	previousLanguage := medialang.Base()
	snapshot, err := config.ApplyUpdate(req)
	if errors.Is(err, config.ErrInvalidRequestService) {
		writeJSONError(w, http.StatusBadRequest, "Service de demandes inconnu")
		return
	}
	if errors.Is(err, config.ErrInvalidOTPPolicy) {
		writeJSONError(w, http.StatusBadRequest, "Politique de validation en deux étapes inconnue")
		return
	}
	if errors.Is(err, config.ErrInvalidListAssistant) {
		writeJSONError(w, http.StatusBadRequest, "Réglage de l'assistant de liste invalide")
		return
	}
	if err != nil {
		log.Printf("UpdateSettings error: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Impossible d’enregistrer les réglages")
		return
	}

	// La langue des métadonnées a changé : les textes déjà en base suivent
	// tout de suite, et ce qui manque dans l'autre langue se complète derrière.
	if language := medialang.Base(); language != previousLanguage {
		if err := medialang.Rebase(previousLanguage, language); err != nil {
			log.Printf("UpdateSettings: %v", err)
		}
		indexer.TranslateMissingAsync()
	}

	json.NewEncoder(w).Encode(snapshot)
}
