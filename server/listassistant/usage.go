package listassistant

import (
	"database/sql"
	"fmt"
	"time"
)

// Usage compte les demandes de chaque compte, jour par jour. Le quota gratuit
// d'un fournisseur est celui de la clé du serveur, donc de tout le monde : la
// limite par personne empêche un seul compte de le vider.
type Usage struct {
	db  *sql.DB
	now func() time.Time
}

// NewUsage ouvre le compteur sur la base du serveur.
func NewUsage(db *sql.DB) *Usage {
	return &Usage{db: db, now: time.Now}
}

func (u *Usage) day() string { return u.now().Format("2006-01-02") }

// Remaining dit combien de demandes il reste au compte aujourd'hui.
func (u *Usage) Remaining(userID, limit int) (int, error) {
	var used int
	err := u.db.QueryRow(`
		SELECT COALESCE((SELECT requests FROM list_assistant_usage WHERE user_id = ? AND day = ?), 0)`,
		userID, u.day()).Scan(&used)
	if err != nil {
		return 0, fmt.Errorf("read list assistant usage: %w", err)
	}
	if used >= limit {
		return 0, nil
	}
	return limit - used, nil
}

// Spend compte une demande, si le compte n'a pas atteint sa limite du jour. Le
// test et l'écriture tiennent en une instruction : deux demandes parties
// ensemble ne passent pas toutes les deux sous la limite.
func (u *Usage) Spend(userID, limit int) (bool, error) {
	if limit <= 0 {
		return false, nil
	}
	day := u.day()
	// Les jours passés ne servent plus à rien.
	if _, err := u.db.Exec(`DELETE FROM list_assistant_usage WHERE day < ?`, day); err != nil {
		return false, fmt.Errorf("prune list assistant usage: %w", err)
	}
	res, err := u.db.Exec(`
		INSERT INTO list_assistant_usage (user_id, day, requests) VALUES (?, ?, 1)
		ON CONFLICT(user_id, day) DO UPDATE SET requests = requests + 1 WHERE requests < ?`,
		userID, day, limit)
	if err != nil {
		return false, fmt.Errorf("count list assistant request: %w", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return false, fmt.Errorf("count list assistant request: %w", err)
	}
	return n > 0, nil
}

// Refund rend une demande comptée qui n'a rien donné : le fournisseur n'a pas
// répondu, ce n'est pas à la personne de le payer.
func (u *Usage) Refund(userID int) error {
	_, err := u.db.Exec(`
		UPDATE list_assistant_usage SET requests = requests - 1
		WHERE user_id = ? AND day = ? AND requests > 0`, userID, u.day())
	if err != nil {
		return fmt.Errorf("refund list assistant request: %w", err)
	}
	return nil
}
