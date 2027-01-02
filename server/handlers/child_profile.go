package handlers

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/parental"

	"github.com/julienschmidt/httprouter"
)

// Le profil enfant dans les routes (ADR 2026-12-18-fytroz-profil-enfant) : la
// règle est dans le package parental, ici ne vivent que les gardes et les deux
// réglages de l'administrateur. codeguard/child_routes_test.go oblige chaque
// route ouverte à tout compte à dire comment elle tient la limite.

const errNotForChild = "Ce n'est pas disponible sur un profil enfant"

// childLimit lit la limite du compte. Quand elle ne se lit pas, la réponse est
// une erreur et ok est faux : un catalogue entier ne s'affiche jamais par
// défaut de réponse.
func childLimit(w http.ResponseWriter, userID int) (limit parental.Limit, ok bool) {
	limit, err := parental.LimitOf(userID)
	if err != nil {
		log.Printf("childLimit: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return parental.Limit{}, false
	}
	return limit, true
}

// RequireVisibleMedia est RequireAuth pour une route qui nomme une fiche par
// :id. Un profil enfant reçoit « introuvable » pour un titre qui n'est pas de
// son âge, comme pour un titre qui n'existe pas : la réponse n'apprend rien.
func RequireVisibleMedia(next AuthenticatedHandle) httprouter.Handle {
	return RequireAuth(func(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
		// Un identifiant illisible est l'affaire du handler, qui le refuse.
		if mediaID, err := strconv.Atoi(ps.ByName("id")); err == nil && !mediaVisible(w, userID, mediaID) {
			return
		}
		next(w, r, ps, userID)
	})
}

// mediaVisible dit si le compte peut voir cette fiche ; sinon la réponse est
// déjà écrite.
func mediaVisible(w http.ResponseWriter, userID, mediaID int) bool {
	limit, ok := childLimit(w, userID)
	if !ok {
		return false
	}
	visible, err := limit.Allows(mediaID)
	if err != nil {
		log.Printf("mediaVisible: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return false
	}
	if !visible {
		writeJSONError(w, http.StatusNotFound, "Média introuvable")
	}
	return visible
}

// RefuseChild est RequireAuth pour une route qui ouvre autre chose que la
// bibliothèque filtrée : un profil enfant y est refusé.
func RefuseChild(next AuthenticatedHandle) httprouter.Handle {
	return RequireAuth(func(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
		limit, ok := childLimit(w, userID)
		if !ok {
			return
		}
		if limit.Restricted() {
			writeJSONError(w, http.StatusForbidden, errNotForChild)
			return
		}
		next(w, r, ps, userID)
	})
}

// onlyVisibleCatalogItems ne garde, pour un profil enfant, que les titres du
// serveur qu'il peut voir : une filmographie ou des titres similaires viennent
// de TMDB, qui ne connaît pas son âge. Les éléments doivent avoir reçu leur
// LocalID (attachLocalIDs).
func onlyVisibleCatalogItems(limit parental.Limit, items []models.CatalogItem) ([]models.CatalogItem, error) {
	if !limit.Restricted() {
		return items, nil
	}
	titles, err := limit.Titles()
	if err != nil {
		return nil, err
	}
	visible := make([]models.CatalogItem, 0, len(items))
	for _, item := range items {
		if item.LocalID > 0 && titles.Has(item.LocalID) {
			visible = append(visible, item)
		}
	}
	return visible, nil
}

type childModeRequest struct {
	// MaxAge est l'âge du profil enfant ; 0 rend un compte ordinaire.
	MaxAge int `json:"max_age"`
}

// SetChildMode fait d'un compte un profil enfant, change son âge ou lui rend
// ses droits (PUT /api/users/:id/child-mode).
func SetChildMode(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	target, ok := loadManagedTarget(w, ps, userID)
	if !ok {
		return
	}
	var req childModeRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if req.MaxAge != 0 && (req.MaxAge < parental.MinLimit || req.MaxAge > parental.MaxLimit) {
		writeJSONError(w, http.StatusBadRequest, "Âge invalide")
		return
	}
	// Un profil enfant n'a aucun droit : poser le mode sur un administrateur
	// pourrait laisser le serveur sans personne pour le retirer.
	if req.MaxAge != 0 && (target.IsOwner || target.Permissions.ManageUsers) {
		writeJSONError(w, http.StatusConflict, "Un administrateur ne peut pas être un profil enfant")
		return
	}

	if _, err := database.DB.Exec(`UPDATE users SET child_max_age = ? WHERE id = ?`, req.MaxAge, target.ID); err != nil {
		log.Printf("SetChildMode: update %d: %v", target.ID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	if req.MaxAge != 0 {
		// Comme pour des droits retirés (UpdateUserPermissions) : ce que le
		// compte avait mis en circulation ne lui survit pas.
		if err := revokePendingInvitations(database.DB, target.ID); err != nil {
			log.Printf("SetChildMode: revoke invitations of %d: %v", target.ID, err)
		}
		if err := revokeMediaShares(target.ID); err != nil {
			log.Printf("SetChildMode: revoke share links of %d: %v", target.ID, err)
		}
	}

	writeUser(w, target.ID)
}

// loadManagedTarget charge le compte de :id si l'appelant peut agir dessus ;
// sinon la réponse est déjà écrite.
func loadManagedTarget(w http.ResponseWriter, ps httprouter.Params, userID int) (models.User, bool) {
	target, ok := loadTarget(w, ps)
	if !ok {
		return models.User{}, false
	}
	caller, err := LoadUser(userID)
	if err != nil {
		log.Printf("loadManagedTarget: load caller %d: %v", userID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return models.User{}, false
	}
	if !mayManage(caller, target) {
		writeJSONError(w, http.StatusForbidden, errOutranked)
		return models.User{}, false
	}
	return target, true
}

// GetTitleAge rend l'âge conseillé d'un film ou d'une série
// (GET /api/media/:id/age).
func GetTitleAge(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, _ int) {
	if mediaID, ok := ageMediaID(w, ps); ok {
		writeTitleAge(w, mediaID)
	}
}

type titleAgeRequest struct {
	// ManualAge est l'âge choisi, 0 pour « tous publics » ; null rend la main
	// aux classifications de TMDB.
	ManualAge *int `json:"manual_age"`
}

// SetTitleAge choisit l'âge conseillé d'un film ou d'une série à la place de
// TMDB (PUT /api/media/:id/age).
func SetTitleAge(w http.ResponseWriter, r *http.Request, ps httprouter.Params, _ int) {
	mediaID, ok := ageMediaID(w, ps)
	if !ok {
		return
	}
	var req titleAgeRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if req.ManualAge != nil && (*req.ManualAge < 0 || *req.ManualAge > parental.MaxLimit+1) {
		writeJSONError(w, http.StatusBadRequest, "Âge invalide")
		return
	}
	if err := parental.SetManualAge(mediaID, req.ManualAge); err != nil {
		writeTitleAgeError(w, err)
		return
	}
	writeTitleAge(w, mediaID)
}

func ageMediaID(w http.ResponseWriter, ps httprouter.Params) (int, bool) {
	mediaID, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || mediaID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return 0, false
	}
	return mediaID, true
}

func writeTitleAge(w http.ResponseWriter, mediaID int) {
	age, err := parental.AgeOf(mediaID)
	if err != nil {
		writeTitleAgeError(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(age)
}

func writeTitleAgeError(w http.ResponseWriter, err error) {
	if errors.Is(err, parental.ErrNotFound) {
		writeJSONError(w, http.StatusNotFound, "Média introuvable")
		return
	}
	log.Printf("title age: %v", err)
	writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
}
