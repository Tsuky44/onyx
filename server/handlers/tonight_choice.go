package handlers

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"time"

	"project-player/server/config"
	"project-player/server/database"

	"github.com/julienschmidt/httprouter"
)

// Qui a coupé les idées du soir d'un compte (ADR
// 2026-12-28-fytroz-couper-les-idees-du-soir). Un seul interrupteur par compte,
// que la personne et l'administrateur voient tous les deux : users.tonight_off
// garde qui l'a coupé, parce que cela décide qui peut le remettre.
const (
	// tonightOffServer : coupées pour tout le serveur (config.TonightEnabled).
	// Ne s'écrit jamais dans users : chacun retrouve son choix ensuite.
	tonightOffServer = "server"
	tonightOffAdmin  = "admin"
	tonightOffSelf   = "self"
)

type tonightChoiceRequest struct {
	Enabled *bool `json:"enabled"`
}

// tonightOff dit par qui les idées du compte sont coupées ; vide quand il en a.
func tonightOff(userID int) (string, error) {
	if !config.TonightEnabled() {
		return tonightOffServer, nil
	}
	var off string
	err := database.DB.QueryRow(`SELECT tonight_off FROM users WHERE id = ?`, userID).Scan(&off)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return "", fmt.Errorf("read tonight choice of user %d: %w", userID, err)
	}
	return off, nil
}

// SetMyTonight coupe ou remet les idées du soir de son propre compte, et rend
// les idées (PUT /api/me/tonight). Ce qu'un administrateur a coupé, lui seul le
// remet.
func SetMyTonight(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	enabled, ok := readTonightChoice(w, r)
	if !ok {
		return
	}
	off := tonightOffSelf
	if enabled {
		off = ""
	}
	// La condition est dans l'écriture : un administrateur qui coupe au même
	// instant ne se fait pas écraser.
	result, err := database.DB.Exec(`UPDATE users SET tonight_off = ? WHERE id = ? AND tonight_off <> ?`,
		off, userID, tonightOffAdmin)
	var changed int64
	if err == nil {
		changed, err = result.RowsAffected()
	}
	if err != nil {
		log.Printf("SetMyTonight: update %d: %v", userID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	if changed == 0 {
		writeJSONError(w, http.StatusForbidden, "Un administrateur a désactivé les idées du soir de votre compte")
		return
	}
	writeTonight(w, r, userID, time.Now())
}

// SetUserTonight coupe ou remet les idées du soir d'un compte, et rend sa fiche
// (PUT /api/users/:id/tonight).
func SetUserTonight(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	target, ok := loadManagedTarget(w, ps, userID)
	if !ok {
		return
	}
	enabled, ok := readTonightChoice(w, r)
	if !ok {
		return
	}
	off := tonightOffAdmin
	if target.ID == userID {
		// Son propre compte : c'est son choix, pas celui d'un administrateur.
		off = tonightOffSelf
	}
	if enabled {
		off = ""
	}
	if _, err := database.DB.Exec(`UPDATE users SET tonight_off = ? WHERE id = ?`, off, target.ID); err != nil {
		log.Printf("SetUserTonight: update %d: %v", target.ID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	writeUser(w, target.ID)
}

// readTonightChoice lit {"enabled": bool} ; sinon la réponse est déjà écrite.
func readTonightChoice(w http.ResponseWriter, r *http.Request) (enabled, ok bool) {
	var req tonightChoiceRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&req); err != nil || req.Enabled == nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return false, false
	}
	return *req.Enabled, true
}
