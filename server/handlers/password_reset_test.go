package handlers

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/push"

	"golang.org/x/crypto/bcrypt"
)

// Un mot de passe oublié (ADR
// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe). léa (1) a perdu
// le sien ; tom (2) administre, zoé (3) est propriétaire.

const newPassword = "un-nouveau-mot-de-passe"

func seedForgottenPassword(t *testing.T) *sentMessages {
	t.Helper()
	seedPushUser(t, false, true)
	seedMedia(t, `INSERT INTO users (id, username, password_hash, perm_manage_users) VALUES (2, 'tom', 'x', 1)`)
	seedMedia(t, `INSERT INTO users (id, username, password_hash, is_owner, perm_manage_users) VALUES (3, 'zoé', 'x', 1, 1)`)
	seedMedia(t, `UPDATE sessions SET device_name = 'iPhone de Léa', client = 'ios'`)
	return captureNotices(t)
}

func subscribeResetPhone(t *testing.T) {
	t.Helper()
	body := phone()
	body.FollowsAccount, body.PasswordReset = true, true
	if recorder := pushCall(t, savePush, http.MethodPut, body); recorder.Code != http.StatusNoContent {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func signOutLea(t *testing.T) {
	t.Helper()
	request := httptest.NewRequest(http.MethodPost, "/api/auth/logout", nil)
	request.Header.Set("Authorization", "Bearer "+pushToken)
	recorder := httptest.NewRecorder()
	Logout(recorder, request, nil)
	if recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func leaPhones(t *testing.T) []resetPhone {
	t.Helper()
	return readAnswer[passwordResetPhones](t, noticeCall(t, as(2, GetPasswordResetPhones), http.MethodGet, "1", nil)).Phones
}

func openReset(t *testing.T, phones ...string) passwordResetTicket {
	t.Helper()
	return readAnswer[passwordResetTicket](t,
		noticeCall(t, as(2, CreatePasswordReset), http.MethodPost, "1", createPasswordResetRequest{Phones: phones}))
}

func choosePassword(t *testing.T, token, password string) *httptest.ResponseRecorder {
	t.Helper()
	raw, err := json.Marshal(passwordResetRequest{Token: token, NewPassword: password})
	if err != nil {
		t.Fatal(err)
	}
	recorder := httptest.NewRecorder()
	CompletePasswordReset(recorder, httptest.NewRequest(http.MethodPost, "/api/auth/password-reset", bytes.NewReader(raw)), nil)
	return recorder
}

func passwordIs(t *testing.T, password string) bool {
	t.Helper()
	var hash string
	if err := database.DB.QueryRow(`SELECT password_hash FROM users WHERE id = 1`).Scan(&hash); err != nil {
		t.Fatal(err)
	}
	return bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) == nil
}

func count(t *testing.T, query string) (n int) {
	t.Helper()
	if err := database.DB.QueryRow(query).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

func TestASignedOutPhoneStillReceivesTheResetAndNothingElse(t *testing.T) {
	sent := seedForgottenPassword(t)
	subscribeResetPhone(t)
	if phones := leaPhones(t); len(phones) != 1 || phones[0].SignedOutAt != nil {
		t.Fatalf("connecté : %+v", phones)
	}
	signOutLea(t)

	phones := leaPhones(t)
	if len(phones) != 1 || phones[0].Name != "iPhone de Léa" || phones[0].SignedOutAt == nil {
		t.Fatalf("déconnecté : %+v", phones)
	}
	if devices, err := push.DevicesOf(database.DB, 1); err != nil || len(devices) != 0 {
		t.Errorf("un téléphone déconnecté reçoit encore les autres notifications : %v %v", devices, err)
	}

	ticket := openReset(t, phones[0].ID)
	if ticket.Sent != 1 || ticket.ExpiresIn != 30*60 || len(sent.messages) != 1 {
		t.Fatalf("%+v, %d message(s)", ticket, len(sent.messages))
	}
	message := sent.messages[0]
	if message.Kind != push.KindPasswordReset || message.Route != "password_reset:"+ticket.Token ||
		message.Title != "New password for lea" {
		t.Errorf("message : %+v", message)
	}
}

func TestOnlyTheChosenPhonesAreTold(t *testing.T) {
	sent := seedForgottenPassword(t)
	subscribeResetPhone(t)
	if ticket := openReset(t); ticket.Sent != 0 || ticket.Token == "" || len(sent.messages) != 0 {
		t.Errorf("sans téléphone choisi, il n'y a que le lien : %+v, %d message(s)", ticket, len(sent.messages))
	}
}

func TestAnAppThatCannotOpenTheResetIsNotOffered(t *testing.T) {
	seedForgottenPassword(t)
	subscribeNewApp(t)
	if phones := leaPhones(t); len(phones) != 0 {
		t.Errorf("connecté : %+v", phones)
	}
	signOutLea(t)
	if phones := leaPhones(t); len(phones) != 0 {
		t.Errorf("déconnecté : %+v", phones)
	}
}

// Un appareil révoqué est peut-être volé : le message donne accès au compte.
func TestARevokedPhoneIsForgotten(t *testing.T) {
	seedForgottenPassword(t)
	subscribeResetPhone(t)
	id := count(t, `SELECT rowid FROM sessions`)
	if ok, err := revokeDevice(int64(id), func(int) bool { return true }); err != nil || !ok {
		t.Fatal(ok, err)
	}
	if phones := leaPhones(t); len(phones) != 0 {
		t.Errorf("%+v", phones)
	}
}

func TestASignedOutPhoneIsForgottenAfterNinetyDays(t *testing.T) {
	seedForgottenPassword(t)
	subscribeResetPhone(t)
	signOutLea(t)
	seedMedia(t, `UPDATE push_signed_out SET signed_out_at = ?`, time.Now().Add(-89*24*time.Hour).Unix())
	purgeExpiredSessions()
	if phones := leaPhones(t); len(phones) != 1 {
		t.Fatalf("oublié trop tôt : %+v", phones)
	}
	seedMedia(t, `UPDATE push_signed_out SET signed_out_at = ?`, time.Now().Add(-91*24*time.Hour).Unix())
	if phones := leaPhones(t); len(phones) != 0 {
		t.Errorf("encore proposé : %+v", phones)
	}
	purgeExpiredSessions()
	if n := count(t, `SELECT COUNT(*) FROM push_signed_out`); n != 0 {
		t.Errorf("%d téléphone(s) gardé(s)", n)
	}
}

func TestASessionThatExpiresLeavesThePhoneReachable(t *testing.T) {
	seedForgottenPassword(t)
	subscribeResetPhone(t)
	seedMedia(t, `UPDATE sessions SET created_at = datetime('now', '-100 days'), last_seen_at = datetime('now', '-91 days')`)
	purgeExpiredSessions()
	if n := count(t, `SELECT COUNT(*) FROM sessions`); n != 0 {
		t.Fatalf("%d session(s)", n)
	}
	if phones := leaPhones(t); len(phones) != 1 || phones[0].SignedOutAt == nil {
		t.Errorf("%+v", phones)
	}
}

func TestSigningBackInDoesNotListThePhoneTwice(t *testing.T) {
	seedForgottenPassword(t)
	subscribeResetPhone(t)
	signOutLea(t)
	if err := storeSession(database.DB, pushToken, 1); err != nil {
		t.Fatal(err)
	}
	subscribeResetPhone(t)
	if phones := leaPhones(t); len(phones) != 1 || phones[0].SignedOutAt != nil {
		t.Errorf("%+v", phones)
	}
}

func TestAResetWorksOnceAndClosesEverySession(t *testing.T) {
	sent := seedForgottenPassword(t)
	subscribeResetPhone(t)
	ticket := openReset(t)

	raw, _ := json.Marshal(passwordResetRequest{Token: ticket.Token})
	recorder := httptest.NewRecorder()
	CheckPasswordReset(recorder, httptest.NewRequest(http.MethodPost, "/", bytes.NewReader(raw)), nil)
	if state := readAnswer[passwordResetState](t, recorder); state.Username != "lea" || state.ExpiresIn > 30*60 || state.ExpiresIn < 29*60 {
		t.Errorf("%+v", state)
	}

	if recorder := choosePassword(t, ticket.Token, "court"); recorder.Code != http.StatusBadRequest {
		t.Fatalf("mot de passe trop court : HTTP %d", recorder.Code)
	}
	if recorder := choosePassword(t, ticket.Token, newPassword); recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	if !passwordIs(t, newPassword) {
		t.Error("le mot de passe n'a pas changé")
	}
	if n := count(t, `SELECT COUNT(*) FROM sessions WHERE user_id = 1`); n != 0 {
		t.Errorf("%d session(s) ouverte(s)", n)
	}
	// Le téléphone qui vient d'être déconnecté apprend que le mot de passe a changé.
	if len(sent.messages) != 1 || sent.messages[0].Kind != "password_changed" {
		t.Errorf("messages : %+v", sent.messages)
	}
	if phones := leaPhones(t); len(phones) != 0 {
		t.Errorf("téléphones retenus : %+v", phones)
	}
	if recorder := choosePassword(t, ticket.Token, "encore-un-autre"); recorder.Code != http.StatusGone || passwordIs(t, "encore-un-autre") {
		t.Errorf("deuxième usage : HTTP %d", recorder.Code)
	}
}

func TestAResetDiesWithTimeANewOneOrANewPassword(t *testing.T) {
	seedForgottenPassword(t)

	late := openReset(t)
	seedMedia(t, `UPDATE password_resets SET expires_at = ?`, time.Now().Unix())
	if recorder := choosePassword(t, late.Token, newPassword); recorder.Code != http.StatusGone {
		t.Errorf("expirée : HTTP %d", recorder.Code)
	}

	replaced := openReset(t)
	openReset(t)
	if recorder := choosePassword(t, replaced.Token, newPassword); recorder.Code != http.StatusGone {
		t.Errorf("remplacée : HTTP %d", recorder.Code)
	}

	outdated := openReset(t)
	if err := setUserPassword(1, "choisi-autrement"); err != nil {
		t.Fatal(err)
	}
	if recorder := choosePassword(t, outdated.Token, newPassword); recorder.Code != http.StatusGone {
		t.Errorf("après un changement de mot de passe : HTTP %d", recorder.Code)
	}
}

func TestTheOwnersPasswordIsNotForAnAdministratorToReset(t *testing.T) {
	seedForgottenPassword(t)
	for name, call := range map[string]*httptest.ResponseRecorder{
		"liste": noticeCall(t, as(2, GetPasswordResetPhones), http.MethodGet, "3", nil),
		"envoi": noticeCall(t, as(2, CreatePasswordReset), http.MethodPost, "3", nil),
	} {
		if call.Code != http.StatusForbidden {
			t.Errorf("%s : HTTP %d", name, call.Code)
		}
	}
}

func TestTheResetTokenIsNeverStoredInClear(t *testing.T) {
	seedForgottenPassword(t)
	ticket := openReset(t)
	var stored string
	if err := database.DB.QueryRow(`SELECT token_hash FROM password_resets`).Scan(&stored); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(stored, ticket.Token) || len(ticket.Token) < 32 {
		t.Errorf("jeton %q, rangé %q", ticket.Token, stored)
	}
}
