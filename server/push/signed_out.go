package push

import (
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"fmt"
	"time"
)

// Un téléphone déconnecté reste joignable pour une seule chose : proposer un
// nouveau mot de passe à qui a oublié le sien (ADR
// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).

// SignedOutLife est le temps pendant lequel on se souvient d'un téléphone
// déconnecté. L'app garde ses clés aussi longtemps
// (`SignedOutAccounts.life`).
const SignedOutLife = 90 * 24 * time.Hour

// ResetPhone est un téléphone à qui l'on peut proposer un nouveau mot de passe.
type ResetPhone struct {
	Name   string
	Client string
	// SignedOutAt est nul tant que la session est ouverte.
	SignedOutAt *time.Time
	To          Subscription
}

// ID désigne le téléphone sans livrer son adresse.
func (p ResetPhone) ID() string {
	sum := sha256.Sum256([]byte(p.To.Device.P256DH))
	return hex.EncodeToString(sum[:8])
}

// RememberSignedOut retient les téléphones des sessions qui vont se fermer
// d'elles-mêmes. where porte sur sessions, nommée s.
//
// Jamais pour un appareil révoqué ni pour une session qu'un administrateur
// ferme : il est peut-être perdu, et le message donne accès au compte.
func RememberSignedOut(db *sql.DB, now time.Time, where string, args ...any) error {
	_, err := db.Exec(`INSERT OR REPLACE INTO push_signed_out
			(p256dh, user_id, endpoint, auth, language, device_name, client, signed_out_at)
			SELECT p.p256dh, p.user_id, p.endpoint, p.auth, p.language,
			       COALESCE(s.device_name, ''), COALESCE(s.client, ''), ?
			FROM push_subscriptions p JOIN sessions s ON s.token = p.session_token
			WHERE p.password_reset = 1 AND `+where, append([]any{now.Unix()}, args...)...)
	if err != nil {
		return fmt.Errorf("push: remember signed out: %w", err)
	}
	return nil
}

// ForgetOldSignedOut oublie les téléphones déconnectés depuis trop longtemps.
func ForgetOldSignedOut(db *sql.DB, now time.Time) error {
	if _, err := db.Exec(`DELETE FROM push_signed_out WHERE signed_out_at <= ?`,
		now.Add(-SignedOutLife).Unix()); err != nil {
		return fmt.Errorf("push: forget signed out: %w", err)
	}
	return nil
}

// ResetPhones rend les téléphones du compte qui savent proposer un nouveau mot
// de passe : les connectés d'abord, puis les derniers déconnectés.
func ResetPhones(db *sql.DB, userID int, now time.Time) ([]ResetPhone, error) {
	rows, err := db.Query(`SELECT * FROM (
		SELECT COALESCE(s.device_name, ''), COALESCE(s.client, ''), 0 AS signed_out_at,
		       p.endpoint, p.p256dh, p.auth, p.language
		FROM push_subscriptions p JOIN sessions s ON s.token = p.session_token
		WHERE p.user_id = ? AND p.password_reset = 1
		UNION ALL
		SELECT device_name, client, signed_out_at, endpoint, p256dh, auth, language
		FROM push_signed_out WHERE user_id = ? AND signed_out_at > ?
		) ORDER BY signed_out_at = 0 DESC, signed_out_at DESC`,
		userID, userID, now.Add(-SignedOutLife).Unix())
	if err != nil {
		return nil, fmt.Errorf("push: reset phones: %w", err)
	}
	defer rows.Close()
	var phones []ResetPhone
	for rows.Next() {
		phone := ResetPhone{To: Subscription{UserID: userID, FollowsAccount: true}}
		var signedOut int64
		if err := rows.Scan(&phone.Name, &phone.Client, &signedOut, &phone.To.Device.Endpoint,
			&phone.To.Device.P256DH, &phone.To.Device.Auth, &phone.To.Language); err != nil {
			return nil, fmt.Errorf("push: scan reset phone: %w", err)
		}
		if signedOut > 0 {
			at := time.Unix(signedOut, 0).UTC()
			phone.SignedOutAt = &at
		}
		phones = append(phones, phone)
	}
	return phones, rows.Err()
}
