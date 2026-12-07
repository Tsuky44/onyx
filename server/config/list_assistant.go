package config

import (
	"errors"
	"sort"
	"strconv"
	"strings"

	"project-player/server/listassistant"
)

// Les réglages de l'assistant de liste (ADR
// 2026-12-07-fytroz-un-assistant-compose-une-liste). La clé du fournisseur est
// un secret comme celle de TMDB : jamais rendue en clair.
const (
	KeyListAssistantEnabled    = "list_assistant_enabled"
	KeyListAssistantProvider   = "list_assistant_provider"
	KeyListAssistantAPIKey     = "list_assistant_api_key"
	KeyListAssistantModel      = "list_assistant_model"
	KeyListAssistantAudience   = "list_assistant_audience"
	KeyListAssistantUsers      = "list_assistant_users"
	KeyListAssistantDailyLimit = "list_assistant_daily_limit"
)

// Qui peut parler à l'assistant.
const (
	ListAssistantForAll    = "all"
	ListAssistantForAdmins = "admins"
	ListAssistantForPicked = "picked"
)

// Les bornes de la limite par personne et par jour.
const (
	listAssistantDefaultLimit = 20
	listAssistantMaxLimit     = 500
	// listAssistantMaxUsers borne la liste des comptes choisis.
	listAssistantMaxUsers = 200
)

// ErrInvalidListAssistant : un réglage de l'assistant que le serveur ne
// connaît pas (fournisseur, public, limite).
var ErrInvalidListAssistant = errors.New("invalid list assistant setting")

// ListAssistant est l'état réglé de l'assistant de liste.
type ListAssistant struct {
	Enabled    bool
	Provider   string
	APIKey     string
	Model      string
	Audience   string
	Users      []int
	DailyLimit int
}

// ListAssistantSettings lit les réglages de l'assistant.
func ListAssistantSettings() ListAssistant {
	a := ListAssistant{
		Provider:   listassistant.DefaultProvider,
		Audience:   ListAssistantForAll,
		Users:      []int{},
		DailyLimit: listAssistantDefaultLimit,
	}
	if v, ok := getStored(KeyListAssistantEnabled); ok {
		a.Enabled = v == "true"
	}
	if v, ok := getStored(KeyListAssistantProvider); ok {
		if _, known := listassistant.ParseProvider(v); known {
			a.Provider = v
		}
	}
	a.APIKey, _ = getStored(KeyListAssistantAPIKey)
	a.Model, _ = getStored(KeyListAssistantModel)
	if v, ok := getStored(KeyListAssistantAudience); ok && validListAssistantAudience(v) {
		a.Audience = v
	}
	if v, ok := getStored(KeyListAssistantUsers); ok {
		for _, part := range strings.Split(v, ",") {
			if id, err := strconv.Atoi(part); err == nil && id > 0 {
				a.Users = append(a.Users, id)
			}
		}
	}
	if v, ok := getStored(KeyListAssistantDailyLimit); ok {
		if n, err := strconv.Atoi(v); err == nil && n >= 1 && n <= listAssistantMaxLimit {
			a.DailyLimit = n
		}
	}
	return a
}

// Keyless dit si le service réglé répond sans clé : il n'y a alors ni clé ni
// modèle à enregistrer.
func (a ListAssistant) Keyless() bool {
	provider, _ := listassistant.ParseProvider(a.Provider)
	return provider.Keyless()
}

// Ready dit si l'assistant peut répondre : activé, et avec une clé et un
// modèle quand le service en demande.
func (a ListAssistant) Ready() bool {
	return a.Enabled && (a.Keyless() || (a.APIKey != "" && a.Model != ""))
}

// Allows dit si ce compte peut lui parler. administers : le compte administre
// le serveur (models.User.Administers).
func (a ListAssistant) Allows(userID int, administers bool) bool {
	switch a.Audience {
	case ListAssistantForAdmins:
		return administers
	case ListAssistantForPicked:
		// Qui administre le serveur a réglé l'assistant : il ne s'en prive pas
		// en oubliant de se cocher.
		if administers {
			return true
		}
		for _, id := range a.Users {
			if id == userID {
				return true
			}
		}
		return false
	}
	return true
}

