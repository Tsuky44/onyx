package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"project-player/server/config"
	"project-player/server/listassistant"
	"project-player/server/models"
)

// La vraie cause de chaque échec, jusqu'à l'app (ADR
// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause).

// rankGeminiThenPollinations règle le classement vu le 2026-12-17 : Gemini
// en principal, Pollinations en relais, les autres éteints.
func rankGeminiThenPollinations(t *testing.T) {
	t.Helper()
	on, off, key, model := true, false, assistantSecretKey, "gemini-4-hydrogen"
	if _, err := config.ApplyUpdate(config.UpdateRequest{
		ListAssistantEnabled: &on,
		ListAssistantServices: &[]config.ListAssistantServiceUpdate{
			{Provider: "gemini", APIKey: &key, Model: &model},
			{Provider: "pollinations", Enabled: &on},
			{Provider: "groq", Enabled: &off},
			{Provider: "openrouter", Enabled: &off},
		},
	}); err != nil {
		t.Fatalf("classement : %v", err)
	}
}

// Gemini trop lent puis Pollinations qui refuse la demande disaient « Le
// modèle de l'assistant n'est plus disponible ». La réponse nomme maintenant
// chaque service et sa cause, et l'état de chacun la garde.
func TestTheChatNamesEachServiceAndItsRealCause(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	rankGeminiThenPollinations(t)
	world.provider = func(path, _ string) (int, string) {
		if path == "/openai" {
			return http.StatusBadRequest, `{"error":"Bad Request","details":{"model":"openai-fast"}}`
		}
		return http.StatusGatewayTimeout, `{"error":{"code":504,"message":"Deadline expired"}}`
	}

	rec := askAssistant(t, alice, list.ID, askMarvel)
	body := rec.Body.String()
	if rec.Code != statusDependencyFailed {
		t.Fatalf("HTTP %d %s", rec.Code, body)
	}
	for _, want := range []string{"Google Gemini : pas de réponse dans le délai (HTTP 504", "Pollinations : demande refusée (HTTP 400 · Bad Request)", "Réessayez dans un instant"} {
		if !strings.Contains(body, want) {
			t.Fatalf("réponse = %s, veut %q", body, want)
		}
	}
	if strings.Contains(body, "modèle") || strings.Contains(body, "Internet") {
		t.Fatalf("réponse = %s : ni le modèle ni le réseau ne sont en cause", body)
	}

	status := assistantStatus(t)
	gemini, pollinations := status.Services[0], status.Services[1]
	if gemini.State != assistantStateResting || gemini.Reason != listassistant.RestTimeout ||
		gemini.LastError != listassistant.CauseTimeout || !strings.Contains(gemini.LastErrorDetail, "HTTP 504") || gemini.LastErrorAt == "" {
		t.Fatalf("Gemini = %+v", gemini)
	}
	if pollinations.State == assistantStateResting || pollinations.LastError != listassistant.CauseRejected {
		t.Fatalf("Pollinations n'est pas « Modèle refusé » : %+v", pollinations)
	}
}

// Une clé refusée ou un modèle retiré demandent un administrateur : la
// réponse le dit, avec le code et le message du fournisseur.
func TestTheChatSaysWhenAnAdministratorMustAct(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	rankGeminiThenPollinations(t)
	off := false
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantServices: &[]config.ListAssistantServiceUpdate{
		{Provider: "gemini"}, {Provider: "pollinations", Enabled: &off},
	}}); err != nil {
		t.Fatal(err)
	}
	world.provider = func(string, string) (int, string) {
		return http.StatusNotFound, `[{"error":{"code":404,"message":"models/gemini-4-hydrogen is not found","status":"NOT_FOUND"}}]`
	}
	rec := askAssistant(t, alice, list.ID, askMarvel)
	body := rec.Body.String()
	if rec.Code != statusDependencyFailed || !strings.Contains(body, "modèle « gemini-4-hydrogen » inconnu ou retiré (HTTP 404") ||
		!strings.Contains(body, "Un administrateur doit revoir") {
		t.Fatalf("HTTP %d %s", rec.Code, body)
	}
}

