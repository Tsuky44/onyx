package database

import (
	"encoding/json"
	"testing"
)

// replayListAssistantMigration rejoue la migration 42 sur une base qui a les
// réglages d'avant le classement.
func replayListAssistantMigration(t *testing.T, settings map[string]string) []listAssistantServiceRow {
	t.Helper()
	openSeedDB(t)
	if _, err := DB.Exec(`DELETE FROM app_settings WHERE key LIKE 'list_assistant_%'`); err != nil {
		t.Fatal(err)
	}
	for key, value := range settings {
		if _, err := DB.Exec(`INSERT INTO app_settings (key, value) VALUES (?, ?)`, key, value); err != nil {
			t.Fatalf("insert %s: %v", key, err)
		}
	}
	if _, err := DB.Exec(`DELETE FROM schema_migrations WHERE id = 42`); err != nil {
		t.Fatal(err)
	}
	if err := applyMigrations(DB); err != nil {
		t.Fatalf("applyMigrations: %v", err)
	}
	var left int
	if err := DB.QueryRow(`SELECT COUNT(*) FROM app_settings WHERE key IN
		('list_assistant_provider', 'list_assistant_api_key', 'list_assistant_model')`).Scan(&left); err != nil || left != 0 {
		t.Fatalf("anciens réglages restés : %d, %v", left, err)
	}
	var raw string
	if err := DB.QueryRow(`SELECT value FROM app_settings WHERE key = 'list_assistant_services'`).Scan(&raw); err != nil {
		t.Fatalf("classement absent : %v", err)
	}
	var services []listAssistantServiceRow
	if err := json.Unmarshal([]byte(raw), &services); err != nil {
		t.Fatalf("classement illisible %q : %v", raw, err)
	}
	return services
}

// Le service réglé avant le classement garde sa clé et son modèle, à sa place
// dans l'ordre conseillé ; les autres arrivent allumés et sans clé.
func TestTheOldServiceKeepsItsKeyInTheRanking(t *testing.T) {
	services := replayListAssistantMigration(t, map[string]string{
		"list_assistant_provider": "gemini",
		"list_assistant_api_key":  "AIza-secret",
		"list_assistant_model":    "gemini-2.5-flash",
	})
	want := []string{"groq", "gemini", "openrouter", "pollinations"}
	if len(services) != len(want) {
		t.Fatalf("classement = %+v", services)
	}
	for i, s := range services {
		if s.Provider != want[i] || !s.Enabled {
			t.Fatalf("service %d = %+v, veut %s allumé", i, s, want[i])
		}
		if (s.Provider == "gemini") != (s.APIKey == "AIza-secret" && s.Model == "gemini-2.5-flash") {
			t.Fatalf("clé au mauvais service : %+v", s)
		}
	}
}

func TestAServerThatNeverChoseGetsTheDefaultRankingWithoutKeys(t *testing.T) {
	services := replayListAssistantMigration(t, nil)
	for _, s := range services {
		if s.APIKey != "" || s.Model != "" || !s.Enabled {
			t.Fatalf("serveur neuf : %+v", services)
		}
	}
}
