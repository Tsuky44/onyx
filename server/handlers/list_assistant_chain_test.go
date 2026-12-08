package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/config"
	"project-player/server/models"
)

// La chaîne des services (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).

// rankAssistant règle Groq puis Gemini, chacun avec sa clé, devant les autres.
func rankAssistant(t *testing.T) {
	t.Helper()
	on, key, groqModel, geminiModel := true, assistantSecretKey, "openai/gpt-oss-120b", "gemini-2.5-flash"
	if _, err := config.ApplyUpdate(config.UpdateRequest{
		ListAssistantEnabled: &on,
		ListAssistantServices: &[]config.ListAssistantServiceUpdate{
			{Provider: "groq", APIKey: &key, Model: &groqModel},
			{Provider: "gemini", APIKey: &key, Model: &geminiModel},
		},
	}); err != nil {
		t.Fatalf("classement : %v", err)
	}
}

func assistantStatus(t *testing.T) models.ListAssistantStatus {
	t.Helper()
	rec := httptest.NewRecorder()
	GetListAssistantStatus(rec, httptest.NewRequest(http.MethodGet, "/api/settings/list-assistant/status", nil), nil, 1)
	if rec.Code != http.StatusOK {
		t.Fatalf("état : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), assistantSecretKey) {
		t.Fatalf("l'état cite une clé : %s", rec.Body.String())
	}
	var status models.ListAssistantStatus
	if err := json.NewDecoder(rec.Body).Decode(&status); err != nil {
		t.Fatal(err)
	}
	return status
}

func (w *assistantWorld) hostsSince(n int) []string {
	w.mu.Lock()
	defer w.mu.Unlock()
	return append([]string(nil), w.hosts[n:]...)
}

func TestTheAssistantFallsBackWhenTheBestIsAtItsQuotaThenReturnsToIt(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	rankAssistant(t)

	groqFull := true
	world.retryAfter = "600"
	world.provider = func(path, _ string) (int, string) {
		if strings.HasPrefix(path, "/openai/v1/") && groqFull {
			return http.StatusTooManyRequests, `{"error":"rate limit"}`
		}
		return 200, assistantCompletion(marvelDraft)
	}

	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("relais : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if hosts := world.hostsSince(0); len(hosts) != 2 || hosts[0] != "api.groq.com" || hosts[1] != "generativelanguage.googleapis.com" {
		t.Fatalf("Groq au quota, puis Gemini : %v", hosts)
	}
	status := assistantStatus(t)
	if status.Active != "gemini" || status.Services[0].State != assistantStateResting ||
		status.Services[0].Reason != "quota" || status.Services[0].RetryAfterSeconds != 600 ||
		status.Services[0].RequestsToday != 1 || status.Services[1].RequestsToday != 1 {
		t.Fatalf("état après le relais = %+v", status)
	}

	// Groq se repose : il n'est pas rappelé, Gemini répond seul.
	before := len(world.sent())
	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("pendant le repos : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if hosts := world.hostsSince(before); len(hosts) != 1 || hosts[0] != "generativelanguage.googleapis.com" {
		t.Fatalf("pendant le repos de Groq : %v", hosts)
	}

	// Son quota se libère : la demande suivante repart chez lui.
	groqFull = false
	world.wait(601 * time.Second)
	before = len(world.sent())
	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("après le repos : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if hosts := world.hostsSince(before); len(hosts) != 1 || hosts[0] != "api.groq.com" {
		t.Fatalf("retour au meilleur : %v", hosts)
	}
	status = assistantStatus(t)
	if status.Active != "groq" || status.Services[0].LastAnswerAt == "" {
		t.Fatalf("état après le retour = %+v", status)
	}
	// Le total compte les réponses de chaque modèle, pas les refus.
	groq, gemini := status.Services[0], status.Services[1]
	if groq.AnswersTotal != 1 || gemini.AnswersTotal != 2 || len(gemini.Models) != 1 ||
		gemini.Models[0].Model != "gemini-2.5-flash" || gemini.Models[0].Answers != 2 {
		t.Fatalf("totaux par modèle : Groq %+v, Gemini %+v", groq, gemini)
	}
}

func TestWhenEveryServiceRestsTheAssistantSaysWhenToRetry(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	rankAssistant(t)
	off := false
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantServices: &[]config.ListAssistantServiceUpdate{
		{Provider: "groq"}, {Provider: "gemini"}, {Provider: "openrouter"}, {Provider: "pollinations", Enabled: &off},
	}}); err != nil {
		t.Fatal(err)
	}
	world.retryAfter = "120"
	world.provider = func(string, string) (int, string) { return http.StatusTooManyRequests, `{}` }

	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != statusDependencyFailed || !strings.Contains(rec.Body.String(), "quota") {
		t.Fatalf("tous au quota : HTTP %d %s", rec.Code, rec.Body.String())
	}
	before := len(world.sent())
	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != statusDependencyFailed || len(world.sent()) != before {
		t.Fatalf("tous au repos : HTTP %d %s, %d requêtes parties", rec.Code, rec.Body.String(), len(world.sent())-before)
	}
	if access := assistantAccess(t, alice); access.Remaining != access.DailyLimit {
		t.Fatalf("des demandes sans réponse ont compté : %+v", access)
	}
	status := assistantStatus(t)
	if status.Active != "" || status.Services[2].State != assistantStateNoKey {
		t.Fatalf("état, tous au repos = %+v", status)
	}
	for _, s := range status.Services {
		if s.Provider == "pollinations" && s.State != assistantStateDisabled {
			t.Fatalf("Pollinations éteint = %+v", s)
		}
	}
}

// Une clé refusée ne fait pas échouer la demande : le suivant répond, et le
// service refusé n'est plus rappelé avant qu'un test réussi ne le relève.
func TestARefusedKeyIsSkippedUntilATestSucceeds(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	rankAssistant(t)
	refused := true
	world.provider = func(path, _ string) (int, string) {
		if strings.HasPrefix(path, "/openai/v1/") && refused {
			return http.StatusUnauthorized, `{}`
		}
		if strings.HasSuffix(path, "/models") {
			return 200, `{"data":[{"id":"openai/gpt-oss-120b"}]}`
		}
		return 200, assistantCompletion(marvelDraft)
	}
	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("clé refusée puis relais : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if s := assistantStatus(t).Services[0]; s.State != assistantStateResting || s.Reason != "refused" {
		t.Fatalf("Groq refusé = %+v", s)
	}
	refused = false
	if result := runAssistantTest(t, `{"provider":"groq"}`); !result.OK {
		t.Fatalf("test de Groq = %+v", result)
	}
	if status := assistantStatus(t); status.Active != "groq" {
		t.Fatalf("après un test réussi = %+v", status)
	}
}
