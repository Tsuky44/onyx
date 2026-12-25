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
	// KindTonightIdea : un film à regarder ce soir, une fois par jour.
	KindTonightIdea Kind = "tonight_idea"
)

var kinds = []Kind{KindNewRequest, KindRequestUpdate, KindTonightIdea}

// life est le temps pendant lequel le service de push garde un message pour un
// téléphone éteint. Au-delà, ce n'est plus une nouvelle : une idée pour ce soir
// lue le lendemain matin serait absurde.
func (k Kind) life() time.Duration {
	if k == KindTonightIdea {
		return 4 * time.Hour
	}
	return 24 * time.Hour
}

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

// Save enregistre l'abonnement de la session, à la place du précédent. Une
// adresse n'appartient qu'à une session : l'appareil qui se reconnecte la
// reprend à l'ancienne, sinon il recevrait tout en double.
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
	names := make([]string, len(s.Kinds))
	for i, kind := range s.Kinds {
		names[i] = string(kind)
	}
	tx, err := db.Begin()
	if err != nil {
		return fmt.Errorf("push: save: %w", err)
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validé
	if _, err := tx.Exec(`DELETE FROM push_subscriptions WHERE endpoint = ? OR session_token = ?`,
		s.Device.Endpoint, s.Session); err != nil {
		return fmt.Errorf("push: replace: %w", err)
	}
	if _, err := tx.Exec(`INSERT INTO push_subscriptions
			(session_token, user_id, endpoint, p256dh, auth, language, kinds) VALUES (?, ?, ?, ?, ?, ?, ?)`,
		s.Session, s.UserID, s.Device.Endpoint, s.Device.P256DH, s.Device.Auth, s.Language,
		strings.Join(names, ",")); err != nil {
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
	_, err := db.Exec(`DELETE FROM push_subscriptions WHERE endpoint = ?`, endpoint)
	return err
}

// Subscribers rend les appareils qui acceptent cette sorte de notification.
func Subscribers(db *sql.DB, kind Kind) ([]Subscription, error) {
	rows, err := db.Query(`SELECT session_token, user_id, endpoint, p256dh, auth, language, kinds
		FROM push_subscriptions ORDER BY user_id, session_token`)
	if err != nil {
		return nil, fmt.Errorf("push: subscribers: %w", err)
	}
	defer rows.Close()
	var out []Subscription
	for rows.Next() {
		var s Subscription
		var names string
		if err := rows.Scan(&s.Session, &s.UserID, &s.Device.Endpoint, &s.Device.P256DH, &s.Device.Auth,
			&s.Language, &names); err != nil {
			return nil, fmt.Errorf("push: scan subscriber: %w", err)
		}
		s.Kinds = KnownKinds(strings.Split(names, ","))
		if s.Wants(kind) {
			out = append(out, s)
		}
	}
	return out, rows.Err()
}
