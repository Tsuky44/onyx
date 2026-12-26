package database

import (
	"database/sql"
	"encoding/json"
	"strings"
	"testing"

	_ "modernc.org/sqlite"
)

// Un groupe réglé avec la 1.3.15 (un niveau et des exceptions) garde ce qu'il
// recevait sur le téléphone ou l'ordinateur.
func TestNotificationLevelsBecomeChoices(t *testing.T) {
	db, err := sql.Open("sqlite", ":memory:")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	db.SetMaxOpenConns(1)
	exec := func(stmts ...string) {
		t.Helper()
		for _, stmt := range stmts {
			if _, err := db.Exec(stmt); err != nil {
				t.Fatalf("%s : %v", firstLine(stmt), err)
			}
		}
	}
	step := func(name string) migration {
		for _, m := range migrations {
			if m.name == name {
				return m
			}
		}
		t.Fatalf("migration %q introuvable", name)
		return migration{}
	}
	exec(`CREATE TABLE users (id INTEGER PRIMARY KEY)`)
	for _, stmt := range step("notification groups and inbox").stmts {
		if strings.Contains(stmt, "notification_groups") {
			exec(stmt)
		}
	}
	exec(`INSERT INTO notification_groups (id, name, level, overrides) VALUES
		(2, 'Discrets', 1, '{"tonight_idea":{"phone":true,"desktop":false,"bell":true}}'),
		(3, 'Tout', 3, '{"new_login":{"phone":false,"desktop":false,"bell":true}}')`)
	exec(step("notification groups choose kinds").stmts...)

	for id, want := range map[int]map[string]bool{
		1: {"request_ready": true, "request_approved": true, "tonight_idea": false},
		2: {"request_ready": true, "request_approved": false, "tonight_idea": true},
		3: {"request_ready": true, "tonight_idea": true, "new_login": false},
	} {
		var raw string
		if err := db.QueryRow(`SELECT kinds FROM notification_groups WHERE id = ?`, id).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		got := map[string]bool{}
		if err := json.Unmarshal([]byte(raw), &got); err != nil {
			t.Fatalf("%s : %v", raw, err)
		}
		if len(got) != 36 {
			t.Errorf("groupe %d : %d sortes", id, len(got))
		}
		for kind, on := range want {
			if got[kind] != on {
				t.Errorf("groupe %d, %s : %v, attendu %v", id, kind, got[kind], on)
			}
		}
	}
}
