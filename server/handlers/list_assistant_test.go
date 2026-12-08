package handlers

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/listassistant"
	"project-player/server/models"
)

// L'assistant de liste (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).

const assistantSecretKey = "gsk_secret_de_test_0123456789"

// assistantWorld est un serveur réglé pour l'assistant, avec un faux
// fournisseur et un faux TMDB qui notent ce qu'ils reçoivent.
type assistantWorld struct {
	mu       sync.Mutex
	prompts  []string // corps des requêtes au fournisseur
	hosts    []string
	provider func(path, body string) (int, string)
	// retryAfter : l'en-tête Retry-After des réponses du fournisseur.
	retryAfter string
	// now : l'heure de l'état des services (listAssistantHealth), que le test
	// avance pour finir un repos sans l'attendre.
	now time.Time
}

// wait fait passer le temps pour l'état des services.
func (w *assistantWorld) wait(d time.Duration) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.now = w.now.Add(d)
}

func (w *assistantWorld) clock() time.Time {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.now
}

func (w *assistantWorld) sent() []string {
	w.mu.Lock()
	defer w.mu.Unlock()
	return append([]string(nil), w.prompts...)
}

func assistantCompletion(content string) string {
	data, _ := json.Marshal(map[string]interface{}{
		"choices": []map[string]interface{}{{"message": map[string]string{"content": content}}},
	})
	return string(data)
}

const marvelDraft = `{"reply":"Deux films de la Phase 1.","sections":[{"name":"Phase 1","titles":[
	{"title":"Iron Man","year":2008,"type":"movie"},
	{"title":"Thor","year":2011,"type":"movie"},
	{"title":"Un film inventé","year":2012,"type":"movie"}]}]}`

