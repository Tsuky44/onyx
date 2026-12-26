package handlers

import (
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"slices"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/notify"
	"project-player/server/push"

	"github.com/julienschmidt/httprouter"
	"golang.org/x/crypto/bcrypt"
)

// Un mot de passe oublié (ADR
// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).
//
// Un administrateur ouvre une autorisation : elle part vers les téléphones du
// compte, même déconnectés, et existe aussi en lien. La personne choisit
// elle-même son mot de passe, que l'administrateur ne voit pas.

const errResetExpired = "Ce lien a expiré ou a déjà servi. Demandez-en un autre à l’administrateur."

// routePasswordReset est suivie de « :jeton ». Le téléphone rend la route telle
// quelle à l'app (navigation/notice_opener.dart).
const routePasswordReset = "password_reset"

type resetPhone struct {
	ID     string `json:"id"`
	Name   string `json:"name"`
	Client string `json:"client"`
	// SignedOutAt est absent tant que le compte y est connecté.
	SignedOutAt *time.Time `json:"signed_out_at"`
}

type passwordResetPhones struct {
	Phones []resetPhone `json:"phones"`
}

type createPasswordResetRequest struct {
	// Phones : ceux que l'administrateur a gardés cochés. Vide : le lien seul.
	Phones []string `json:"phones"`
}

type passwordResetTicket struct {
	Token string `json:"token"`
	// ExpiresIn, en secondes.
	ExpiresIn int `json:"expires_in"`
	// Sent : combien de téléphones le message vise. Pas combien l'ont reçu :
	// ni Google ni Apple ne le disent.
	Sent int `json:"sent"`
}

type passwordResetState struct {
	Username  string `json:"username"`
	ExpiresIn int    `json:"expires_in"`
}

type passwordResetRequest struct {
	Token       string `json:"token"`
	NewPassword string `json:"new_password"`
}

