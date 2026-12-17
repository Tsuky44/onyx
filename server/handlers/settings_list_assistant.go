package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"strings"
	"time"

	"project-player/server/config"
	"project-player/server/i18n"
	"project-player/server/listassistant"

	"github.com/julienschmidt/httprouter"
)

// Le test de l'assistant de liste, calqué sur celui de la clé TMDB
// (settings_tmdb_check.go) : seul le serveur peut dire si le fournisseur lui
// répond. Il rend aussi les modèles que la clé peut appeler, lus chez le
// fournisseur : un nom de modèle ne se devine pas, il change en quelques mois.
// Le résultat n'est pas une erreur HTTP : 200, avec ok à false et le message à
// montrer.

// Les raisons d'un test de l'assistant, lues telles quelles par l'app.
const (
	assistantReasonOK          = "ok"
	assistantReasonNoKey       = "no_key"
	assistantReasonInvalidKey  = "invalid_key"
	assistantReasonQuota       = "quota"
	assistantReasonNoModel     = "no_model"
	assistantReasonUnreachable = "unreachable"
	// assistantReasonNeedsKey : un service sans clé refuse l'accès anonyme.
	assistantReasonNeedsKey = "needs_key"
	// Les causes qui ne sont ni la clé, ni le quota, ni le modèle (ADR
	// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause). Une app plus ancienne
	// les lit comme « unreachable » et montre le message, qui dit la cause.
	assistantReasonTimeout   = "timeout"
	assistantReasonDown      = "down"
	assistantReasonRejected  = "rejected"
	assistantReasonBadAnswer = "bad_answer"
)

// assistantTestTimeout : la liste des modèles puis une réponse d'un mot. 25 s
// ne suffisaient pas à un Gemini 4 qui réfléchit ; l'app attend 60 s.
const assistantTestTimeout = 50 * time.Second

type listAssistantTestRequest struct {
	// Provider, APIKey et Model sont ceux du formulaire, pas encore
	// enregistrés. Absents : ceux des réglages.
	Provider *string `json:"provider"`
	APIKey   *string `json:"api_key"`
	Model    *string `json:"model"`
}

type listAssistantTestResult struct {
	OK     bool   `json:"ok"`
	Reason string `json:"reason"`
	// Message est prêt à afficher, dans la langue de la requête.
	Message string `json:"message"`
	// Models : les modèles que la clé peut appeler. Model : celui que le test a
	// retenu, à enregistrer avec la clé.
	Models []string `json:"models"`
	Model  string   `json:"model"`
	// Detail : le code HTTP et le message du fournisseur, ou la cause réseau,
	// quand le test échoue.
	Detail string `json:"detail,omitempty"`
	// Saveable : le test a échoué, mais la clé est acceptée et le modèle
	// existe ; l'échec (lenteur, panne, quota) ne tient pas aux réglages, qui
	// peuvent s'enregistrer. Sans lui, « Enregistrer », qui teste d'abord,
	// refusait d'ajouter un service dont le modèle avait mis trop longtemps.
	Saveable bool `json:"saveable"`
}

