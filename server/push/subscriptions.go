// Package push tient les appareils abonnés aux notifications instantanées et
// leur envoie les messages (ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone).
//
// Il ne sait pas quoi annoncer ni à qui : les handlers le décident. Le
// protocole est dans webpush.
package push

import (
	"database/sql"
	"errors"
	"fmt"
	"net/url"
	"slices"
	"strings"
	"time"

	"project-player/server/webpush"
)

// Kind est une sorte de notification, que l'appareil accepte ou non.
type Kind string

const (
	// KindNewRequest : un autre compte a demandé un média (administrateurs).
	KindNewRequest Kind = "new_request"
	// KindRequestUpdate : une demande du compte est acceptée, refusée ou
	// disponible.
	KindRequestUpdate Kind = "request_update"
	// KindTonightIdea : un film à regarder ce soir, de temps en temps.
	KindTonightIdea Kind = "tonight_idea"
	// KindPasswordReset : un administrateur propose au compte de choisir un
	// nouveau mot de passe. Personne ne s'y abonne : elle répond à une demande.
	KindPasswordReset Kind = "password_reset"
)

var kinds = []Kind{KindNewRequest, KindRequestUpdate, KindTonightIdea}

// life est le temps pendant lequel le service de push garde un message pour un
// téléphone éteint. Au-delà, ce n'est plus une nouvelle : une idée pour ce soir
// lue le lendemain matin serait absurde.
func (k Kind) life() time.Duration {
	switch k {
	case KindTonightIdea:
		return 4 * time.Hour
	case KindPasswordReset:
		return PasswordResetLife
	}
	return 24 * time.Hour
}

// PasswordResetLife est le temps qu'a la personne pour choisir son nouveau mot
// de passe. Au-delà, la notification n'ouvrirait plus rien.
const PasswordResetLife = 30 * time.Minute

// ErrForeignHost : l'adresse n'est pas celle d'un service de push connu.
var ErrForeignHost = errors.New("push: endpoint host not allowed")

// RelayHost est le relais du projet, qui remet les messages à Apple : lui seul
// a la clé de l'app iPhone (dossier relay/). La même adresse est dans
// l'Info.plist de l'app iOS.
const RelayHost = "push.tsuky.ovh"

// allowedHosts : les seules machines que le serveur appelle. L'adresse vient
// d'un compte quelconque : sans cette liste, il ferait poster le serveur sur
// n'importe quel hôte du réseau local.
var allowedHosts = []string{"fcm.googleapis.com", RelayHost}

// Subscription est un appareil abonné, au nom de la session qui l'a déclaré.
type Subscription struct {
	Session  string
	UserID   int
	Language string
	Kinds    []Kind
	Device   webpush.Subscription
	// FollowsAccount : l'appareil reçoit ce que les réglages du compte disent.
	// Faux pour une app d'avant, qui choisit ses sortes (Kinds).
	FollowsAccount bool
	// Paused : la personne a coupé cet appareil dans « Vos appareils ».
	Paused bool
	// PasswordReset : l'app sait ouvrir [KindPasswordReset], même déconnectée.
	PasswordReset bool
	// Background : le téléphone suit ce compte, mais en montre un autre.
	Background bool
	// LiveStart est l'adresse qui lance une activité en direct sur cet iPhone ;
	// vide quand il n'en veut pas. Nil à l'enregistrement : l'app n'a pas pu la
	// demander, celle d'avant reste.
	LiveStart *string
	// LiveProgress : l'app montre chaque pourcentage sans ramener une notification
	// qu'on a balayée. Une app d'avant la ramènerait à chacun.
	LiveProgress bool
	// LiveDownloads : l'app sait montrer plusieurs demandes sur une carte
	// (live_board.go).
	LiveDownloads bool
	// Phone nomme le téléphone, au hasard et pour lui seul : le même pour tous ses
	// comptes. Vide d'une app d'avant.
	Phone string
}

// Wants dit si l'appareil accepte cette sorte de notification.
func (s Subscription) Wants(kind Kind) bool { return slices.Contains(s.Kinds, kind) }

// KnownKinds garde de names les sortes que ce serveur sait envoyer. Une app
// plus récente peut en demander d'autres : elles sont ignorées.
func KnownKinds(names []string) []Kind {
	known := []Kind{}
	for _, kind := range kinds {
		if slices.Contains(names, string(kind)) {
			known = append(known, kind)
		}
	}
	return known
}