func validListAssistantAudience(v string) bool {
	return v == ListAssistantForAll || v == ListAssistantForAdmins || v == ListAssistantForPicked
}

// checkListAssistant refuse une mise à jour invalide avant toute écriture.
func checkListAssistant(req UpdateRequest) error {
	if req.ListAssistantProvider != nil {
		if _, ok := listassistant.ParseProvider(*req.ListAssistantProvider); !ok {
			return ErrInvalidListAssistant
		}
	}
	if req.ListAssistantAudience != nil && !validListAssistantAudience(*req.ListAssistantAudience) {
		return ErrInvalidListAssistant
	}
	if req.ListAssistantDailyLimit != nil &&
		(*req.ListAssistantDailyLimit < 1 || *req.ListAssistantDailyLimit > listAssistantMaxLimit) {
		return ErrInvalidListAssistant
	}
	if req.ListAssistantUsers != nil {
		if len(*req.ListAssistantUsers) > listAssistantMaxUsers {
			return ErrInvalidListAssistant
		}
		for _, id := range *req.ListAssistantUsers {
			if id <= 0 {
				return ErrInvalidListAssistant
			}
		}
	}
	if req.ListAssistantModel != nil && len(*req.ListAssistantModel) > 200 {
		return ErrInvalidListAssistant
	}
	return nil
}

// applyListAssistant enregistre les réglages de l'assistant nommés par la
// mise à jour, déjà validée.
func applyListAssistant(req UpdateRequest) error {
	if req.ListAssistantProvider != nil {
		current := ListAssistantSettings().Provider
		if err := setStored(KeyListAssistantProvider, *req.ListAssistantProvider); err != nil {
			return err
		}
		// Une clé appartient à son fournisseur : changer de fournisseur sans en
		// donner une nouvelle enverrait l'ancienne chez un tiers. Elle part,
		// avec le modèle qui n'existe que chez lui.
		if *req.ListAssistantProvider != current {
			if err := setStored(KeyListAssistantAPIKey, ""); err != nil {
				return err
			}
			if err := setStored(KeyListAssistantModel, ""); err != nil {
				return err
			}
		}
	}
	if req.ClearListAssistantAPIKey {
		if err := setStored(KeyListAssistantAPIKey, ""); err != nil {
			return err
		}
	} else if key := req.ListAssistantAPIKey; key != nil && strings.TrimSpace(*key) != "" &&
		// Un service sans clé n'en garde pas : un secret qui ne sert à rien
		// n'a pas à dormir dans la base.
		!ListAssistantSettings().Keyless() {
		if err := setStored(KeyListAssistantAPIKey, *req.ListAssistantAPIKey); err != nil {
			return err
		}
	}
	if req.ListAssistantModel != nil {
		if err := setStored(KeyListAssistantModel, *req.ListAssistantModel); err != nil {
			return err
		}
	}
	if req.ListAssistantEnabled != nil {
		if err := setStored(KeyListAssistantEnabled, strconv.FormatBool(*req.ListAssistantEnabled)); err != nil {
			return err
		}
	}
	if req.ListAssistantAudience != nil {
		if err := setStored(KeyListAssistantAudience, *req.ListAssistantAudience); err != nil {
			return err
		}
	}
	if req.ListAssistantUsers != nil {
		ids := append([]int(nil), *req.ListAssistantUsers...)
		sort.Ints(ids)
		parts := make([]string, 0, len(ids))
		for i, id := range ids {
			if i > 0 && id == ids[i-1] {
				continue
			}
			parts = append(parts, strconv.Itoa(id))
		}
		if err := setStored(KeyListAssistantUsers, strings.Join(parts, ",")); err != nil {
			return err
		}
	}
	if req.ListAssistantDailyLimit != nil {
		if err := setStored(KeyListAssistantDailyLimit, strconv.Itoa(*req.ListAssistantDailyLimit)); err != nil {
			return err
		}
	}
	return nil
}
