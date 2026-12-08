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

// CountProvider compte une demande partie chez un service aujourd'hui, même
// refusée : c'est ce que son quota compte, et ce que l'administrateur lit à
// côté de lui.
func (u *Usage) CountProvider(providerID string) error {
	day := u.day()
	if _, err := u.db.Exec(`DELETE FROM list_assistant_provider_usage WHERE day < ?`, day); err != nil {
		return fmt.Errorf("prune list assistant provider usage: %w", err)
	}
	_, err := u.db.Exec(`
		INSERT INTO list_assistant_provider_usage (provider, day, requests) VALUES (?, ?, 1)
		ON CONFLICT(provider, day) DO UPDATE SET requests = requests + 1`, providerID, day)
	if err != nil {
		return fmt.Errorf("count list assistant provider request: %w", err)
	}
	return nil
}

// CountAnswer compte une réponse d'un modèle, pour son total depuis toujours.
func (u *Usage) CountAnswer(providerID, model string) error {
	_, err := u.db.Exec(`
		INSERT INTO list_assistant_model_usage (provider, model, answers) VALUES (?, ?, 1)
		ON CONFLICT(provider, model) DO UPDATE SET answers = answers + 1`, providerID, model)
	if err != nil {
		return fmt.Errorf("count list assistant answer: %w", err)
	}
	return nil
}

// ModelTotal est le total des réponses d'un modèle.
type ModelTotal struct {
	Model   string
	Answers int
}

// ModelTotals rend, par service, les réponses de chacun de ses modèles depuis
// toujours, du plus utilisé au moins utilisé.
func (u *Usage) ModelTotals() (map[string][]ModelTotal, error) {
	rows, err := u.db.Query(`SELECT provider, model, answers FROM list_assistant_model_usage
		ORDER BY provider, answers DESC, model`)
	if err != nil {
		return nil, fmt.Errorf("read list assistant model totals: %w", err)
	}
	defer rows.Close()
	totals := map[string][]ModelTotal{}
	for rows.Next() {
		var id string
		var t ModelTotal
		if err := rows.Scan(&id, &t.Model, &t.Answers); err != nil {
			return nil, fmt.Errorf("read list assistant model totals: %w", err)
		}
		totals[id] = append(totals[id], t)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("read list assistant model totals: %w", err)
	}
	return totals, nil
}

// ProviderCounts dit combien de demandes chaque service a reçues aujourd'hui.
func (u *Usage) ProviderCounts() (map[string]int, error) {
	rows, err := u.db.Query(`SELECT provider, requests FROM list_assistant_provider_usage WHERE day = ?`, u.day())
	if err != nil {
		return nil, fmt.Errorf("read list assistant provider usage: %w", err)
	}
	defer rows.Close()
	counts := map[string]int{}
	for rows.Next() {
		var id string
		var n int
		if err := rows.Scan(&id, &n); err != nil {
			return nil, fmt.Errorf("read list assistant provider usage: %w", err)
		}
		counts[id] = n
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("read list assistant provider usage: %w", err)
	}
	return counts, nil
}