func setupAssistant(t *testing.T) *assistantWorld {
	t.Helper()
	setupAuthDB(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	clearSettings(t)
	t.Cleanup(func() { clearSettings(t) })

	world := &assistantWorld{provider: func(path, _ string) (int, string) {
		if strings.HasSuffix(path, "/models") {
			return 200, `{"data":[{"id":"openai/gpt-oss-120b"},{"id":"whisper-large-v3"}]}`
		}
		return 200, assistantCompletion(marvelDraft)
	}, now: time.Date(2026, 12, 8, 12, 0, 0, 0, time.UTC)}
	previousClient, previousTMDB, previousHealth := listAssistantClient, listAssistantTMDBClient, listAssistantHealth
	t.Cleanup(func() {
		listAssistantClient, listAssistantTMDBClient, listAssistantHealth = previousClient, previousTMDB, previousHealth
	})
	listAssistantHealth = listassistant.NewHealthClock(world.clock)
	listAssistantClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		body := ""
		if r.Body != nil {
			data, _ := io.ReadAll(r.Body)
			body = string(data)
		}
		got := r.Header.Get("Authorization")
		if keyless := r.URL.Host == "text.pollinations.ai"; keyless && got != "" {
			t.Errorf("une clé part chez le service sans clé : %q", got)
		} else if !keyless && !strings.HasPrefix(got, "Bearer ") {
			t.Errorf("requête au fournisseur sans clé : %q", got)
		}
		world.mu.Lock()
		world.prompts = append(world.prompts, body)
		world.hosts = append(world.hosts, r.URL.Host)
		world.mu.Unlock()
		status, answer := world.provider(r.URL.Path, body)
		if status == 0 {
			return nil, errors.New("dial tcp: no route to host")
		}
		header := http.Header{}
		if world.retryAfter != "" {
			header.Set("Retry-After", world.retryAfter)
		}
		return &http.Response{StatusCode: status, Header: header, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	listAssistantTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		answer := `{"results":[]}`
		switch r.URL.Query().Get("query") {
		case "Iron Man":
			answer = `{"results":[{"id":1726,"title":"Iron Man","release_date":"2008-04-30","poster_path":"/iron.jpg"}]}`
		case "Thor":
			answer = `{"results":[{"id":10195,"title":"Thor","release_date":"2011-04-21","poster_path":"/thor.jpg"}]}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	return world
}

// enableAssistant règle Groq seul, par les champs d'une app d'avant le
// classement : Pollinations, qui prendrait le relais, est éteint, et chaque test
// voit la réponse d'un seul service.
func enableAssistant(t *testing.T, more config.UpdateRequest) {
	t.Helper()
	on, provider, key, model := true, "groq", assistantSecretKey, "openai/gpt-oss-120b"
	more.ListAssistantEnabled, more.ListAssistantProvider = &on, &provider
	more.ListAssistantAPIKey, more.ListAssistantModel = &key, &model
	if _, err := config.ApplyUpdate(more); err != nil {
		t.Fatalf("réglage de l'assistant : %v", err)
	}
	off := false
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantServices: &[]config.ListAssistantServiceUpdate{
		{Provider: "groq"}, {Provider: "pollinations", Enabled: &off},
	}}); err != nil {
		t.Fatalf("réglage de l'assistant : %v", err)
	}
}

func askAssistant(t *testing.T, userID, listID int, body string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	AskListAssistant(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/assistant", strings.NewReader(body)),
		listParams(listID), userID)
	if strings.Contains(rec.Body.String(), assistantSecretKey) {
		t.Fatalf("la réponse cite la clé du fournisseur : %s", rec.Body.String())
	}
	return rec
}

func assistantAccess(t *testing.T, userID int) models.ListAssistantAccess {
	t.Helper()
	rec := httptest.NewRecorder()
	GetListAssistantAccess(rec, httptest.NewRequest(http.MethodGet, "/api/list-assistant", nil), nil, userID)
	if rec.Code != http.StatusOK {
		t.Fatalf("accès : HTTP %d %s", rec.Code, rec.Body.String())
	}
	var access models.ListAssistantAccess
	if err := json.NewDecoder(rec.Body).Decode(&access); err != nil {
		t.Fatal(err)
	}
	return access
}

const askMarvel = `{"messages":[{"role":"user","content":"Les films Marvel de la phase 1"}]}`

func TestTheAssistantProposesTitlesTMDBKnowsAndSaysWhatTheServerHolds(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	enableAssistant(t, config.UpdateRequest{})
	if _, err := database.DB.Exec(`INSERT INTO medias (id, type, title, file_path, tmdb_id) VALUES (10, 'movie', 'Thor', '/t.mkv', 10195)`); err != nil {
		t.Fatal(err)
	}
	list := createList(t, alice, `{"name":"Marvel"}`)
	if rec := addToList(t, alice, list.ID, `{"tmdb_id":1726,"media_type":"movie","title":"Iron Man","release_date":"2008-04-30"}`); rec.Code != http.StatusOK {
		t.Fatalf("add: %d %s", rec.Code, rec.Body.String())
	}

	rec := askAssistant(t, alice, list.ID, askMarvel)
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", rec.Code, rec.Body.String())
	}
	var answer models.ListAssistantAnswer
	if err := json.NewDecoder(rec.Body).Decode(&answer); err != nil {
		t.Fatal(err)
	}
	if answer.Reply != "Deux films de la Phase 1." || answer.Unresolved != 1 || len(answer.Sections) != 1 {
		t.Fatalf("réponse = %+v : le film inventé est écarté et compté", answer)
	}
	titles := answer.Sections[0].Titles
	if len(titles) != 2 || answer.Sections[0].Name != "Phase 1" {
		t.Fatalf("titres = %+v", titles)
	}
	iron, thor := titles[0], titles[1]
	if iron.TMDBID != 1726 || !iron.InList || iron.MediaID != 0 || iron.PosterPath != "/iron.jpg" || iron.MediaType != "movie" {
		t.Fatalf("Iron Man = %+v : déjà dans la liste, pas sur le serveur", iron)
	}
	if thor.TMDBID != 10195 || thor.InList || thor.MediaID != 10 {
		t.Fatalf("Thor = %+v : sur le serveur, pas dans la liste", thor)
	}
	if answer.Remaining != 19 || !strings.Contains(answer.Context, "Iron Man") {
		t.Fatalf("reste = %d, contexte = %q", answer.Remaining, answer.Context)
	}

	// Ce qui sort du serveur : la demande, le nom de la liste et ses titres.
	// Rien du compte.
	sent := world.sent()
	if len(sent) != 1 || !strings.Contains(sent[0], "Les films Marvel de la phase 1") ||
		!strings.Contains(sent[0], "« Marvel »") || !strings.Contains(sent[0], "Iron Man (2008)") {
		t.Fatalf("requête au fournisseur = %v", sent)
	}
	if strings.Contains(sent[0], "alice") {
		t.Fatalf("le nom du compte part chez le fournisseur : %s", sent[0])
	}
	if world.hosts[0] != "api.groq.com" {
		t.Fatalf("hôte = %s", world.hosts[0])
	}
}

func TestTheAssistantAnswersOnlyWhoMayFillTheListAndTalkToIt(t *testing.T) {
	setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	bob := createTestUser(t, "bob", false, models.Permissions{})
	admin := createTestUser(t, "admin", false, models.Permissions{ManageSettings: true})
	shared := createList(t, alice, `{"name":"Marvel","is_shared":true}`)

	// Pas réglé : fermé à tout le monde.
	if access := assistantAccess(t, alice); access.Available {
		t.Fatalf("assistant non réglé : %+v", access)
	}
	if rec := askAssistant(t, alice, shared.ID, askMarvel); rec.Code != http.StatusForbidden {
		t.Fatalf("assistant non réglé : HTTP %d", rec.Code)
	}

	enableAssistant(t, config.UpdateRequest{})
	if access := assistantAccess(t, bob); !access.Available || access.DailyLimit != 20 || access.Remaining != 20 {
		t.Fatalf("ouvert à tous : %+v", access)
	}
	// Bob lit la liste partagée d'Alice, il ne la remplit pas.
	if rec := askAssistant(t, bob, shared.ID, askMarvel); rec.Code != http.StatusForbidden {
		t.Fatalf("un lecteur de la liste : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if access := assistantAccess(t, bob); access.Remaining != 20 {
		t.Fatalf("un refus a compté une demande : %+v", access)
	}

	admins := config.ListAssistantForAdmins
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantAudience: &admins}); err != nil {
		t.Fatal(err)
	}
	if assistantAccess(t, alice).Available || !assistantAccess(t, admin).Available {
		t.Fatal("réservé aux administrateurs : alice fermée, l'administrateur ouvert")
	}
	if rec := askAssistant(t, alice, shared.ID, askMarvel); rec.Code != http.StatusForbidden {
		t.Fatalf("réservé aux administrateurs : HTTP %d", rec.Code)
	}

	picked, users := config.ListAssistantForPicked, []int{alice}
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantAudience: &picked, ListAssistantUsers: &users}); err != nil {
		t.Fatal(err)
	}
	if !assistantAccess(t, alice).Available || assistantAccess(t, bob).Available || !assistantAccess(t, admin).Available {
		t.Fatal("personnes choisies : alice et l'administrateur ouverts, bob fermé")
	}
	if rec := askAssistant(t, alice, shared.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("alice choisie : HTTP %d %s", rec.Code, rec.Body.String())
	}
}

func TestTheDailyLimitStopsAnAccountAndAProviderFailureCostsNothing(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	limit := 1
	enableAssistant(t, config.UpdateRequest{ListAssistantDailyLimit: &limit})
	list := createList(t, alice, `{"name":"Marvel"}`)

	answers := world.provider
	for status, want := range map[int]string{
		http.StatusTooManyRequests: "quota",
		http.StatusUnauthorized:    "clé",
		0:                          "ne joint pas",
	} {
		world.provider = func(string, string) (int, string) { return status, `{}` }
		rec := askAssistant(t, alice, list.ID, askMarvel)
		if rec.Code != statusDependencyFailed || !strings.Contains(rec.Body.String(), want) {
			t.Fatalf("fournisseur en %d : HTTP %d %s, veut 424 et %q", status, rec.Code, rec.Body.String(), want)
		}
		if access := assistantAccess(t, alice); access.Remaining != 1 {
			t.Fatalf("une panne du fournisseur a compté une demande : %+v", access)
		}
		// Chaque panne met Groq au repos : le cas suivant attend qu'il finisse.
		world.wait(time.Hour)
	}

	world.provider = answers
	if rec := askAssistant(t, alice, list.ID, askMarvel); rec.Code != http.StatusOK {
		t.Fatalf("première demande : HTTP %d %s", rec.Code, rec.Body.String())
	}
	before := len(world.sent())
	rec := askAssistant(t, alice, list.ID, askMarvel)
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("au-delà de la limite : HTTP %d %s", rec.Code, rec.Body.String())
	}
	if len(world.sent()) != before {
		t.Fatal("une demande refusée par la limite est partie chez le fournisseur")
	}

	for _, bad := range []string{`{"messages":[]}`, `{"messages":[{"role":"system","content":"x"}]}`, `nope`} {
		if rec := askAssistant(t, alice, list.ID, bad); rec.Code != http.StatusBadRequest {
			t.Fatalf("corps %s : HTTP %d", bad, rec.Code)
		}
	}
}

func runAssistantTest(t *testing.T, body string) listAssistantTestResult {
	t.Helper()
	rec := httptest.NewRecorder()
	TestListAssistant(rec, httptest.NewRequest(http.MethodPost, "/api/settings/list-assistant/test", strings.NewReader(body)), nil, 1)
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), assistantSecretKey) {
		t.Fatalf("la réponse renvoie la clé : %s", rec.Body.String())
	}
	var result listAssistantTestResult
	if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	return result
}

func TestTheAssistantTestListsTheModelsAndPicksOne(t *testing.T) {
	world := setupAssistant(t)

	// Rien d'enregistré, clé du formulaire.
	result := runAssistantTest(t, `{"provider":"groq","api_key":"`+assistantSecretKey+`"}`)
	if !result.OK || result.Reason != assistantReasonOK || result.Model != "openai/gpt-oss-120b" ||
		len(result.Models) != 1 || result.Models[0] != "openai/gpt-oss-120b" {
		t.Fatalf("test réussi = %+v : le modèle préféré, sans la transcription", result)
	}

	if result := runAssistantTest(t, `{"provider":"groq"}`); result.OK || result.Reason != assistantReasonNoKey {
		t.Fatalf("sans clé = %+v", result)
	}

	world.provider = func(path, _ string) (int, string) {
		if strings.HasSuffix(path, "/models") {
			return 200, `{"data":[{"id":"un-modele-inconnu"}]}`
		}
		return 200, assistantCompletion("OK")
	}
	result = runAssistantTest(t, `{"provider":"groq","api_key":"`+assistantSecretKey+`"}`)
	if result.OK || result.Reason != assistantReasonNoModel || len(result.Models) != 1 {
		t.Fatalf("aucun modèle préféré = %+v : l'administrateur choisit dans la liste", result)
	}
	result = runAssistantTest(t, `{"provider":"groq","api_key":"`+assistantSecretKey+`","model":"un-modele-inconnu"}`)
	if !result.OK || result.Model != "un-modele-inconnu" {
		t.Fatalf("modèle choisi = %+v", result)
	}

	world.provider = func(string, string) (int, string) { return http.StatusUnauthorized, `{}` }
	if result := runAssistantTest(t, `{"provider":"groq","api_key":"`+assistantSecretKey+`"}`); result.Reason != assistantReasonInvalidKey {
		t.Fatalf("clé refusée = %+v", result)
	}
	world.provider = func(string, string) (int, string) { return 0, "" }
	if result := runAssistantTest(t, `{"provider":"groq","api_key":"`+assistantSecretKey+`"}`); result.Reason != assistantReasonUnreachable {
		t.Fatalf("fournisseur injoignable = %+v", result)
	}
}

// La clé enregistrée appartient à son fournisseur : ni le test ni un
// changement de fournisseur ne l'envoient chez un autre.
func TestASavedKeyNeverGoesToAnotherProvider(t *testing.T) {
	world := setupAssistant(t)
	enableAssistant(t, config.UpdateRequest{})

	if result := runAssistantTest(t, `{"provider":"openrouter"}`); result.Reason != assistantReasonNoKey {
		t.Fatalf("test d'un autre fournisseur sans clé = %+v", result)
	}
	if len(world.sent()) != 0 {
		t.Fatalf("la clé de Groq est partie ailleurs : %v", world.hosts)
	}

	// Une app d'avant le classement qui choisit un autre fournisseur le fait
	// passer en tête, sans clé : celle de Groq reste à Groq, et lui seul la
	// reçoit (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).
	other := "openrouter"
	snapshot, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantProvider: &other})
	if err != nil {
		t.Fatal(err)
	}
	first, groq := snapshot.ListAssistantServices[0], snapshot.ListAssistantServices[1]
	if first.Provider != "openrouter" || first.APIKeySet || first.Model != "" ||
		groq.Provider != "groq" || !groq.APIKeySet || groq.Model != "openai/gpt-oss-120b" {
		t.Fatalf("après changement de fournisseur = %+v", snapshot.ListAssistantServices)
	}
	off := false
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantServices: &[]config.ListAssistantServiceUpdate{
		{Provider: "groq", Enabled: &off}, {Provider: "pollinations", Enabled: &off},
	}}); err != nil {
		t.Fatal(err)
	}
	if config.ListAssistantSettings().Ready() {
		t.Fatal("un assistant sans service prêt se dit prêt")
	}

	rec := httptest.NewRecorder()
	UpdateSettings(rec, httptest.NewRequest(http.MethodPut, "/api/settings", strings.NewReader(`{"list_assistant_provider":"ollama"}`)), nil, 1)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("fournisseur inconnu : HTTP %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	UpdateSettings(rec, httptest.NewRequest(http.MethodPut, "/api/settings", strings.NewReader(`{"list_assistant_api_key":"`+assistantSecretKey+`"}`)), nil, 1)
	if rec.Code != http.StatusOK || strings.Contains(rec.Body.String(), assistantSecretKey) || !strings.Contains(rec.Body.String(), `"list_assistant_api_key_set":true`) {
		t.Fatalf("enregistrement de la clé : HTTP %d %s : jamais rendue en clair", rec.Code, rec.Body.String())
	}
}

// Un serveur qui n'a rien réglé n'a qu'à allumer l'assistant : le service par
// défaut répond sans clé ni modèle, et dit quand réessayer au-delà de ses
// limites.
func TestWithNothingSetTheAssistantAnswersThroughTheKeylessService(t *testing.T) {
	world := setupAssistant(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)

	on := true
	snapshot, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantEnabled: &on})
	if err != nil {
		t.Fatal(err)
	}
	if snapshot.ListAssistantProvider != "pollinations" || snapshot.ListAssistantAPIKeySet || snapshot.ListAssistantModel != "" {
		t.Fatalf("réglages par défaut = %+v", snapshot)
	}
	if access := assistantAccess(t, alice); !access.Available {
		t.Fatalf("allumé sans clé : %+v", access)
	}
	rec := askAssistant(t, alice, list.ID, askMarvel)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "Iron Man") {
		t.Fatalf("HTTP %d : %s", rec.Code, rec.Body.String())
	}
	if sent := world.sent(); len(sent) != 1 || world.hosts[0] != "text.pollinations.ai" ||
		strings.Contains(sent[0], `"model"`) || !strings.Contains(sent[0], "Au plus 70 titres") {
		t.Fatalf("requête au service sans clé = %v vers %v", sent, world.hosts)
	}

	// Une clé donnée à un service qui n'en veut pas n'est pas gardée.
	key := assistantSecretKey
	if snapshot, err = config.ApplyUpdate(config.UpdateRequest{ListAssistantAPIKey: &key}); err != nil || snapshot.ListAssistantAPIKeySet {
		t.Fatalf("clé gardée pour un service sans clé : %+v, %v", snapshot, err)
	}

	// Le test : une seule requête, la réponse, sans liste de modèles.
	before := len(world.sent())
	if result := runAssistantTest(t, `{"provider":"pollinations","api_key":"`+assistantSecretKey+`"}`); !result.OK || len(result.Models) != 0 || result.Model != "" {
		t.Fatalf("test sans clé = %+v", result)
	}
	if got := len(world.sent()) - before; got != 1 {
		t.Fatalf("le test sans clé a fait %d requêtes, veut 1", got)
	}

	// Juste après une réponse, le serveur ne lui envoie rien : le service
	// espace ses réponses de 45 secondes et compterait la demande refusée.
	before = len(world.sent())
	rec = askAssistant(t, alice, list.ID, askMarvel)
	if rec.Code != statusDependencyFailed || !strings.Contains(rec.Body.String(), "45 secondes") || len(world.sent()) != before {
		t.Fatalf("pendant l'espacement : HTTP %d %s, %d requêtes", rec.Code, rec.Body.String(), len(world.sent())-before)
	}
	world.wait(46 * time.Second)

	world.provider = func(string, string) (int, string) { return http.StatusPaymentRequired, `{"error":"x"}` }
	world.retryAfter = "31"
	rec = askAssistant(t, alice, list.ID, askMarvel)
	if rec.Code != statusDependencyFailed || !strings.Contains(rec.Body.String(), "31 secondes") {
		t.Fatalf("espacement : HTTP %d %s, veut 424 et le délai", rec.Code, rec.Body.String())
	}
	// Le délai en nombre : l'app décompte puis renvoie seule la demande.
	var wait struct {
		RetryAfter int `json:"retry_after"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &wait); err != nil || wait.RetryAfter != 31 || rec.Header().Get("Retry-After") != "31" {
		t.Fatalf("espacement sans délai lisible : %s, Retry-After %q", rec.Body.String(), rec.Header().Get("Retry-After"))
	}
	if access := assistantAccess(t, alice); access.Remaining != 19 {
		t.Fatalf("une demande refusée par le service a compté : %+v", access)
	}
	world.wait(32 * time.Second)
	world.retryAfter = "30000"
	if rec = askAssistant(t, alice, list.ID, askMarvel); !strings.Contains(rec.Body.String(), "limite pour ce serveur") {
		t.Fatalf("limite du jour : %s", rec.Body.String())
	}
	if result := runAssistantTest(t, `{"provider":"pollinations"}`); result.OK || result.Reason != assistantReasonQuota {
		t.Fatalf("test à la limite = %+v", result)
	}
	world.wait(30001 * time.Second)
	world.provider = func(string, string) (int, string) { return http.StatusUnauthorized, `{}` }
	if rec = askAssistant(t, alice, list.ID, askMarvel); !strings.Contains(rec.Body.String(), "service avec clé") {
		t.Fatalf("accès libre fermé : %s", rec.Body.String())
	}
	if result := runAssistantTest(t, `{"provider":"pollinations"}`); result.Reason != assistantReasonNeedsKey {
		t.Fatalf("test, accès libre fermé = %+v", result)
	}
}

func TestABatchEntersAListAndIsUndone(t *testing.T) {
	setupAuthDB(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)

	rec := httptest.NewRecorder()
	AddWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch", strings.NewReader(
		`{"sections":[{"name":"Phase 1","items":[
			{"tmdb_id":1726,"media_type":"movie","title":"Iron Man","poster_path":"/iron.jpg","release_date":"2008-04-30"},
			{"tmdb_id":10195,"media_type":"movie","title":"Thor","poster_path":"/thor.jpg","release_date":"2011-04-21"}]}]}`)),
		listParams(list.ID), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("lot : HTTP %d %s", rec.Code, rec.Body.String())
	}
	var batch models.WatchListBatch
	if err := json.NewDecoder(rec.Body).Decode(&batch); err != nil {
		t.Fatal(err)
	}
	if len(batch.ItemIDs) != 2 || len(batch.SectionIDs) != 1 {
		t.Fatalf("lot = %+v", batch)
	}

	body, _ := json.Marshal(batch)
	rec = httptest.NewRecorder()
	UndoWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch/undo", strings.NewReader(string(body))),
		listParams(list.ID), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("annulation : HTTP %d %s", rec.Code, rec.Body.String())
	}
	detail, err := watchListStore().Get(alice, list.ID)
	if err != nil || len(detail.Items) != 0 || len(detail.Sections) != 0 {
		t.Fatalf("après annulation : %+v, %v", detail, err)
	}

	rec = httptest.NewRecorder()
	AddWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch", strings.NewReader(`{"sections":[]}`)),
		listParams(list.ID), alice)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("lot vide : HTTP %d", rec.Code)
	}
}
