package database

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
)

// listAssistantServiceRow est la forme d'un service dans
// list_assistant_services, telle que config la lit
// (config.ListAssistantService).
type listAssistantServiceRow struct {
	Provider string `json:"provider"`
	Enabled  bool   `json:"enabled"`
	APIKey   string `json:"api_key,omitempty"`
	Model    string `json:"model,omitempty"`
}

// migrateListAssistantServices passe l'assistant d'un service réglé à un
// classement (migration 42). Le classement est celui du jour de la migration,
// recopié ici plutôt que lu dans listassistant : une migration ne change plus
// une fois publiée, même si l'ordre conseillé change ensuite. Le service
// d'avant y garde sa clé et son modèle ; un service sans clé est sauté par la
// chaîne, donc ce serveur répond comme avant tant qu'aucune autre clé n'est
// réglée.
func migrateListAssistantServices(tx *sql.Tx) error {
	read := func(key string) (string, error) {
		var v string
		err := tx.QueryRow(`SELECT value FROM app_settings WHERE key = ?`, key).Scan(&v)
		if errors.Is(err, sql.ErrNoRows) {
			return "", nil
		}
		if err != nil {
			return "", fmt.Errorf("read %s: %w", key, err)
		}
		return strings.TrimSpace(v), nil
	}
	existing, err := read("list_assistant_services")
	if err != nil {
		return err
	}
	if existing == "" {
		provider, err := read("list_assistant_provider")
		if err != nil {
			return err
		}
		key, err := read("list_assistant_api_key")
		if err != nil {
			return err
		}
		model, err := read("list_assistant_model")
		if err != nil {
			return err
		}
		var services []listAssistantServiceRow
		for _, id := range []string{"groq", "gemini", "openrouter", "pollinations"} {
			s := listAssistantServiceRow{Provider: id, Enabled: true}
			// Pollinations ne garde ni clé ni modèle (ADR
			// 2026-12-07-fytroz-l-assistant-repond-sans-cle-par-defaut).
			if id == provider && id != "pollinations" {
				s.APIKey, s.Model = key, model
			}
			services = append(services, s)
		}
		data, err := json.Marshal(services)
		if err != nil {
			return fmt.Errorf("encode list assistant services: %w", err)
		}
		if _, err := tx.Exec(`
			INSERT INTO app_settings (key, value, updated_at) VALUES ('list_assistant_services', ?, CURRENT_TIMESTAMP)
			ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = CURRENT_TIMESTAMP`, string(data)); err != nil {
			return fmt.Errorf("write list assistant services: %w", err)
		}
	}
	// La clé d'avant vit désormais dans son service : elle ne reste pas en
	// double dans la base.
	if _, err := tx.Exec(`DELETE FROM app_settings WHERE key IN
		('list_assistant_provider', 'list_assistant_api_key', 'list_assistant_model')`); err != nil {
		return fmt.Errorf("drop old list assistant settings: %w", err)
	}
	return nil
}
