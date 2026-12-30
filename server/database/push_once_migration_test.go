package database

import (
	"slices"
	"testing"
)

// Les téléphones déjà inscrits deux fois ne gardent que leur dernière
// inscription, sans attendre d'être rouverts.
func TestAPhoneKeepsOnlyItsLastSubscription(t *testing.T) {
	openSeedDB(t)
	db := DB
	for _, stmt := range []string{
		`INSERT INTO users (id, username, password_hash) VALUES (1, 'lea', 'x'), (2, 'paul', 'x')`,
		`INSERT INTO sessions (token, user_id) VALUES ('old', 1), ('older', 1), ('last', 1), ('tablet', 1), ('paul', 2)`,
		`INSERT INTO push_subscriptions (session_token, user_id, endpoint, p256dh, auth, updated_at) VALUES
			('older', 1, 'e1', 'phone', 'x', '2026-12-28 10:00:00'),
			('last', 1, 'e2', 'phone', 'x', '2026-12-30 19:11:00'),
			('old', 1, 'e3', 'phone', 'x', '2026-12-29 10:00:00'),
			('tablet', 1, 'e4', 'tablet', 'x', '2026-12-01 10:00:00'),
			('paul', 2, 'e5', 'phone', 'x', '2026-12-01 10:00:00')`,
	} {
		if _, err := db.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	for _, m := range migrations {
		if m.name != "one subscription per phone" {
			continue
		}
		for _, stmt := range m.stmts {
			if _, err := db.Exec(stmt); err != nil {
				t.Fatal(err)
			}
		}
	}
	rows, err := db.Query(`SELECT session_token FROM push_subscriptions ORDER BY session_token`)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var left []string
	for rows.Next() {
		var session string
		if err := rows.Scan(&session); err != nil {
			t.Fatal(err)
		}
		left = append(left, session)
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	if want := []string{"last", "paul", "tablet"}; !slices.Equal(left, want) {
		t.Errorf("il reste %v, attendu %v", left, want)
	}
}
