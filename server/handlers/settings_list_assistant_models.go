package handlers

import (
	"context"
	"net/http"
	"time"

	"project-player/server/config"
	"project-player/server/i18n"
	"project-player/server/listassistant"

	"github.com/julienschmidt/httprouter"
)

// assistantModelsTimeout : une seule lecture de la liste des modèles.
const assistantModelsTimeout = 15 * time.Second

// ListAssistantModels rend les modèles qu'un service sert à la clé
// enregistrée (GET /api/settings/list-assistant/models?provider=gemini), sans
// demande au modèle : la liste des modèles ne compte pas au quota. L'app la
// lit à l'ouverture d'un service, pour qu'on change de modèle sans relancer
// d'abord un test, qui, lui, demande une réponse : le 2026-12-17, le menu ne
// proposait que le modèle enregistré, saturé chez Google, et le test échouait
// avant de rendre la liste. La forme est celle du test, ok à faux avec la
// cause quand la liste ne se lit pas. La clé n'est ni renvoyée ni journalisée.
func ListAssistantModels(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	provider, ok := listassistant.ParseProvider(r.URL.Query().Get("provider"))
	if !ok {
		writeJSONError(w, http.StatusBadRequest, "Fournisseur de l'assistant inconnu")
		return
	}
	stored, _ := config.ListAssistantSettings().Service(provider.ID)
	result := listAssistantTestResult{Models: []string{}, Model: stored.Model}
	if !provider.Keyless() {
		ctx, cancel := context.WithTimeout(r.Context(), assistantModelsTimeout)
		defer cancel()
		client := listassistant.Client{HTTP: listAssistantClient, Provider: provider, Key: stored.APIKey}
		available, err := client.Models(ctx)
		if err != nil {
			result = failedListAssistantTest(i18n.FromRequest(r), provider, result, err)
			writeWatchListJSON(w, http.StatusOK, result)
			return
		}
		result.Models = available
	}
	result.OK, result.Reason = true, assistantReasonOK
	writeWatchListJSON(w, http.StatusOK, result)
}
