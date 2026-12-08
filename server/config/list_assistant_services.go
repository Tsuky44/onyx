package config

import (
	"encoding/json"
	"log"
	"strings"

	"project-player/server/listassistant"
)

// Le classement des services de l'assistant (ADR
// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services). Chaque service
// garde sa clé et son modèle : une clé ne part jamais chez un autre, et en
// régler une n'efface plus celle d'un autre service.

// ListAssistantService est un service tel que réglé. Sa forme JSON est celle
// de list_assistant_services, écrite aussi par la migration 42
// (database/migrate_list_assistant.go).
type ListAssistantService struct {
	Provider string `json:"provider"`
	Enabled  bool   `json:"enabled"`
	APIKey   string `json:"api_key,omitempty"`
	Model    string `json:"model,omitempty"`
}

// Keyless dit si ce service répond sans clé.
func (s ListAssistantService) Keyless() bool {
	provider, _ := listassistant.ParseProvider(s.Provider)
	return provider.Keyless()
}

// Usable dit si ce service peut répondre : allumé, et avec une clé et un
// modèle quand il en demande.
func (s ListAssistantService) Usable() bool {
	return s.Enabled && (s.Keyless() || (s.APIKey != "" && s.Model != ""))
}

// ListAssistantServiceUpdate change un service. Absents : ses réglages
// restent. Le rang du service est sa place dans la liste envoyée.
type ListAssistantServiceUpdate struct {
	Provider    string  `json:"provider"`
	Enabled     *bool   `json:"enabled"`
	APIKey      *string `json:"api_key"`
	ClearAPIKey bool    `json:"clear_api_key"`
	Model       *string `json:"model"`
}

// ListAssistantServiceView est un service tel que l'app le lit : la clé
// n'en sort jamais, seulement ses derniers caractères.
type ListAssistantServiceView struct {
	Provider   string `json:"provider"`
	Enabled    bool   `json:"enabled"`
	Keyless    bool   `json:"keyless"`
	APIKeySet  bool   `json:"api_key_set"`
	APIKeyHint string `json:"api_key_hint,omitempty"`
	Model      string `json:"model"`
}

func listAssistantServiceViews(services []ListAssistantService) []ListAssistantServiceView {
	out := make([]ListAssistantServiceView, 0, len(services))
	for _, s := range services {
		out = append(out, ListAssistantServiceView{
			Provider:   s.Provider,
			Enabled:    s.Enabled,
			Keyless:    s.Keyless(),
			APIKeySet:  s.APIKey != "",
			APIKeyHint: maskSecret(s.APIKey),
			Model:      s.Model,
		})
	}
	return out
}

// storedListAssistantServices lit le classement. Il rend toujours chaque
// service connu une fois : un service inconnu (retiré du serveur) tombe, un
// service absent (ajouté au serveur depuis) prend sa place à la fin, allumé.
func storedListAssistantServices() []ListAssistantService {
	var stored []ListAssistantService
	if v, ok := getStored(KeyListAssistantServices); ok {
		if err := json.Unmarshal([]byte(v), &stored); err != nil {
			// Un réglage illisible ne coupe pas l'assistant : il repart du
			// classement conseillé, et le journal le dit.
			log.Printf("config: list assistant services: %v", err)
			stored = nil
		}
	}
	return normalizeListAssistantServices(stored)
}

func normalizeListAssistantServices(stored []ListAssistantService) []ListAssistantService {
	seen := map[string]bool{}
	out := make([]ListAssistantService, 0, len(listassistant.DefaultOrder()))
	for _, s := range stored {
		if _, known := listassistant.ParseProvider(s.Provider); !known || seen[s.Provider] {
			continue
		}
		seen[s.Provider] = true
		if s.Keyless() {
			s.APIKey, s.Model = "", ""
		}
		out = append(out, s)
	}
	for _, id := range listassistant.DefaultOrder() {
		if !seen[id] {
			out = append(out, ListAssistantService{Provider: id, Enabled: true})
		}
	}
	return out
}