// Save enregistre l'abonnement de la session, à la place du précédent. Un
// téléphone n'en a qu'un par compte : celui qui se reconnecte reprend la place
// de son ancienne session, sinon il recevrait tout en double. Son adresse ne
// suffit pas à le reconnaître : le relais iPhone en rend une autre à chaque
// demande. Sa clé, elle, reste dans son trousseau. Du même compte seulement :
// personne ne doit pouvoir désabonner quelqu'un d'autre.
func Save(db *sql.DB, s Subscription) error {
	if err := s.Device.Check(); err != nil {
		return err
	}
	endpoint, err := url.Parse(s.Device.Endpoint)
	if err != nil {
		return fmt.Errorf("push: endpoint: %w", err)
	}
	if !slices.Contains(allowedHosts, strings.ToLower(endpoint.Host)) {
		return ErrForeignHost
	}
	if s.LiveStart != nil && *s.LiveStart != "" {
		if err := checkRelay(*s.LiveStart); err != nil {
			return err
		}
	}
	names := make([]string, len(s.Kinds))
	for i, kind := range s.Kinds {
		names[i] = string(kind)
	}
	tx, err := db.Begin()
	if err != nil {
		return fmt.Errorf("push: save: %w", err)
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validé
	// L'app rejoue son abonnement à chaque lancement : un appareil coupé le reste.
	var liveStart string
	if err := tx.QueryRow(`SELECT COALESCE(MAX(paused), 0), COALESCE(MAX(live_start), '') FROM push_subscriptions
		WHERE session_token = ?`, s.Session).Scan(&s.Paused, &liveStart); err != nil {
		return fmt.Errorf("push: read paused: %w", err)
	}
	if s.LiveStart != nil {
		liveStart = *s.LiveStart
	}
	if _, err := tx.Exec(`DELETE FROM push_subscriptions
		WHERE endpoint = ? OR session_token = ? OR (user_id = ? AND p256dh = ?)`,
		s.Device.Endpoint, s.Session, s.UserID, s.Device.P256DH); err != nil {
		return fmt.Errorf("push: replace: %w", err)
	}
	// Reconnecté : c'est le même téléphone, il n'a pas à figurer deux fois. Ses
	// clés le reconnaissent, son adresse a pu changer.
	if _, err := tx.Exec(`DELETE FROM push_signed_out WHERE p256dh = ?`, s.Device.P256DH); err != nil {
		return fmt.Errorf("push: signed in again: %w", err)
	}
	if _, err := tx.Exec(`INSERT INTO push_subscriptions
			(session_token, user_id, endpoint, p256dh, auth, language, kinds, follows_account, paused, password_reset, background, live_start, live_progress, live_downloads, phone)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		s.Session, s.UserID, s.Device.Endpoint, s.Device.P256DH, s.Device.Auth, s.Language,
		strings.Join(names, ","), s.FollowsAccount, s.Paused, s.PasswordReset, s.Background, liveStart, s.LiveProgress, s.LiveDownloads, s.Phone); err != nil {
		return fmt.Errorf("push: insert: %w", err)
	}
	return tx.Commit()
}

// Delete oublie l'abonnement de la session.
func Delete(db *sql.DB, session string) error {
	if _, err := db.Exec(`DELETE FROM push_subscriptions WHERE session_token = ?`, session); err != nil {
		return fmt.Errorf("push: delete: %w", err)
	}
	return nil
}

// forget oublie l'appareil de cette adresse. Par l'adresse et non par la
// session : l'app a pu se réabonner pendant l'envoi qui a échoué.
func forget(db *sql.DB, endpoint string) error {
	if _, err := db.Exec(`DELETE FROM push_subscriptions WHERE endpoint = ?`, endpoint); err != nil {
		return err
	}
	_, err := db.Exec(`DELETE FROM push_signed_out WHERE endpoint = ?`, endpoint)
	return err
}

const subscriptionColumns = `session_token, user_id, endpoint, p256dh, auth, language, kinds, follows_account, paused, background, live_start, live_progress, live_downloads, phone`

func subscriptions(db *sql.DB, where string, args ...any) ([]Subscription, error) {
	rows, err := db.Query(`SELECT `+subscriptionColumns+` FROM push_subscriptions `+where+` ORDER BY user_id, session_token`, args...)
	if err != nil {
		return nil, fmt.Errorf("push: subscriptions: %w", err)
	}
	defer rows.Close()
	var out []Subscription
	for rows.Next() {
		var s Subscription
		var names, liveStart string
		if err := rows.Scan(&s.Session, &s.UserID, &s.Device.Endpoint, &s.Device.P256DH, &s.Device.Auth,
			&s.Language, &names, &s.FollowsAccount, &s.Paused, &s.Background, &liveStart, &s.LiveProgress, &s.LiveDownloads, &s.Phone); err != nil {
			return nil, fmt.Errorf("push: scan subscription: %w", err)
		}
		s.Kinds, s.LiveStart = KnownKinds(strings.Split(names, ",")), &liveStart
		out = append(out, s)
	}
	return out, rows.Err()
}

// DevicesOf rend les téléphones abonnés d'un compte.
func DevicesOf(db *sql.DB, userID int) ([]Subscription, error) {
	return subscriptions(db, `WHERE user_id = ?`, userID)
}

// OthersOnPhone rend les abonnements des autres comptes de ce téléphone.
func OthersOnPhone(db *sql.DB, s Subscription) ([]Subscription, error) {
	if s.Phone == "" {
		return nil, nil
	}
	return subscriptions(db, `WHERE phone = ? AND user_id <> ?`, s.Phone, s.UserID)
}

// Of rend l'abonnement d'une session.
func Of(db *sql.DB, session string) (Subscription, bool, error) {
	found, err := subscriptions(db, `WHERE session_token = ?`, session)
	if err != nil || len(found) == 0 {
		return Subscription{}, false, err
	}
	return found[0], true, nil
}

// SetPaused coupe ou rétablit un téléphone du compte. Rend faux quand il n'y en
// a pas sous cette session.
func SetPaused(db *sql.DB, userID int, session string, paused bool) (bool, error) {
	result, err := db.Exec(`UPDATE push_subscriptions SET paused = ? WHERE user_id = ? AND session_token = ?`,
		paused, userID, session)
	if err != nil {
		return false, fmt.Errorf("push: pause: %w", err)
	}
	n, err := result.RowsAffected()
	return n > 0, err
}