func resetTokenHash(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// resetPhonesOf est vide quand l'administrateur a coupé les notifications.
func resetPhonesOf(userID int) ([]push.ResetPhone, error) {
	if !config.PushEnabled() {
		return nil, nil
	}
	return push.ResetPhones(database.DB, userID, time.Now())
}

// GetPasswordResetPhones dit quels téléphones recevraient la notification
// (GET /api/users/:id/password-reset). Un appareil partagé la montrerait à
// toute la maison : l'administrateur doit le savoir avant.
func GetPasswordResetPhones(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, userID int) {
	w.Header().Set("Content-Type", "application/json")
	target, ok := loadResetTarget(w, ps, userID)
	if !ok {
		return
	}
	phones, err := resetPhonesOf(target.ID)
	if err != nil {
		log.Printf("GetPasswordResetPhones: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	answer := passwordResetPhones{Phones: []resetPhone{}}
	for _, phone := range phones {
		answer.Phones = append(answer.Phones, resetPhone{
			ID: phone.ID(), Name: phone.Name, Client: phone.Client, SignedOutAt: phone.SignedOutAt,
		})
	}
	_ = json.NewEncoder(w).Encode(answer)
}

// CreatePasswordReset ouvre une autorisation de trente minutes, à la place de
// la précédente, et l'envoie aux téléphones choisis
// (POST /api/users/:id/password-reset).
func CreatePasswordReset(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	w.Header().Set("Content-Type", "application/json")
	target, ok := loadResetTarget(w, ps, userID)
	if !ok {
		return
	}
	var body createPasswordResetRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil && !errors.Is(err, io.EOF) {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	fail := func(err error) {
		log.Printf("CreatePasswordReset %d: %v", target.ID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
	}
	phones, err := resetPhonesOf(target.ID)
	if err != nil {
		fail(err)
		return
	}
	token, err := GenerateRandomToken()
	if err != nil {
		fail(err)
		return
	}
	if _, err := database.DB.Exec(`INSERT OR REPLACE INTO password_resets (user_id, token_hash, expires_at) VALUES (?, ?, ?)`,
		target.ID, resetTokenHash(token), time.Now().Add(push.PasswordResetLife).Unix()); err != nil {
		fail(err)
		return
	}
	log.Printf("Password reset of account %d opened by account %d", target.ID, userID)

	ticket := passwordResetTicket{Token: token, ExpiresIn: int(push.PasswordResetLife.Seconds())}
	for _, phone := range phones {
		if slices.Contains(body.Phones, phone.ID()) {
			notices.Send(phone.To, resetMessage(target.Username, token, phone.To.Language))
			ticket.Sent++
		}
	}
	_ = json.NewEncoder(w).Encode(ticket)
}

// resetMessage nomme le compte : le téléphone a pu servir à plusieurs personnes.
func resetMessage(username, token, lang string) push.Message {
	return push.Message{
		Kind:     push.KindPasswordReset,
		Category: string(notify.CategoryAccount),
		Title:    notify.Say(i18n.Key("Nouveau mot de passe pour {0}"), username).In(lang, time.UTC),
		Body:     notify.Say(i18n.Key("Touchez pour le choisir. Valable 30 minutes.")).In(lang, time.UTC),
		Thread:   "password-reset",
		Route:    routePasswordReset + ":" + token,
	}
}

// CheckPasswordReset dit à qui appartient une autorisation encore valable
// (POST /api/auth/password-reset/check). En POST : le jeton n'a pas à finir
// dans le journal d'un proxy.
func CheckPasswordReset(w http.ResponseWriter, r *http.Request, _ httprouter.Params) {
	w.Header().Set("Content-Type", "application/json")
	var body passwordResetRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	var state passwordResetState
	var expires int64
	now := time.Now().Unix()
	err := database.DB.QueryRow(`SELECT u.username, p.expires_at
			FROM password_resets p JOIN users u ON u.id = p.user_id
			WHERE p.token_hash = ? AND p.expires_at > ?`, resetTokenHash(body.Token), now).
		Scan(&state.Username, &expires)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusGone, errResetExpired)
		return
	}
	if err != nil {
		log.Printf("CheckPasswordReset: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	state.ExpiresIn = int(expires - now)
	_ = json.NewEncoder(w).Encode(state)
}

// CompletePasswordReset pose le mot de passe choisi
// (POST /api/auth/password-reset). Elle n'ouvre pas de session : l'app se
// connecte ensuite comme d'habitude, code de vérification compris.
func CompletePasswordReset(w http.ResponseWriter, r *http.Request, _ httprouter.Params) {
	w.Header().Set("Content-Type", "application/json")
	var body passwordResetRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if len(body.NewPassword) < minPasswordLength {
		writeJSONError(w, http.StatusBadRequest, errPasswordTooShort)
		return
	}
	userID, devices, err := completePasswordReset(resetTokenHash(body.Token), body.NewPassword)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusGone, errResetExpired)
		return
	}
	if err != nil {
		log.Printf("CompletePasswordReset: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	// Après la suppression, comme pour ResetUserPassword.
	forgetCachedSessionsOf(userID)
	log.Printf("Password of account %d reset by its holder", userID)

	notice := notify.Password(false, time.Now())
	notice.UserID = userID
	notices.Post(notice)
	// Leurs sessions viennent de se fermer : si quelqu'un d'autre a pris le
	// lien, ces téléphones sont les seuls à pouvoir prévenir la personne.
	if settings, err := notices.SettingsOf(userID); err != nil {
		log.Printf("CompletePasswordReset: %v", err)
	} else if config.PushEnabled() {
		for _, device := range devices {
			if device.FollowsAccount {
				notices.SendTo(device, notice, settings)
			}
		}
	}
	_, _ = w.Write([]byte(`{"status": "success"}`))
}

// completePasswordReset consomme l'autorisation et change le mot de passe d'un
// seul tenant : de deux essais simultanés, un seul passe. Rend sql.ErrNoRows
// quand elle ne vaut plus, sinon le compte et les téléphones qu'il avait.
func completePasswordReset(tokenHash, password string) (int, []push.Subscription, error) {
	var userID int
	// Lue une première fois : sans elle, n'importe qui ferait calculer un
	// bcrypt au serveur.
	if err := database.DB.QueryRow(`SELECT user_id FROM password_resets WHERE token_hash = ? AND expires_at > ?`,
		tokenHash, time.Now().Unix()).Scan(&userID); err != nil {
		return 0, nil, err
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return 0, nil, err
	}
	devices, err := push.DevicesOf(database.DB, userID)
	if err != nil {
		return 0, nil, err
	}
	tx, err := database.DB.Begin()
	if err != nil {
		return 0, nil, err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validé
	if err := tx.QueryRow(`DELETE FROM password_resets WHERE token_hash = ? AND expires_at > ? RETURNING user_id`,
		tokenHash, time.Now().Unix()).Scan(&userID); err != nil {
		return 0, nil, err
	}
	if _, err := tx.Exec(`UPDATE users SET password_hash = ? WHERE id = ?`, string(hash), userID); err != nil {
		return 0, nil, err
	}
	for _, table := range []string{"sessions", "push_signed_out"} {
		if _, err := tx.Exec(`DELETE FROM `+table+` WHERE user_id = ?`, userID); err != nil {
			return 0, nil, err
		}
	}
	return userID, devices, tx.Commit()
}
