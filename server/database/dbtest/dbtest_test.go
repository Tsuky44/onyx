package dbtest

import (
	"testing"

	"project-player/server/database"
)

func count(t *testing.T, query string) int {
	t.Helper()
	var n int
	if err := database.DB.QueryRow(query).Scan(&n); err != nil {
		t.Fatalf("%s: %v", query, err)
	}
	return n
}

// Deux tests ne se voient pas : ce que l'un écrit n'arrive pas chez l'autre.
func TestEachOpenStartsFromAnEmptyMigratedDatabase(t *testing.T) {
	for _, name := range []string{"premier", "second"} {
		t.Run(name, func(t *testing.T) {
			Open(t)
			if count(t, `SELECT COUNT(*) FROM schema_migrations`) == 0 {
				t.Fatal("la copie doit porter les migrations")
			}
			if n := count(t, `SELECT COUNT(*) FROM users`); n != 0 {
				t.Fatalf("la base doit être vide, elle a %d compte(s)", n)
			}
			if _, err := database.DB.Exec(`INSERT INTO users (username, password_hash) VALUES ('lea', 'x')`); err != nil {
				t.Fatal(err)
			}
		})
	}
}