// Le test d'un service dit la vraie cause, avec le détail du fournisseur. Un
// échec qui ne tient pas aux réglages (lenteur, panne, réponse illisible)
// laisse enregistrer la clé : c'est ce qui empêchait d'ajouter Gemini.
func TestTheServiceTestSaysTheRealCauseAndWhatCanBeSaved(t *testing.T) {
	world := setupAssistant(t)
	geminiModels := `{"data":[{"id":"models/gemini-4-hydrogen"},{"id":"models/gemini-3.8-flash"}]}`
	for _, c := range []struct {
		name     string
		status   int
		body     string
		reason   string
		saveable bool
		detail   string
	}{
		{"délai", http.StatusGatewayTimeout, `{"error":{"code":504,"message":"Deadline expired"}}`, assistantReasonTimeout, true, "HTTP 504 · Deadline expired"},
		{"panne", http.StatusServiceUnavailable, `{"error":{"code":503,"message":"The model is overloaded."}}`, assistantReasonDown, true, "HTTP 503"},
		{"200 illisible", http.StatusOK, `<html>proxy</html>`, assistantReasonBadAnswer, true, "HTTP 200"},
		{"modèle inconnu", http.StatusNotFound, `[{"error":{"code":404,"message":"models/gemini-4-hydrogen is not found"}}]`, assistantReasonNoModel, false, "HTTP 404"},
		{"quota", http.StatusTooManyRequests, `[{"error":{"code":429,"message":"Resource has been exhausted"}}]`, assistantReasonQuota, true, "Resource has been exhausted"},
	} {
		world.provider = func(path, _ string) (int, string) {
			if strings.HasSuffix(path, "/models") {
				return 200, geminiModels
			}
			return c.status, c.body
		}
		result := runAssistantTest(t, `{"provider":"gemini","api_key":"`+assistantSecretKey+`","model":"gemini-4-hydrogen"}`)
		if result.OK || result.Reason != c.reason || result.Saveable != c.saveable ||
			!strings.Contains(result.Detail, c.detail) || !strings.Contains(result.Message, "Détail : "+result.Detail) {
			t.Fatalf("%s : %+v", c.name, result)
		}
		if c.reason != assistantReasonUnreachable && strings.Contains(result.Message, "Internet") {
			t.Fatalf("%s : %q parle d'Internet", c.name, result.Message)
		}
		// Chaque cas laisse Gemini au repos : le suivant repart à neuf.
		world.wait(listassistant.AttemptTimeout * 100)
	}

	// Seul un vrai échec réseau parle d'Internet.
	world.provider = func(string, string) (int, string) { return 0, "" }
	result := runAssistantTest(t, `{"provider":"gemini","api_key":"`+assistantSecretKey+`"}`)
	if result.Reason != assistantReasonUnreachable || !strings.Contains(result.Message, "Internet") ||
		!strings.Contains(result.Detail, "no route to host") || result.Saveable {
		t.Fatalf("réseau : %+v", result)
	}
}

// La liste des modèles se lit sans demande au modèle : changer un modèle
// saturé ne coûte rien au quota et ne dépend pas de sa réponse.
func TestTheModelListIsReadWithoutAskingTheModel(t *testing.T) {
	world := setupAssistant(t)
	rankGeminiThenPollinations(t)
	world.provider = func(path, _ string) (int, string) {
		if strings.HasSuffix(path, "/models") {
			return 200, `{"data":[{"id":"models/gemini-4-hydrogen"},{"id":"models/gemini-3.8-flash"}]}`
		}
		t.Errorf("demande au modèle : %s", path)
		return http.StatusServiceUnavailable, `{}`
	}
	rec := httptest.NewRecorder()
	ListAssistantModels(rec, httptest.NewRequest(http.MethodGet, "/api/settings/list-assistant/models?provider=gemini", nil), nil, 1)
	var result listAssistantTestResult
	if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil || rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), assistantSecretKey) {
		t.Fatalf("la réponse cite la clé : %s", rec.Body.String())
	}
	if !result.OK || len(result.Models) != 2 || result.Model != "gemini-4-hydrogen" || len(world.sent()) != 1 {
		t.Fatalf("modèles = %+v, %d requêtes", result, len(world.sent()))
	}

	world.provider = func(string, string) (int, string) {
		return http.StatusBadRequest, `{"error":{"message":"API key not valid"}}`
	}
	rec = httptest.NewRecorder()
	ListAssistantModels(rec, httptest.NewRequest(http.MethodGet, "/api/settings/list-assistant/models?provider=gemini", nil), nil, 1)
	if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil || result.OK || result.Reason != assistantReasonInvalidKey {
		t.Fatalf("clé refusée = %s", rec.Body.String())
	}
}
