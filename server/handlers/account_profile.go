package handlers

import (
	"database/sql"
	"encoding/json"
	"log"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"project-player/server/database"
	"project-player/server/i18n"

	"github.com/julienschmidt/httprouter"
	"golang.org/x/crypto/bcrypt"
)

// Ce que « Mon compte » change de son propre profil, à côté de l'image
// (avatars.go) : son nom et le code qui le protège dans « Qui regarde ? ».
// Voir l'ADR 2026-12-02-tsuky-mon-compte-et-son-profil.

// maxUsernameRunes borne un nom choisi après coup : il s'affiche sous une
// pastille de « Qui regarde ? » et dans la barre latérale, pas dans un
// paragraphe.
const maxUsernameRunes = 32

// profilePinPattern : quatre chiffres, ce qu'une télécommande tape sans
// clavier.
var profilePinPattern = regexp.MustCompile(`^[0-9]{4}$`)

// profilePinLimiter compte les mauvais codes par compte, toutes adresses
// confondues : dix mille codes possibles, il ne faut pas qu'on les essaie
// tous depuis le canapé.
var profilePinLimiter = newRateLimiter(5, 30*time.Second)

// RenameRequest est le corps de PUT /api/me/username.
type RenameRequest struct {
	Username string `json:"username"`
}

// validNewUsername dit ce qui ne va pas dans un nom choisi, ou "" s'il
// convient. Les caractères de contrôle sont refusés : le nom est rendu tel
// quel à toutes les apps et sert d'identifiant de connexion.
func validNewUsername(name string) string {
	if name == "" {
		return i18n.Key("Le nom d’utilisateur ne peut pas être vide")
	}
	if utf8.RuneCountInString(name) > maxUsernameRunes {
		return i18n.Key("Ce nom est trop long : 32 caractères au plus")
	}
	for _, r := range name {
		if unicode.IsControl(r) {
			return i18n.Key("Ce nom contient un caractère invalide")
		}
	}
	return ""
}

// RenameMe change le nom du compte. C'est aussi l'identifiant de connexion :
// le nom suivant se tape au prochain login, et les sessions ouvertes restent
// valides — elles tiennent à l'id, pas au nom.
func RenameMe(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	r.Body = http.MaxBytesReader(w, r.Body, 4<<10)
	var req RenameRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	name := strings.TrimSpace(req.Username)
	if problem := validNewUsername(name); problem != "" {
		writeJSONError(w, http.StatusBadRequest, problem)
		return
	}
	taken, err := usernameTakenByOther(database.DB, name, userID)
	if err != nil {
		log.Printf("RenameMe: lookup: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	if taken {
		writeJSONError(w, http.StatusConflict, "Ce nom d’utilisateur est déjà pris")
		return
	}
	if err := renameUser(database.DB, userID, name); err != nil {
		if strings.Contains(err.Error(), "UNIQUE constraint failed") {
			writeJSONError(w, http.StatusConflict, "Ce nom d’utilisateur est déjà pris")
			return
		}
		log.Printf("RenameMe: update: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	writeUser(w, userID)
}

// ProfilePinRequest est le corps de PUT /api/me/profile-pin et de POST
// /api/me/profile-pin/verify. Un code vide retire le verrou.
type ProfilePinRequest struct {
	Pin string `json:"pin"`
}

// SetProfilePin pose, change ou retire le code du profil. Seule la session du
// compte le fait : qui l'a ouverte a déjà passé le code, ou son mot de passe.
func SetProfilePin(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<10)
	var req ProfilePinRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	stored := ""
	if req.Pin != "" {
		if !profilePinPattern.MatchString(req.Pin) {
			writeJSONError(w, http.StatusBadRequest, "Le code tient en 4 chiffres")
			return
		}
		hash, err := bcrypt.GenerateFromPassword([]byte(req.Pin), bcrypt.DefaultCost)
		if err != nil {
			log.Printf("SetProfilePin: hash: %v", err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
			return
		}
		stored = string(hash)
	}
	if _, err := database.DB.Exec(`UPDATE users SET profile_pin = ? WHERE id = ?`, stored, userID); err != nil {
		log.Printf("SetProfilePin: update: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	writeUser(w, userID)
}

// VerifyProfilePin dit si le code ouvre ce profil : 204 oui, 403 non, 429
// après trop d'essais. Un profil sans code s'ouvre toujours.
func VerifyProfilePin(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<10)
	var req ProfilePinRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	key := strconv.Itoa(userID)
	if profilePinLimiter.exhausted(key) {
		w.Header().Set("Retry-After", "30")
		writeJSONError(w, http.StatusTooManyRequests, "Trop de tentatives, réessaie dans un moment")
		return
	}
	var hash string
	err := database.DB.QueryRow(`SELECT profile_pin FROM users WHERE id = ?`, userID).Scan(&hash)
	if err == sql.ErrNoRows {
		writeJSONError(w, http.StatusUnauthorized, "Session invalide ou expirée")
		return
	}
	if err != nil {
		log.Printf("VerifyProfilePin: load: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	if hash != "" && bcrypt.CompareHashAndPassword([]byte(hash), []byte(req.Pin)) != nil {
		profilePinLimiter.allow(key)
		writeJSONError(w, http.StatusForbidden, "Code incorrect")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
