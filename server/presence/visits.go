package presence

import (
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"log"
	"time"

	"project-player/server/database"
)

// newSessionWithin : une visite qui commence si peu après l'ouverture de sa
// session est celle d'un appareil qui vient de se connecter au compte, pas
// celle d'un appareil connu qu'on rallume.
const newSessionWithin = 2 * time.Minute

// Visit est une fois où quelqu'un a eu Onyx ouvert.
type Visit struct {
	ID       int64
	UserID   int
	Username string
	Avatar   string
	Device   string
	Client   string
	Local    bool
	// NewSession : l'appareil venait de se connecter à ce compte.
	NewSession bool
	StartedAt  time.Time
	LastSeenAt time.Time
}

type visitMark struct {
	id   int64
	seen time.Time
}

// openVisit continue la visite que cette session vient de quitter, ou en ouvre
// une. L'adresse n'est pas écrite : savoir si l'appareil est à la maison
// suffit, et le reste n'a pas à survivre à la visite.
func openVisit(app App, now time.Time) (int64, time.Time, error) {
	digest := hex.EncodeToString(app.Key[:])
	var id, started int64
	err := database.DB.QueryRow(`
		SELECT id, started_at FROM app_visits
		WHERE session_digest = ? AND user_id = ? AND last_seen_at > ?
		ORDER BY last_seen_at DESC LIMIT 1`,
		digest, app.UserID, now.Add(-resumeWindow).Unix()).Scan(&id, &started)
	if err == nil {
		return id, time.Unix(started, 0), nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return 0, now, fmt.Errorf("find the last visit: %w", err)
	}
	res, err := database.DB.Exec(`
		INSERT INTO app_visits (user_id, session_digest, device_name, client, is_local, new_session, started_at, last_seen_at)
		VALUES (?, ?, ?, ?, ?,
			EXISTS (SELECT 1 FROM sessions WHERE token = ? AND CAST(strftime('%s', created_at) AS INTEGER) > ?),
			?, ?)`,
		app.UserID, digest, app.Device, app.Client, app.Local,
		digest, now.Add(-newSessionWithin).Unix(), now.Unix(), now.Unix())
	if err != nil {
		return 0, now, fmt.Errorf("insert a visit: %w", err)
	}
	id, err = res.LastInsertId()
	return id, now, err
}

// writeVisits date la dernière trace de chaque visite. Une visite que la base
// n'a pas su ouvrir porte le numéro zéro, et n'a rien à dater.
func writeVisits(marks []visitMark) {
	for _, mark := range marks {
		if mark.id == 0 {
			continue
		}
		if _, err := database.DB.Exec(`UPDATE app_visits SET last_seen_at = ? WHERE id = ?`,
			mark.seen.Unix(), mark.id); err != nil {
			log.Printf("Presence: update visit %d: %v", mark.id, err)
		}
	}
}

func purgeVisits(now time.Time) {
	if _, err := database.DB.Exec(`DELETE FROM app_visits WHERE last_seen_at < ?`,
		now.Add(-keepVisits).Unix()); err != nil {
		log.Printf("Presence: purge visits: %v", err)
	}
}

// Visits rend les visites, la plus récente d'abord. beforeID et userID à zéro
// ne filtrent rien.
func Visits(limit int, beforeID int64, userID int) ([]Visit, error) {
	rows, err := database.DB.Query(`
		SELECT v.id, v.user_id, u.username, u.avatar, v.device_name, v.client, v.is_local,
		       v.new_session, v.started_at, v.last_seen_at
		FROM app_visits v JOIN users u ON u.id = v.user_id
		WHERE (? = 0 OR v.id < ?) AND (? = 0 OR v.user_id = ?)
		ORDER BY v.id DESC LIMIT ?`, beforeID, beforeID, userID, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("list visits: %w", err)
	}
	defer rows.Close()
	visits := []Visit{}
	for rows.Next() {
		var v Visit
		var started, seen int64
		if err := rows.Scan(&v.ID, &v.UserID, &v.Username, &v.Avatar, &v.Device, &v.Client, &v.Local,
			&v.NewSession, &started, &seen); err != nil {
			return nil, fmt.Errorf("scan a visit: %w", err)
		}
		v.StartedAt, v.LastSeenAt = time.Unix(started, 0), time.Unix(seen, 0)
		visits = append(visits, v)
	}
	return visits, rows.Err()
}
