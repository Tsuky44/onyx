package handlers

import (
	"context"
	"log"
	"net/http"
	"time"

	"project-player/server/config"
	"project-player/server/listassistant"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// La chaîne des services de l'assistant (ADR
// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services) : chaque demande
// part chez le mieux classé des services qui ne se reposent pas.

// listAssistantHealth retient, pour tout le serveur, quels services se
// reposent. Une variable pour que les tests partent d'un état vide.
var listAssistantHealth = listassistant.NewHealth()

// listAssistantClients rend un client par service prêt, dans l'ordre du
// classement.
func listAssistantClients(settings config.ListAssistant) []listassistant.Client {
	var clients []listassistant.Client
	for _, s := range settings.Usable() {
		provider, ok := listassistant.ParseProvider(s.Provider)
		if !ok {
			continue
		}
		clients = append(clients, listassistant.Client{HTTP: listAssistantClient, Provider: provider, Key: s.APIKey, Model: s.Model})
	}
	return clients
}

func listAssistantChain(settings config.ListAssistant) listassistant.Chain {
	usage := listAssistantUsage()
	return listassistant.Chain{
		Clients: listAssistantClients(settings),
		Health:  listAssistantHealth,
		OnAttempt: func(c listassistant.Client) {
			if err := usage.CountProvider(c.Provider.ID); err != nil {
				log.Printf("list assistant: %v", err)
			}
		},
		OnAnswer: func(c listassistant.Client) {
			if err := usage.CountAnswer(c.Provider.ID, c.Model); err != nil {
				log.Printf("list assistant: %v", err)
			}
		},
		OnFailure: logAssistantFailure,
	}
}

// askListAssistantChain passe la demande à la chaîne et rend le service qui a
// répondu, ou celui dont l'échec explique la réponse.
func askListAssistantChain(ctx context.Context, settings config.ListAssistant,
	call func(context.Context, listassistant.Client) error) (listassistant.Provider, error) {
	client, err := listAssistantChain(settings).Do(ctx, call)
	return client.Provider, err
}

// Les états d'un service, lus tels quels par l'app.
const (
	assistantStateActive   = "active"
	assistantStateReady    = "ready"
	assistantStateResting  = "resting"
	assistantStateNoKey    = "no_key"
	assistantStateDisabled = "disabled"
)

// GetListAssistantStatus dit où en est chaque service, dans l'ordre du
// classement (GET /api/settings/list-assistant/status) : celui qui répond en
// ce moment, ceux qui se reposent et jusqu'à quand, combien de demandes
// chacun a reçues aujourd'hui et combien de réponses chacun de ses modèles a
// données depuis toujours. L'app la relit pendant que la page est ouverte.
// Elle ne coûte aucune demande aux services.
func GetListAssistantStatus(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, _ int) {
	usage := listAssistantUsage()
	counts, err := usage.ProviderCounts()
	if err != nil {
		log.Printf("GetListAssistantStatus: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	totals, err := usage.ModelTotals()
	if err != nil {
		log.Printf("GetListAssistantStatus: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	writeWatchListJSON(w, http.StatusOK, listAssistantStatus(config.ListAssistantSettings(), listAssistantHealth,
		assistantUsageCounts{today: counts, totals: totals}, listAssistantHealth.Now()))
}

// assistantUsageCounts : les demandes du jour par service, et les réponses de
// chaque modèle depuis toujours.
type assistantUsageCounts struct {
	today  map[string]int
	totals map[string][]listassistant.ModelTotal
}

func listAssistantStatus(settings config.ListAssistant, health *listassistant.Health,
	counts assistantUsageCounts, now time.Time) models.ListAssistantStatus {
	status := models.ListAssistantStatus{Enabled: settings.Enabled, Services: []models.ListAssistantServiceStatus{}}
	for _, s := range settings.Services {
		provider, _ := listassistant.ParseProvider(s.Provider)
		client := listassistant.Client{Provider: provider, Key: s.APIKey, Model: s.Model}
		out := models.ListAssistantServiceStatus{
			Provider:      s.Provider,
			RequestsToday: counts.today[s.Provider],
			Models:        []models.ListAssistantModelUsage{},
		}
		for _, t := range counts.totals[s.Provider] {
			out.AnswersTotal += t.Answers
			out.Models = append(out.Models, models.ListAssistantModelUsage{Model: t.Model, Answers: t.Answers})
		}
		if used := health.LastUsed(client); !used.IsZero() {
			out.LastAnswerAt = used.UTC().Format(time.RFC3339)
		}
		if failure, at := health.LastFailure(client); failure != nil {
			out.LastError = listassistant.Cause(failure)
			out.LastErrorDetail = listassistant.Describe(failure)
			out.LastErrorAt = at.UTC().Format(time.RFC3339)
		}
		switch {
		case !s.Enabled:
			out.State = assistantStateDisabled
		case !s.Usable():
			out.State = assistantStateNoKey
		default:
			if rest, resting := health.Resting(client); resting {
				out.State = assistantStateResting
				out.Reason = rest.Reason
				out.RetryAfterSeconds = int(rest.Until.Sub(now).Round(time.Second) / time.Second)
				if out.RetryAfterSeconds < 1 {
					out.RetryAfterSeconds = 1
				}
			} else if status.Active == "" && settings.Enabled {
				out.State = assistantStateActive
				status.Active = s.Provider
			} else {
				out.State = assistantStateReady
			}
		}
		status.Services = append(status.Services, out)
	}
	return status
}