// TestListAssistant teste un fournisseur et une clé pour l'assistant de liste
// (POST /api/settings/list-assistant/test). La clé n'est ni renvoyée ni
// journalisée.
func TestListAssistant(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	var req listAssistantTestRequest
	r.Body = http.MaxBytesReader(w, r.Body, 4<<10)
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil && !errors.Is(err, io.EOF) {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	settings := config.ListAssistantSettings()
	providerID := config.LegacyListAssistantProvider(settings.Services)
	if req.Provider != nil {
		providerID = *req.Provider
	}
	provider, ok := listassistant.ParseProvider(providerID)
	if !ok {
		writeJSONError(w, http.StatusBadRequest, "Fournisseur de l'assistant inconnu")
		return
	}
	// Chaque service a sa clé : celle d'un autre n'est jamais lue ici, et
	// aucune ne part chez un service sans clé.
	stored, _ := settings.Service(providerID)
	key, model := stored.APIKey, stored.Model
	if req.APIKey != nil && strings.TrimSpace(*req.APIKey) != "" {
		key = *req.APIKey
	}
	if provider.Keyless() {
		key, model = "", ""
	}
	if req.Model != nil && strings.TrimSpace(*req.Model) != "" {
		model = strings.TrimSpace(*req.Model)
	}

	client := listassistant.Client{HTTP: listAssistantClient, Provider: provider, Key: key}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(checkListAssistant(r.Context(), i18n.FromRequest(r), client, model))
}

func checkListAssistant(parent context.Context, lang string, client listassistant.Client, wanted string) listAssistantTestResult {
	ctx, cancel := context.WithTimeout(parent, assistantTestTimeout)
	defer cancel()

	result := listAssistantTestResult{Models: []string{}}
	// Un service sans clé n'a ni clé à vérifier ni modèle à choisir : seule
	// sa réponse se teste.
	if !client.Provider.Keyless() {
		available, err := client.Models(ctx)
		if err != nil {
			return failedListAssistantTest(lang, client.Provider, result, err)
		}
		result.Models = available
		result.Model = client.Provider.PickModel(available, wanted)
		if result.Model == "" {
			result.Reason = assistantReasonNoModel
			result.Message = i18n.T(lang, "La clé est acceptée. Choisissez un modèle dans la liste, puis testez de nouveau.")
			return result
		}
		client.Model = result.Model
	}
	// Une vraie réponse, d'un mot : la liste des modèles ne prouve ni la clé
	// (OpenRouter la rend sans elle) ni que le modèle répond à ce compte.
	// Elle compte au quota du service comme une demande, et son issue met à
	// jour son état en direct : un test réussi lève le repos d'une clé
	// refusée (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).
	if err := listAssistantUsage().CountProvider(client.Provider.ID); err != nil {
		log.Printf("TestListAssistant: %v", err)
	}
	_, err := client.Complete(ctx, []listassistant.Message{{Role: "user", Content: "Réponds par le seul mot : OK"}}, false)
	// Le délai du test compte comme un échec du service ; une page fermée
	// pendant le test, non.
	if parent.Err() == nil {
		listAssistantHealth.Record(client, err)
	}
	if err != nil {
		result = failedListAssistantTest(lang, client.Provider, result, err)
		switch listassistant.Cause(err) {
		case listassistant.CauseTimeout, listassistant.CauseDown, listassistant.CauseNetwork,
			listassistant.CauseQuota, listassistant.CauseRejected, listassistant.CauseBadAnswer:
			result.Saveable = !client.Provider.Keyless()
		}
		return result
	}
	result.OK = true
	result.Reason = assistantReasonOK
	result.Message = i18n.T(lang, "Connexion réussie : l'assistant répond.")
	return result
}

func failedListAssistantTest(lang string, provider listassistant.Provider, result listAssistantTestResult, err error) listAssistantTestResult {
	model := result.Model
	switch {
	case errors.Is(err, listassistant.ErrNeedsKey):
		result.Reason = assistantReasonNeedsKey
		result.Message = i18n.T(lang, "Ce service ne répond plus sans clé. Choisissez un service avec clé.")
	case provider.Keyless() && errors.Is(err, listassistant.ErrQuota):
		result.Reason = assistantReasonQuota
		result.Message = i18n.T(lang, "Le service répond, mais ce serveur a atteint sa limite sans clé pour l'instant. Réessayez dans une minute.")
	case errors.Is(err, listassistant.ErrNoKey):
		result.Reason = assistantReasonNoKey
		result.Message = i18n.T(lang, "Aucune clé n'est enregistrée pour ce fournisseur.")
	case errors.Is(err, listassistant.ErrInvalidKey):
		result.Reason = assistantReasonInvalidKey
		result.Message = i18n.T(lang, "Le fournisseur refuse cette clé : vérifiez-la dans votre compte chez lui.")
	case errors.Is(err, listassistant.ErrQuota):
		result.Reason = assistantReasonQuota
		result.Message = i18n.T(lang, "La clé est acceptée, mais son quota est atteint pour l'instant. Réessayez dans quelques minutes.")
	case errors.Is(err, listassistant.ErrModel):
		result.Reason = assistantReasonNoModel
		result.Model = ""
		result.Message = i18n.T(lang, "Ce modèle ne répond pas à cette clé. Choisissez-en un autre dans la liste.")
	case errors.Is(err, listassistant.ErrTimeout), errors.Is(err, context.DeadlineExceeded):
		result.Reason = assistantReasonTimeout
		result.Message = i18n.T(lang, "Le fournisseur n'a pas répondu à temps : ce modèle réfléchit sans doute trop longtemps. Choisissez un modèle plus rapide (un « flash », par exemple), ou réessayez.")
	case errors.Is(err, listassistant.ErrDown):
		result.Reason = assistantReasonDown
		result.Message = i18n.T(lang, "Le fournisseur est en panne, ou ce modèle est surchargé chez lui. Réessayez plus tard, ou choisissez un autre modèle (un « flash », par exemple).")
	case errors.Is(err, listassistant.ErrRejected):
		result.Reason = assistantReasonRejected
		result.Message = i18n.T(lang, "Le fournisseur refuse la demande de test.")
	case errors.Is(err, listassistant.ErrBadAnswer):
		result.Reason = assistantReasonBadAnswer
		result.Message = i18n.T(lang, "Le fournisseur répond, mais sa réponse est illisible.")
	default:
		// Réseau : DNS, connexion, TLS. Seul ce cas-là parle d'Internet.
		result.Reason = assistantReasonUnreachable
		result.Message = i18n.T(lang, "Le serveur ne joint pas ce fournisseur : vérifiez que le conteneur a accès à Internet, puis réessayez.")
	}
	// L'erreur ne cite pas la clé (paquet listassistant).
	log.Printf("TestListAssistant: %s (%s): %v", provider.ID, model, err)
	if detail := listassistant.Describe(err); detail != "" {
		result.Detail = detail
		result.Message = i18n.T(lang, "{0} Détail : {1}", result.Message, detail)
	}
	return result
}
