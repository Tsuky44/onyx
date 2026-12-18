package handlers

import (
	"database/sql"
	"strings"
	"time"

	"project-player/server/database"
	"project-player/server/remotecast"
)

// Ce que la télécommande demande aux sessions et aux lectures en cours.

// sessionKeysByID rend la clé de chaque session du compte, par identifiant.
func sessionKeysByID(userID int) (map[int64]remotecast.Session, error) {
	rows, err := database.DB.Query(`SELECT rowid, token FROM sessions WHERE user_id = ?`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[int64]remotecast.Session)
	for rows.Next() {
		var id int64
		var digest string
		if err := rows.Scan(&id, &digest); err != nil {
			return nil, err
		}
		out[id] = sessionKeyFromDigest(digest)
	}
	return out, rows.Err()
}

// sessionByID rend la clé d'une session et son compte, sql.ErrNoRows si elle
// n'existe pas. À l'appelant de vérifier que ce compte est à lui.
func sessionByID(id int64) (key remotecast.Session, owner int, err error) {
	var digest string
	err = database.DB.QueryRow(
		`SELECT token, user_id FROM sessions WHERE rowid = ?`, id,
	).Scan(&digest, &owner)
	if err != nil {
		return remotecast.Session{}, 0, err
	}
	if digest == "" {
		return remotecast.Session{}, 0, sql.ErrNoRows
	}
	return sessionKeyFromDigest(digest), owner, nil
}

// platformOf retire le numéro de version d'un « Android TV 1.4.2 » : une mise à
// jour ne fait pas un autre appareil.
func platformOf(client string) string {
	if cut := strings.LastIndex(client, " "); cut > 0 && strings.ContainsAny(client[cut:], "0123456789") {
		return client[:cut]
	}
	return client
}

// playbackOf rend la lecture en cours d'une session du compte, position avancée
// jusqu'à maintenant.
func (t *playbackTracker) playbackOf(key remotecast.Session, userID int) (NowPlaying, bool) {
	now := t.now()
	t.mu.Lock()
	defer t.mu.Unlock()
	entry := t.byKey[key]
	if entry == nil || entry.UserID != userID || now.Sub(entry.UpdatedAt) > time.Duration(playbackStaleAfter) {
		return NowPlaying{}, false
	}
	return livePlayback(entry, now), true
}
