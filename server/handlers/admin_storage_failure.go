package handlers

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strings"

	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/mediahub"
)

// Ce que l'administration répond quand une suppression n'a pas abouti, ou ne
// pourra pas aboutir.

// storageDeleteFailure est le refus d'une suppression. Uncertain : elle a pu
// avoir lieu quand même, et l'app ne doit ni la dire ratée ni passer au titre
// suivant.
type storageDeleteFailure struct {
	Error     string `json:"error"`
	Uncertain bool   `json:"uncertain,omitempty"`
}

// writeStorageFailure répond un refus, avec ce qu'on sait de son issue.
func writeStorageFailure(w http.ResponseWriter, status int, uncertain bool, message string, args ...any) {
	text := i18n.Respond(w, message, args...)
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(storageDeleteFailure{Error: text, Uncertain: uncertain})
}

// writeForgetFailure : MediaHub n'a pas confirmé le retrait, Onyx n'a rien
// effacé. Toujours statusDependencyFailed : la réponse garde son corps derrière
// un proxy, et l'app n'y lit ni une session expirée (401) ni un serveur trop
// ancien (404).
func writeForgetFailure(w http.ResponseWriter, err error, keepTracking bool) {
	uncertain := errors.Is(err, mediahub.ErrUnconfirmed)
	var message string
	var args []any
	if uncertain {
		message, args = unconfirmedText(err, keepTracking)
	} else {
		message, args = refusedText(err, keepTracking)
	}
	writeStorageFailure(w, statusDependencyFailed, uncertain, message, args...)
}

// unconfirmedText : le retrait est parti, et rien ne dit comment il a fini.
// Aucune de ces phrases n'affirme que rien n'a été supprimé.
func unconfirmedText(err error, keepTracking bool) (string, []any) {
	label := companionLabel()
	log.Printf("AdminDeleteStorage: mediahub: %v", err)
	var status *mediahub.StatusError
	if keepTracking {
		// Suivi gardé : le gestionnaire n'efface rien, et Onyx n'a rien fait.
		return i18n.Key("{0} n'a pas confirmé : les demandes de ce titre sont peut-être supprimées, ses fichiers sont intacts. Actualisez dans un instant."), []any{label}
	}
	if !errors.As(err, &status) {
		return i18n.Key("{0} n'a pas répondu à temps : il retire peut-être encore le titre. Actualisez dans un instant."), []any{label}
	}
	log.Printf("AdminDeleteStorage: mediahub: body %.200q", status.Body)
	if said, _, spoken := status.Refusal(); spoken {
		return i18n.Key("{0} La suppression se termine peut-être encore : actualisez dans un instant."), []any{sentence(said)}
	}
	return i18n.Key("{0}, ou un proxy devant lui, a répondu {1} sans explication : le titre est peut-être en train d'être retiré. Actualisez dans un instant."), []any{label, status.Status}
}

