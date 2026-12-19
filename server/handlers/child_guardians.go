package handlers

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"

	"project-player/server/parental"

	"github.com/julienschmidt/httprouter"
)

// Les parents d'un profil enfant (ADR
// 2026-12-18-fytroz-parent-d-un-profil-enfant) : l'administrateur les choisit,
// et chacun ajoute à son enfant les titres que l'âge lui cache. La règle est
// dans le package parental.

type childGuardiansRequest struct {
	GuardianIDs []int `json:"guardian_ids"`
}

// SetChildGuardians choisit les parents d'un profil enfant
// (PUT /api/users/:id/guardians) ; une liste vide n'en laisse aucun.
func SetChildGuardians(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	target, ok := loadManagedTarget(w, ps, userID)
	if !ok {
		return
	}
	var req childGuardiansRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.GuardianIDs == nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if !target.IsChild() {
		writeJSONError(w, http.StatusConflict, "Ce compte n'est pas un profil enfant")
		return
	}
	if err := parental.SetGuardians(target.ID, req.GuardianIDs); err != nil {
		if errors.Is(err, parental.ErrBadGuardian) {
			writeJSONError(w, http.StatusBadRequest, "Ce compte ne peut pas être parent")
			return
		}
		log.Printf("SetChildGuardians: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	writeUser(w, target.ID)
}

// GetTitleChildren dit à un parent lesquels de ses enfants voient ce titre
// (GET /api/media/:id/children). La liste est vide pour un compte sans enfant.
func GetTitleChildren(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, userID int) {
	if mediaID, ok := ageMediaID(w, ps); ok {
		writeTitleChildren(w, userID, mediaID)
	}
}

// AddTitleForChild ajoute un film ou une série à l'enfant
// (PUT /api/media/:id/children/:child).
func AddTitleForChild(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, userID int) {
	changeTitleForChild(w, ps, userID, parental.AddTitle)
}

// HideTitleForChild cache un film ou une série à l'enfant, même s'il est de son
// âge (PUT /api/media/:id/children/:child/hidden). Une route à part plutôt
// qu'un champ de l'ajout : un serveur plus ancien ignorerait le champ, et
// ouvrirait le titre qu'on voulait cacher.
func HideTitleForChild(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, userID int) {
	changeTitleForChild(w, ps, userID, parental.HideTitle)
}

// RemoveTitleForChild efface ce choix, dans un sens comme dans l'autre : l'âge
// du titre décide de nouveau (DELETE /api/media/:id/children/:child).
func RemoveTitleForChild(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, userID int) {
	changeTitleForChild(w, ps, userID, parental.RemoveTitle)
}

func changeTitleForChild(w http.ResponseWriter, ps httprouter.Params, userID int, change func(guardianID, childID, mediaID int) error) {
	mediaID, ok := ageMediaID(w, ps)
	if !ok {
		return
	}
	childID, err := strconv.Atoi(ps.ByName("child"))
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Identifiant utilisateur invalide")
		return
	}
	if err := change(userID, childID, mediaID); err != nil {
		if errors.Is(err, parental.ErrNotGuardian) {
			writeNotGuardian(w)
			return
		}
		writeTitleAgeError(w, err)
		return
	}
	writeTitleChildren(w, userID, mediaID)
}

// writeNotGuardian répond comme pour un compte qui n'existe pas : on n'apprend
// pas ainsi lesquels sont des profils enfants.
func writeNotGuardian(w http.ResponseWriter) {
	writeJSONError(w, http.StatusNotFound, "Profil enfant introuvable")
}

func writeTitleChildren(w http.ResponseWriter, userID, mediaID int) {
	children, err := parental.ChildrenForTitle(userID, mediaID)
	if err != nil {
		writeTitleAgeError(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(children)
}
