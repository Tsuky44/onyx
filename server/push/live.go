package push

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"time"

	"project-player/server/webpush"
)

// Les activités en direct de l'iPhone : l'écran verrouillé et la Dynamic
// Island pendant un téléchargement. L'app en lance une et confie son adresse ;
// le serveur la fait avancer par le relais.

// LiveState est ce qui part, en clair. Jamais un titre : le relais et Apple le
// liraient. Le titre et l'affiche sont restés sur le téléphone.
type LiveState struct {
	// Event : "update", ou "end" quand il n'y a plus rien à suivre.
	Event string `json:"event"`
	// Progress va de 0 à 100.
	Progress int `json:"progress"`
	// Step : download, stalled, import, ready, failed.
	Step string `json:"step"`
	// ETA est l'arrivée prévue, en secondes Unix.
	ETA *int64 `json:"eta"`

	// La suite est à la carte commune (live_board.go).

	// Items : chaque demande. More : celles qui n'y tiennent pas.
	Items []LiveItem `json:"items,omitempty"`
	More  int        `json:"more,omitempty"`
	// Alert fait sonner le téléphone : "ready" ou "failed".
	Alert string `json:"alert,omitempty"`
}

// liveLife : iOS arrête lui-même une activité au bout de huit heures.
const liveLife = 8 * time.Hour

// SaveLive retient l'adresse d'une activité de la session, pour ce fil.
func SaveLive(db *sql.DB, session string, userID int, thread, endpoint string, now time.Time) error {
	if err := checkRelay(endpoint); err != nil {
		return err
	}
	if _, err := db.Exec(`DELETE FROM push_live_activities WHERE created_at < ? OR (session_token = ? AND thread = ?)`,
		now.Add(-liveLife).Unix(), session, thread); err != nil {
		return fmt.Errorf("push: replace live: %w", err)
	}
	if _, err := db.Exec(`INSERT OR REPLACE INTO push_live_activities (endpoint, session_token, user_id, thread, created_at)
		VALUES (?, ?, ?, ?, ?)`, endpoint, session, userID, thread, now.Unix()); err != nil {
		return fmt.Errorf("push: save live: %w", err)
	}
	// Une carte lancée par l'app compte aussi : le serveur n'en lance pas une
	// seconde, même après qu'on l'a balayée.
	if _, err := db.Exec(`INSERT OR IGNORE INTO push_live_starts (session_token, user_id, thread, code_hash, started_at)
		VALUES (?, ?, ?, NULL, ?)`, session, userID, thread, now.Unix()); err != nil {
		return fmt.Errorf("push: note live: %w", err)
	}
	return nil
}

// SendLive fait avancer les activités qui suivent ce fil. Les envois sont
// directs, sans file ni nouvel essai : le pourcentage suivant remplace celui
// qui s'est perdu.
//
// urgent : à montrer tout de suite. Apple compte ces envois-là et freine qui en
// abuse ; un simple pourcentage passe donc sans, le téléphone faisant avancer la
// barre seul d'ici là.
func (s *Sender) SendLive(ctx context.Context, userID int, thread string, state LiveState, urgent bool) error {
	if state.Event == "end" {
		// Une nouvelle demande du même titre aura droit à sa carte.
		defer func() {
			if _, err := s.db().Exec(`DELETE FROM push_live_starts WHERE user_id = ? AND thread = ?`, userID, thread); err != nil {
				log.Printf("push: fin d'une activité en direct non notée: %v", err)
			}
		}()
	}
	rows, err := s.db().Query(`SELECT endpoint FROM push_live_activities WHERE user_id = ? AND thread = ?`, userID, thread)
	if err != nil {
		return fmt.Errorf("push: live of user %d: %w", userID, err)
	}
	var endpoints []string
	for rows.Next() {
		var endpoint string
		if err := rows.Scan(&endpoint); err != nil {
			rows.Close()
			return fmt.Errorf("push: scan live: %w", err)
		}
		endpoints = append(endpoints, endpoint)
	}
	rows.Close()
	if err := rows.Err(); err != nil || len(endpoints) == 0 {
		return err
	}
	key, err := s.key()
	if err != nil {
		return err
	}
	body, err := json.Marshal(state)
	if err != nil {
		return fmt.Errorf("push: encode live: %w", err)
	}
	for _, endpoint := range endpoints {
		err := key.SendOpen(ctx, s.client, endpoint, body, time.Hour, urgent)
		if errors.Is(err, webpush.ErrGone) || (err == nil && state.Event == "end") {
			if _, err := s.db().Exec(`DELETE FROM push_live_activities WHERE endpoint = ?`, endpoint); err != nil {
				return fmt.Errorf("push: forget live: %w", err)
			}
			continue
		}
		if err != nil && ctx.Err() == nil {
			log.Printf("push: activité en direct non mise à jour: %v", err)
		}
	}
	return nil
}
