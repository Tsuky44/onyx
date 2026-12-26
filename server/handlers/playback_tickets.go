package handlers

import (
	"encoding/json"
	"log"
	"net/http"

	"github.com/julienschmidt/httprouter"
	"project-player/server/database"
	"project-player/server/parental"
	"project-player/server/playbackauth"
	"project-player/server/streamcache"
)

var PlaybackTickets = playbackauth.NewStore()

// ticketRenewAfterSeconds est l'intervalle de renouvellement annoncé aux
// lecteurs, bien en deçà de playbackauth.TTL.
const ticketRenewAfterSeconds = 300

// CreatePlaybackTicket délivre le ticket sans lequel rien ne se lit (POST
// /api/playback/tickets). Tout compte voit le catalogue entier (ADR-0001), sauf
// un profil enfant : sa limite se tient ici aussi, pour qu'un identifiant
// deviné ou retenu n'ouvre pas ce que les listes cachent.
func CreatePlaybackTicket(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body struct {
		MediaID int `json:"media_id"`
		// "download" demande un ticket d'échéance longue
		// (playbackauth.DownloadTTL), "cast" un ticket de diffusion
		// (playbackauth.CastIdle) ; tout le reste est une lecture.
		Purpose string `json:"purpose"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&body) != nil || body.MediaID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return
	}
	if !isPlayableMedia(body.MediaID) {
		writeJSONError(w, http.StatusNotFound, "Média lisible introuvable")
		return
	}
	if !mediaVisible(w, userID, body.MediaID) {
		return
	}
	// Télécharger n'est pas regarder : le fichier se prend à toute heure.
	if body.Purpose != "download" && !screenTimeLeft(w, userID) {
		return
	}
	issue := PlaybackTickets.Issue
	var minAge *int
	var addedFor, hiddenFor []int
	switch body.Purpose {
	case "download":
		issue = PlaybackTickets.IssueDownload
		if age, err := parental.AgeOf(body.MediaID); err != nil {
			// Un âge qu'on n'a pas pu lire est un âge inconnu : le
			// téléchargement part, et reste caché aux profils enfants.
			log.Printf("CreatePlaybackTicket: %v", err)
		} else {
			minAge = age.Effective()
		}
		var err error
		if addedFor, hiddenFor, err = parental.ChildrenMarking(body.MediaID); err != nil {
			log.Printf("CreatePlaybackTicket: %v", err)
		}
	case "cast":
		// Un téléviseur lit avec ce ticket : chaque requête de flux le
		// prolonge, téléphone endormi (playbackauth/cast.go).
		issue = PlaybackTickets.IssueCast
	}
	token, ticket, err := issue(userID, body.MediaID)
	if err != nil {
		writeJSONError(w, http.StatusServiceUnavailable, "Ticket de lecture indisponible")
		return
	}
	if body.Purpose != "download" {
		warmForPlayback(body.MediaID)
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(playbackTicketResponse{
		Ticket: token, ExpiresAt: ticket.ExpiresAt, RenewAfterSeconds: ticketRenewAfterSeconds,
		MinAge: minAge, AddedFor: addedFor, HiddenFor: hiddenFor,
	})
}

// warmForPlayback réveille le disque pendant que l'app se prépare (voir
// streamcache.Warm). Le chemin se lit ici, avant de rendre la main ; le disque,
// lui, n'est touché qu'en arrière-plan.
func warmForPlayback(mediaID int) {
	var path string
	err := database.DB.QueryRow("SELECT COALESCE(file_path, '') FROM medias WHERE id = ?", mediaID).Scan(&path)
	if err != nil {
		log.Printf("CreatePlaybackTicket: préchargement de %d: %v", mediaID, err)
		return
	}
	if path != "" {
		streamcache.Warm(path)
	}
}

// Secrets travel in the body, never in the management URL or access logs.
func UpdatePlaybackTicket(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body struct {
		Ticket string `json:"ticket"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&body) != nil || len(body.Ticket) != 43 {
		writeJSONError(w, http.StatusBadRequest, "Ticket de lecture invalide")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if r.Method == http.MethodDelete {
		PlaybackTickets.Revoke(body.Ticket, userID)
		w.WriteHeader(http.StatusNoContent)
		return
	}
	ticket, err := PlaybackTickets.Renew(body.Ticket, userID)
	if err != nil {
		writeJSONError(w, http.StatusUnauthorized, "Ticket de lecture expiré")
		return
	}
	// Le compte a pu devenir un profil enfant pendant la lecture.
	if !mediaVisible(w, userID, ticket.MediaID) {
		PlaybackTickets.Revoke(body.Ticket, userID)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(playbackTicketRenewal{ExpiresAt: ticket.ExpiresAt})
}
