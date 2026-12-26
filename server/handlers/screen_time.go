package handlers

import (
	"log"
	"net/http"
	"time"

	"project-player/server/parental"

	"github.com/julienschmidt/httprouter"
)

// Le temps d'écran dans les routes de lecture (ADR
// 2026-12-18-fytroz-la-page-de-l-enfant). La règle est dans le package
// parental ; ici, elle se tient.
//
// L'app de l'enfant s'arrête d'elle-même et dit pourquoi. Une app plus
// ancienne, ou un téléviseur à qui la lecture a été envoyée, n'en sait rien :
// le serveur leur retire leurs tickets.

// screenTimeLeft dit si le compte peut encore regarder ; sinon la réponse est
// déjà écrite. 423 plutôt que 403 : l'app doit distinguer « plus maintenant »
// d'un titre caché, qu'elle propose d'ajouter.
func screenTimeLeft(w http.ResponseWriter, userID int) bool {
	status, err := parental.ScreenTimeOf(userID, time.Now())
	if err != nil {
		log.Printf("screenTimeLeft: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return false
	}
	if status.Over != "" {
		writeJSONError(w, http.StatusLocked, "Le temps d'écran de ce profil est écoulé")
		return false
	}
	return true
}

// GetMyScreenTime dit au lecteur combien de temps il lui reste
// (GET /api/me/screen-time). Un compte sans règle n'a pas de fin.
func GetMyScreenTime(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, userID int) {
	status, err := parental.ScreenTimeOf(userID, time.Now())
	if err != nil {
		log.Printf("GetMyScreenTime: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	writeRemoteJSON(w, status)
}

// stopChildrenOutOfTime coupe les lectures des enfants dont le temps est
// écoulé. Une erreur ne coupe rien et se redit au tour suivant.
func stopChildrenOutOfTime() {
	over, err := parental.ChildrenOutOfTime(time.Now())
	if err != nil {
		log.Printf("stopChildrenOutOfTime: %v", err)
		return
	}
	for _, id := range over {
		// Avant la coupure : seul un enfant arrêté en pleine lecture est une
		// nouvelle, pas celui dont l'heure passe pendant qu'il dort.
		if watchingNow(id) {
			noticeChildDone(id, time.Now())
		}
		PlaybackTickets.RevokePlayback(id)
	}
}
