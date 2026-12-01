package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/mediahub"

	"github.com/julienschmidt/httprouter"
)

// La suppression depuis l'administration d'Onyx (ADR-0115) : MediaHub
// retire d'abord le titre de sorraa ou de Radarr/Sonarr, qui en efface les
// fichiers (ADR-0128), et en supprime les demandes, puis Onyx efface ce qui
// reste et l'oublie. Dans cet ordre : un titre effacé du disque mais toujours
// suivi serait retéléchargé dans l'heure.

// adminStorageForgetTimeout : sorraa répond vite, mais Sonarr relit toute sa
// liste de séries pour trouver la bonne par TMDB.
const adminStorageForgetTimeout = 60 * time.Second

// storageTarget est ce qu'il faut à MediaHub pour retrouver le titre.
type storageTarget struct {
	mediaType string // « movie » ou « tv », comme chez MediaHub
	tmdbID    int
	season    *int
}

type adminStorageDeleteResponse struct {
	indexer.DeleteReport
	// MediaHub est nul sans MediaHub configuré, ou pour un titre sans TMDB.
	MediaHub *mediahub.Removal `json:"mediahub"`
}

// AdminDeleteStorage supprime le film, la série ou la saison :id partout
// (DELETE /api/admin/storage/:id). Avec ?stop_tracking=false, le gestionnaire
// garde le titre (la case « Arrêter le suivi » de MediaHub, décochée) : seuls
// les fichiers et les demandes partent, et c'est à Onyx de les effacer.
func AdminDeleteStorage(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || id <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return
	}
	target, err := loadStorageTarget(id)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusNotFound, "Média introuvable dans Onyx")
		return
	}
	if err != nil {
		log.Printf("AdminDeleteStorage: load %d: %v", id, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	keepTracking := r.URL.Query().Get("stop_tracking") == "false"
	if !storageDeletionAllowed(w, id, keepTracking) {
		return
	}

	var removal *mediahub.Removal
	if target.tmdbID > 0 {
		got, err := forgetInMediaHub(r.Context(), userID, target, keepTracking)
		switch {
		case errors.Is(err, mediahub.ErrNotConfigured):
			// Pas de MediaHub : ni gestionnaire ni demandes à prévenir.
		case err != nil:
			writeForgetFailure(w, err, keepTracking)
			return
		default:
			removal = &got
		}
	}

	report, err := indexer.DeleteMedia(id)
	if err != nil {
		writeStorageDeleteError(w, "AdminDeleteStorage", err)
		return
	}
	if target.tmdbID > 0 {
		invalidateMediaHubStatus(target.tmdbID)
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(adminStorageDeleteResponse{DeleteReport: report, MediaHub: removal})
}

// storageDeletionAllowed vérifie, avant de toucher à quoi que ce soit, que
// personne ne regarde le titre et qu'Onyx a le droit de le supprimer. Suivi
// gardé, le gestionnaire n'effacera rien : il faut en plus qu'Onyx puisse
// écrire sur le disque (ADR-0128). Faux : la réponse est écrite.
func storageDeletionAllowed(w http.ResponseWriter, id int, keepTracking bool) bool {
	family, err := storageFamily(id)
	if err != nil {
		log.Printf("AdminDeleteStorage: family %d: %v", id, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return false
	}
	if viewers := playbackActivity.viewersOf(family); len(viewers) > 0 {
		writeJSONError(w, http.StatusConflict, "{0} regarde ce contenu en ce moment : rien n'a été supprimé.", strings.Join(viewers, ", "))
		return false
	}
	check := indexer.CheckDeletable
	if keepTracking {
		check = indexer.CheckErasable
	}
	if err := check(id); err != nil {
		writeStorageDeleteError(w, "AdminDeleteStorage", err)
		return false
	}
	return true
}

// loadStorageTarget lit le type et le TMDB du média ; une saison prend ceux
// de sa série et son numéro. Un épisode seul n'est pas proposé ici.
func loadStorageTarget(id int) (storageTarget, error) {
	var mediaType string
	var tmdbID, seasonNumber, parentTMDB int
	err := database.DB.QueryRow(`SELECT m.type, COALESCE(m.tmdb_id, 0), COALESCE(m.season_number, 0), COALESCE(p.tmdb_id, 0)
		FROM medias m LEFT JOIN medias p ON p.id = m.parent_id
		WHERE m.id = ? AND m.type IN ('movie', 'show', 'season')`, id).
		Scan(&mediaType, &tmdbID, &seasonNumber, &parentTMDB)
	if err != nil {
		return storageTarget{}, err
	}
	switch mediaType {
	case "movie":
		return storageTarget{mediaType: "movie", tmdbID: tmdbID}, nil
	case "show":
		return storageTarget{mediaType: "tv", tmdbID: tmdbID}, nil
	default:
		return storageTarget{mediaType: "tv", tmdbID: parentTMDB, season: &seasonNumber}, nil
	}
}

func forgetInMediaHub(parent context.Context, userID int, target storageTarget, keepTracking bool) (mediahub.Removal, error) {
	account, err := mediaHubAccount(userID)
	if err != nil {
		return mediahub.Removal{}, err
	}
	ctx, cancel := context.WithTimeout(parent, adminStorageForgetTimeout)
	defer cancel()
	client := mediaHubClient(mediaHubHTTPClient)
	if keepTracking {
		return client.ForgetRequests(ctx, account, target.tmdbID, target.mediaType, target.season)
	}
	return client.ForgetMedia(ctx, account, target.tmdbID, target.mediaType, target.season)
}

// writeForgetFailure : rien n'a été supprimé. Toujours 502, jamais le 401
// de MediaHub tel quel, que l'app prendrait pour une session expirée.
func writeForgetFailure(w http.ResponseWriter, err error, keepTracking bool) {
	var status *mediahub.StatusError
	message := i18n.Key("{0} ne répond pas : rien n'a été supprimé.")
	args := []any{companionLabel()}
	switch {
	case keepTracking && (errors.Is(err, mediahub.ErrUnsupported) || errors.As(err, &status) && status.Status == http.StatusNotFound):
		message = i18n.Key("{0} ne sait pas garder le suivi d'un titre supprimé. Rien n'a été supprimé.")
	case errors.As(err, &status) && status.Status == http.StatusNotFound:
		message = i18n.Key("MediaHub est trop ancien pour retirer le titre de sorraa ou de Radarr/Sonarr : mettez-le à jour. Rien n'a été supprimé.")
	case errors.As(err, &status) && (status.Status == http.StatusUnauthorized || status.Status == http.StatusForbidden):
		message = i18n.Key("MediaHub refuse : votre compte n'y a pas le droit de supprimer des médias. Rien n'a été supprimé.")
	case errors.As(err, &status):
		var body errorResponse
		if json.Unmarshal(status.Body, &body) == nil && body.Error != "" {
			message = i18n.Key("{0} Rien n'a été supprimé.")
			args = []any{body.Error}
		}
	case errors.Is(err, mediahub.ErrUnsupported):
		message = i18n.Key("OnyxHub ne sait pas retirer un titre de son gestionnaire : rien n'a été supprimé.")
	default:
		log.Printf("AdminDeleteStorage: mediahub: %v", err)
	}
	writeJSONError(w, http.StatusBadGateway, message, args...)
}