// refusedText : le retrait n'a pas eu lieu, et pourquoi.
func refusedText(err error, keepTracking bool) (string, []any) {
	label := companionLabel()
	log.Printf("AdminDeleteStorage: mediahub: %v", err)
	var status *mediahub.StatusError
	if !errors.As(err, &status) {
		switch {
		case errors.Is(err, mediahub.ErrNotConfigured):
			return i18n.Key("{0} n'a pas de clé d'intégration dans les réglages de ce serveur : rien n'a été supprimé."), []any{label}
		case errors.Is(err, mediahub.ErrUnsupported) && keepTracking:
			return i18n.Key("{0} ne sait pas garder le suivi d'un titre supprimé. Rien n'a été supprimé."), []any{label}
		case errors.Is(err, mediahub.ErrUnsupported):
			return i18n.Key("OnyxHub ne sait pas retirer un titre de son gestionnaire : rien n'a été supprimé."), nil
		}
		return i18n.Key("{0} ne répond pas : rien n'a été supprimé."), []any{label}
	}

	log.Printf("AdminDeleteStorage: mediahub: body %.200q", status.Body)
	said, code, spoken := status.Refusal()
	switch {
	case status.Status == http.StatusNotFound || status.Status == http.StatusMethodNotAllowed:
		if keepTracking {
			return i18n.Key("{0} ne sait pas garder le suivi d'un titre supprimé. Rien n'a été supprimé."), []any{label}
		}
		return i18n.Key("{0} est trop ancien pour retirer le titre de sorraa ou de Radarr/Sonarr : mettez-le à jour. Rien n'a été supprimé."), []any{label}
	case status.Status >= 300 && status.Status < 400:
		return i18n.Key("L'adresse de {0} redirige ailleurs (code {1}) : corrigez-la dans les réglages de ce serveur. Rien n'a été supprimé."), []any{label, status.Status}
	case spoken && status.Status == http.StatusUnauthorized:
		return i18n.Key("{0} refuse la clé d'intégration de ce serveur : corrigez-la dans ses réglages. Rien n'a été supprimé."), []any{label}
	case spoken && status.Status == http.StatusForbidden:
		return i18n.Key("{0} refuse : votre compte n'y a pas le droit de supprimer des médias. Rien n'a été supprimé."), []any{label}
	case spoken && code == mediahub.ManagerFailed:
		// Le gestionnaire efface fichier par fichier : seul le côté d'Onyx est sûr.
		return i18n.Key("{0} Onyx n'a rien effacé de son côté."), []any{sentence(said)}
	case spoken:
		return i18n.Key("{0} Rien n'a été supprimé."), []any{sentence(said)}
	default:
		return i18n.Key("{0}, ou un proxy devant lui, a répondu {1} sans explication. Rien n'a été supprimé."), []any{label, status.Status}
	}
}

// sentence ferme la phrase du compagnon, que la nôtre suit.
func sentence(text string) string {
	text = strings.TrimSpace(text)
	if text == "" || strings.ContainsAny(text[len(text)-1:], ".!?") {
		return text
	}
	return text + "."
}

// writeStorageEraseFailure : MediaHub a déjà fait sa part, et Onyx n'efface pas
// ce qui reste. « Rien n'a été supprimé » serait faux.
func writeStorageEraseFailure(w http.ResponseWriter, err error, removal mediahub.Removal) {
	var notWritable *indexer.NotWritableError
	if !errors.As(err, &notWritable) {
		writeStorageDeleteError(w, "AdminDeleteStorage", err)
		return
	}
	log.Printf("AdminDeleteStorage: %v", err)
	message := i18n.Key("{0} a supprimé les demandes du titre, mais Onyx n'a pas le droit d'écrire dans « {1} » : ses fichiers sont toujours là, à effacer à la main.")
	if removal.ManagerRemoved {
		message = i18n.Key("{0} a retiré le titre, mais Onyx n'a pas le droit d'écrire dans « {1} » : les fichiers qui y restent sont à effacer à la main.")
	}
	writeStorageFailure(w, http.StatusConflict, false, message, companionLabel(), notWritable.Dir)
}

// storageBlockText dit, avant même qu'on essaie, pourquoi aucune suppression
// n'aboutira et quoi mettre à jour. Vide quand rien ne s'y oppose.
func storageBlockText(lang string, support mediahub.RemovalSupport) string {
	switch support.Block {
	case mediahub.RemovalMissing:
		hub := strings.TrimSpace("MediaHub " + support.Version)
		return i18n.T(lang, "{0} ne sait pas retirer un titre de sorraa ou de Radarr/Sonarr, qui le retéléchargerait aussitôt. Mettez MediaHub à jour pour pouvoir supprimer ici.", hub)
	case mediahub.RemovalUnsupported:
		return i18n.T(lang, "OnyxHub ne sait pas retirer un titre de son gestionnaire, qui le retéléchargerait aussitôt. Passez à MediaHub pour pouvoir supprimer ici.")
	case mediahub.RemovalKeyMissing:
		return i18n.T(lang, "Aucune clé d'intégration MediaHub n'est enregistrée sur ce serveur : ajoutez-la dans ses réglages pour pouvoir supprimer ici.")
	case mediahub.RemovalKeyRefused:
		return i18n.T(lang, "MediaHub refuse la clé d'intégration de ce serveur : corrigez-la dans ses réglages pour pouvoir supprimer ici.")
	case mediahub.RemovalForbidden:
		return i18n.T(lang, "Votre compte MediaHub n'a pas le droit de supprimer des médias : un administrateur de MediaHub peut le lui donner.")
	default:
		return ""
	}
}
