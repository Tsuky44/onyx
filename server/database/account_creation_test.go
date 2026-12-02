package database

import (
	"path/filepath"
	"testing"
)

// TestAnOldAccountIsDatedByItsFirstTrace : un compte né avant created_at
// prend le jour de sa plus vieille trace, et un compte sans trace reste sans
// date plutôt que d'en recevoir une inventée.
func TestAnOldAccountIsDatedByItsFirstTrace(t *testing.T) {
	db, err := InitDB(filepath.Join(t.TempDir(), "created.db"))
	if err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })

	for _, name := range []string{"lea", "tom"} {
		if _, err := db.Exec(`INSERT INTO users (username, password_hash) VALUES (?, 'x')`, name); err != nil {
			t.Fatalf("insert %s: %v", name, err)
		}
	}
	if _, err := db.Exec(`UPDATE users SET created_at = NULL`); err != nil {
		t.Fatalf("clear created_at: %v", err)
	}
	if _, err := db.Exec(`INSERT INTO playback_history (user_id, media_type, started_at, ended_at)
		SELECT id, 'movie', '2025-03-14 21:00:00', '2025-03-14 23:00:00' FROM users WHERE username = 'lea'`); err != nil {
		t.Fatalf("insert history: %v", err)
	}
	if _, err := db.Exec(`INSERT INTO sessions (token, user_id, created_at)
		SELECT 't1', id, '2025-06-01 10:00:00' FROM users WHERE username = 'lea'`); err != nil {
		t.Fatalf("insert session: %v", err)
	}

	tx, err := db.Begin()
	if err != nil {
		t.Fatalf("begin: %v", err)
	}
	if err := backfillAccountCreation(tx); err != nil {
		t.Fatalf("backfill: %v", err)
	}
	if err := tx.Commit(); err != nil {
		t.Fatalf("commit: %v", err)
	}

	created := func(name string) string {
		var raw *string
		if err := db.QueryRow(`SELECT CAST(created_at AS TEXT) FROM users WHERE username = ?`, name).Scan(&raw); err != nil {
			t.Fatalf("read %s: %v", name, err)
		}
		if raw == nil {
			return ""
		}
		return *raw
	}
	if got := created("lea"); got != "2025-03-14 00:00:00" {
		t.Errorf("lea created_at = %q, want her first play, 2025-03-14", got)
	}
	if got := created("tom"); got != "" {
		t.Errorf("tom created_at = %q, want none: he left no trace", got)
	}
}
