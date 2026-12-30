package handlers

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"

	"project-player/server/episodeorder"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/mediahub"

	"github.com/julienschmidt/httprouter"
)

// Les évènements que MediaHub pousse vers Onyx (ADR-0089), à la place de
// l'import annoncé par OnyxHub (ADR-0074) : une demande a changé, ou Radarr
// et Sonarr viennent d'importer un fichier. Onyx oublie ce qu'il gardait en
// cache sur le titre, et indexe le fichier maintenant plutôt qu'au prochain
// passage du moniteur.

// maxEventSize : une demande sérialisée et sa centaine de chemins au plus.
const maxEventSize = 256 << 10

// MediaHubEvents reçoit un évènement (POST /api/integrations/mediahub/events).
// Sans compte : c'est MediaHub qui appelle, avec la clé d'intégration et la
// signature du corps.
func MediaHubEvents(w http.ResponseWriter, r *http.Request, _ httprouter.Params) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxEventSize))
	if err != nil {
		writeJSONError(w, http.StatusRequestEntityTooLarge, "Évènement trop gros")
		return
	}
	if err := mediahub.VerifyDelivery(r.Header, body, mediaHubInboundKey()); err != nil {
		message := i18n.Key("Clé d'intégration invalide")
		if errors.Is(err, mediahub.ErrBadSignature) {
			message = i18n.Key("Signature invalide")
		}
		writeJSONError(w, http.StatusUnauthorized, message)
		return
	}
	event, err := mediahub.DecodeEvent(body)
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}

	delivery := r.Header.Get("X-MediaHub-Delivery")
	if delivery == "" {
		delivery = event.ID
	}
	if mediahub.FirstDelivery(delivery) {
		if err := applyMediaHubEvent(event); err != nil {
			// Un 4xx : MediaHub ne réessaie pas un corps qu'Onyx ne lira pas mieux.
			writeJSONError(w, http.StatusBadRequest, "Données d’évènement invalides")
			return
		}
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusAccepted)
	_ = json.NewEncoder(w).Encode(statusResponse{Status: "accepted"})
}

// applyMediaHubEvent fait ce que l'évènement demande. Un évènement inconnu
// est accepté sans rien faire : une version plus récente de MediaHub peut en
// ajouter.
func applyMediaHubEvent(event mediahub.Event) error {
	switch event.Event {
	case mediahub.EventImported:
		var data mediahub.ImportedData
		if err := json.Unmarshal(event.Data, &data); err != nil ||
			len(data.Paths) > mediahub.MaxImportPaths || len(data.PreviousPaths) > mediahub.MaxImportPaths {
			return errors.New("bad media.imported data")
		}
		invalidateMediaHubStatus(data.TMDBID)
		applyAnnouncedEpisodeOrder(data)
		// Un renommage : l'ancien dossier se relit aussi, pour que la
		// bibliothèque y voie le fichier parti.
		indexer.NudgeLibraryMonitor(data.PreviousPaths...)
		// Les chemins sont ceux de Radarr et Sonarr : le moniteur ignore ceux
		// qui ne tombent dans aucune bibliothèque, et relève quand même les
		// dossiers surveillés. Un import déjà fini (sorraa) se regarde tout de
		// suite : le titre devient lisible une dizaine de secondes plus tôt.
		if data.Settled {
			indexer.NudgeSettledImport(data.Paths...)
		} else {
			indexer.NudgeLibraryMonitor(data.Paths...)
		}
	case mediahub.EventCreated, mediahub.EventStatusChanged, mediahub.EventDeleted:
		var data mediahub.RequestEventData
		if err := json.Unmarshal(event.Data, &data); err != nil {
			return errors.New("bad request event data")
		}
		invalidateMediaHubStatus(data.Request.TMDBID)
		switch event.Event {
		case mediahub.EventCreated:
			newRequestPush.nudge()
			stirRequester(data.Request.Requester)
		case mediahub.EventStatusChanged:
			requestUpdatePush.observe(data)
			// Acceptée ou prise par le gestionnaire : le téléchargement suit de
			// près, et lui n'a pas d'évènement.
			stirRequester(data.Request.Requester)
		}
	case mediahub.EventTest:
		log.Printf("MediaHubEvents: évènement de test reçu (%s)", event.ID)
	}
	return nil
}

// stirRequester relève sans attendre les demandes de ce compte.
func stirRequester(username string) {
	users, err := accountsNamed(username)
	if err != nil {
		log.Printf("MediaHubEvents: %v", err)
	}
	for _, userID := range users {
		requestTrack.stir(userID)
	}
}

// applyAnnouncedEpisodeOrder retient l'ordre d'épisodes que le gestionnaire
// annonce pour une série (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie).
// Il nomme les fichiers dans le découpage que MediaHub a choisi, que la
// disponibilité redit aussi (applyMediaHubEpisodeOrder) : le webhook n'est plus
// le seul à l'apporter (ADR 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub).
func applyAnnouncedEpisodeOrder(data mediahub.ImportedData) {
	if data.EpisodeGroupID == nil || data.MediaType != "tv" || data.TMDBID <= 0 {
		return
	}
	rememberEpisodeOrder(data.TMDBID, *data.EpisodeGroupID, episodeorder.SourceManager, "MediaHubEvents")
}