func checkListAssistantServices(req UpdateRequest) error {
	if req.ListAssistantServices != nil {
		seen := map[string]bool{}
		for _, u := range *req.ListAssistantServices {
			if _, ok := listassistant.ParseProvider(u.Provider); !ok || seen[u.Provider] {
				return ErrInvalidListAssistant
			}
			seen[u.Provider] = true
			if u.Model != nil && len(*u.Model) > 200 {
				return ErrInvalidListAssistant
			}
			if u.APIKey != nil && len(*u.APIKey) > 500 {
				return ErrInvalidListAssistant
			}
		}
	}
	if req.ListAssistantProvider != nil {
		if _, ok := listassistant.ParseProvider(*req.ListAssistantProvider); !ok {
			return ErrInvalidListAssistant
		}
	}
	if req.ListAssistantModel != nil && len(*req.ListAssistantModel) > 200 {
		return ErrInvalidListAssistant
	}
	return nil
}

// legacyListAssistantUpdate traduit la mise à jour d'une app d'avant le
// classement (un service, sa clé, son modèle) : ce service passe en tête, avec
// ce qu'elle a donné. nil quand elle n'en parle pas.
func legacyListAssistantUpdate(req UpdateRequest, current []ListAssistantService) *[]ListAssistantServiceUpdate {
	if req.ListAssistantProvider == nil && req.ListAssistantAPIKey == nil &&
		!req.ClearListAssistantAPIKey && req.ListAssistantModel == nil {
		return nil
	}
	provider := LegacyListAssistantProvider(current)
	if req.ListAssistantProvider != nil {
		provider = *req.ListAssistantProvider
	}
	updates := []ListAssistantServiceUpdate{{
		Provider:    provider,
		APIKey:      req.ListAssistantAPIKey,
		ClearAPIKey: req.ClearListAssistantAPIKey,
		Model:       req.ListAssistantModel,
	}}
	return &updates
}

// LegacyListAssistantProvider est le service qu'une app d'avant le classement
// montre comme « le » service : le premier prêt, sinon le premier qui a une
// clé, sinon celui sans clé.
func LegacyListAssistantProvider(services []ListAssistantService) string {
	for _, s := range services {
		if s.Usable() {
			return s.Provider
		}
	}
	for _, s := range services {
		if s.APIKey != "" {
			return s.Provider
		}
	}
	return listassistant.DefaultProvider
}

// applyListAssistantServices range les services dans l'ordre de la liste
// envoyée (ceux qu'elle ne cite pas suivent, dans leur ordre d'avant) et
// applique ce qu'elle change à chacun.
func applyListAssistantServices(req UpdateRequest) error {
	current := storedListAssistantServices()
	updates := req.ListAssistantServices
	if updates == nil {
		updates = legacyListAssistantUpdate(req, current)
	}
	if updates == nil {
		return nil
	}
	byID := map[string]ListAssistantService{}
	for _, s := range current {
		byID[s.Provider] = s
	}
	next := make([]ListAssistantService, 0, len(current))
	placed := map[string]bool{}
	for _, u := range *updates {
		s := byID[u.Provider]
		if u.Enabled != nil {
			s.Enabled = *u.Enabled
		}
		if u.ClearAPIKey {
			s.APIKey = ""
		} else if u.APIKey != nil && strings.TrimSpace(*u.APIKey) != "" {
			s.APIKey = strings.TrimSpace(*u.APIKey)
		}
		if u.Model != nil {
			s.Model = strings.TrimSpace(*u.Model)
		}
		next = append(next, s)
		placed[u.Provider] = true
	}
	for _, s := range current {
		if !placed[s.Provider] {
			next = append(next, s)
		}
	}
	data, err := json.Marshal(normalizeListAssistantServices(next))
	if err != nil {
		return err
	}
	return setStored(KeyListAssistantServices, string(data))
}
