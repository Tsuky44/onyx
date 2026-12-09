package handlers

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"
)

// L'assistant recommande quoi regarder (ADR
// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).

const comedyDraft = `{"reply":"Trois comédies.","scope":"any","titles":[
	{"title":"Superbad","year":2007,"type":"movie"},
	{"title":"The Office","year":2005,"type":"tv","season":2},
	{"title":"Un film inventé","year":2012,"type":"movie"},
	{"title":"Hot Fuzz","year":2007,"type":"movie"}]}`

// setupRecommendations règle l'assistant, range deux titres sur le serveur
// (Superbad, The Office) et fait connaître trois titres à TMDB.
func setupRecommendations(t *testing.T) (*assistantWorld, int) {
	t.Helper()
	world := setupAssistant(t)
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(comedyDraft) }
	listAssistantTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		answer := `{"results":[]}`
		switch r.URL.Query().Get("query") {
		case "Superbad":
			answer = `{"results":[{"id":8363,"title":"SuperGrave","release_date":"2007-08-17","poster_path":"/s.jpg"}]}`
		case "Hot Fuzz":
			answer = `{"results":[{"id":4638,"title":"Hot Fuzz","release_date":"2007-02-14"}]}`
		case "The Office":
			answer = `{"results":[{"id":2316,"name":"The Office","first_air_date":"2005-03-24"}]}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	alice := createTestUser(t, "alice", false, models.Permissions{})
	enableAssistant(t, config.UpdateRequest{})
	for _, stmt := range []string{
		`INSERT INTO medias (id, type, title, file_path, tmdb_id, release_date) VALUES (10, 'movie', 'SuperGrave', '/s.mkv', 8363, '2007-08-17')`,
		`INSERT INTO medias (id, type, title, tmdb_id, release_date) VALUES (20, 'show', 'The Office', 2316, '2005-03-24')`,
		`INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (21, 'season', 'Saison 1', 20, 1)`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (22, 'episode', 'Pilot', 21, 1, '/o11.mkv')`,
		`INSERT INTO medias (id, type, title, file_path, release_date) VALUES (30, 'movie', 'Alien', '/a.mkv', '1979-05-25')`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	for _, mediaID := range []int{22, 30} {
		if _, err := database.DB.Exec(
			`INSERT INTO progressions (user_id, media_id, is_finished) VALUES (?, ?, 1)`, alice, mediaID); err != nil {
			t.Fatal(err)
		}
	}
	return world, alice
}

func recommend(t *testing.T, userID int, body string) (int, models.RecommendationAnswer) {
	t.Helper()
	rec := httptest.NewRecorder()
	AskRecommendations(rec, httptest.NewRequest(http.MethodPost, "/api/assistant/recommendations", strings.NewReader(body)), nil, userID)
	if strings.Contains(rec.Body.String(), assistantSecretKey) {
		t.Fatalf("la réponse cite la clé du fournisseur : %s", rec.Body.String())
	}
	var answer models.RecommendationAnswer
	if rec.Code == http.StatusOK {
		if err := json.NewDecoder(rec.Body).Decode(&answer); err != nil {
			t.Fatal(err)
		}
	}
	return rec.Code, answer
}

func TestRecommendationsSayWhatTheServerHoldsAndWhatIsLeftToRequest(t *testing.T) {
	world, alice := setupRecommendations(t)

	code, answer := recommend(t, alice, `{"use_history":true,"messages":[{"role":"user","content":"une comédie pour ce soir"}]}`)
	if code != http.StatusOK {
		t.Fatalf("HTTP %d", code)
	}
	// The Office est connu de TMDB, mais alice en a vu un épisode : écarté.
	if len(answer.Titles) != 2 || answer.Unresolved != 1 || answer.ServerOnly || answer.NotOnServer != 0 || answer.AlreadySeen != 1 {
		t.Fatalf("réponse = %+v : deux titres à voir, l'inventé et le déjà vu écartés", answer)
	}
	superbad, fuzz := answer.Titles[0], answer.Titles[1]
	if superbad.MediaID != 10 || superbad.Title != "SuperGrave" || superbad.PosterPath != "/s.jpg" {
		t.Fatalf("Superbad = %+v : sur le serveur", superbad)
	}
	if fuzz.MediaID != 0 {
		t.Fatalf("Hot Fuzz = %+v : à demander", fuzz)
	}
	if answer.Remaining != 19 || !strings.Contains(answer.Context, `"titles"`) || strings.Contains(answer.Context, `"sections"`) {
		t.Fatalf("reste = %d, contexte = %q : la forme d'une recommandation", answer.Remaining, answer.Context)
	}

	// Ce qui sort du serveur : la demande, ce que le compte a regardé (il l'a
	// voulu) et les titres de la bibliothèque. Jamais son nom.
	sent := world.sent()
	if len(sent) != 1 || !strings.Contains(sent[0], "une comédie pour ce soir") ||
		!strings.Contains(sent[0], "The Office (2005)") || !strings.Contains(sent[0], "Alien (1979)") ||
		!strings.Contains(sent[0], "exactement les titres qu'elle n'a pas encore vus : SuperGrave (2007).") {
		t.Fatalf("requête au fournisseur = %v", sent)
	}
	if strings.Contains(sent[0], "alice") {
		t.Fatalf("le nom du compte part chez le fournisseur : %s", sent[0])
	}
}

func TestWithoutHistoryNothingOfTheAccountLeavesTheServer(t *testing.T) {
	world, alice := setupRecommendations(t)
	if code, _ := recommend(t, alice, `{"messages":[{"role":"user","content":"une comédie"}]}`); code != http.StatusOK {
		t.Fatalf("HTTP %d", code)
	}
	sent := world.sent()[0]
	if strings.Contains(sent, "regardé récemment") || !strings.Contains(sent, "Tu ne sais pas ce qu'elle a regardé") {
		t.Fatalf("requête = %s : sans l'historique, la consigne le dit et ne cite rien du compte", sent)
	}
}

func TestServerOnlyKeepsWhatTheServerHolds(t *testing.T) {
	world, alice := setupRecommendations(t)

	// Demandé par l'app.
	code, answer := recommend(t, alice, `{"server_only":true,"messages":[{"role":"user","content":"une comédie"}]}`)
	if code != http.StatusOK || len(answer.Titles) != 1 || !answer.ServerOnly || answer.NotOnServer != 1 || answer.AlreadySeen != 1 {
		t.Fatalf("HTTP %d, %+v : Hot Fuzz, que le serveur n'a pas, est écarté et compté ; The Office, déjà vu, aussi", code, answer)
	}
	if !strings.Contains(world.sent()[0], "s'en tenir à son serveur") {
		t.Fatalf("la consigne ne dit pas de s'en tenir au serveur : %s", world.sent()[0])
	}

	// Compris par le modèle dans la phrase de la personne.
	world.provider = func(string, string) (int, string) {
		return 200, assistantCompletion(strings.Replace(comedyDraft, `"scope":"any"`, `"scope":"server"`, 1))
	}
	code, answer = recommend(t, alice, `{"messages":[{"role":"user","content":"une comédie qui est sur le serveur"}]}`)
	if code != http.StatusOK || len(answer.Titles) != 1 || !answer.ServerOnly {
		t.Fatalf("HTTP %d, %+v : le modèle a borné la demande au serveur", code, answer)
	}
}

func TestRecommendationsFollowTheAssistantsAccessAndLimit(t *testing.T) {
	_, alice := setupRecommendations(t)
	bob := createTestUser(t, "bob", false, models.Permissions{})
	off := false
	if _, err := config.ApplyUpdate(config.UpdateRequest{ListAssistantEnabled: &off}); err != nil {
		t.Fatal(err)
	}
	if code, _ := recommend(t, bob, `{"messages":[{"role":"user","content":"une comédie"}]}`); code != http.StatusForbidden {
		t.Fatalf("assistant éteint : HTTP %d, attendu 403", code)
	}
	limit := 1
	enableAssistant(t, config.UpdateRequest{ListAssistantDailyLimit: &limit})
	if code, _ := recommend(t, alice, `{"messages":[{"role":"user","content":"une comédie"}]}`); code != http.StatusOK {
		t.Fatalf("HTTP %d", code)
	}
	// La limite du jour est celle de l'assistant de liste : une seule réserve.
	if code, _ := recommend(t, alice, `{"messages":[{"role":"user","content":"une autre"}]}`); code != http.StatusTooManyRequests {
		t.Fatalf("limite atteinte : HTTP %d, attendu 429", code)
	}
	if code, _ := recommend(t, alice, `{"messages":[]}`); code != http.StatusBadRequest {
		t.Fatalf("demande vide : HTTP %d, attendu 400", code)
	}
}

// La demande de l'utilisateur, historique joint : le modèle explique son choix
// en citant ce qui a été regardé entre guillemets droits. Elle répondait
// « L'assistant n'a pas su répondre à cette demande ».
func TestARecommendationFromWhatWasWatchedGetsAnAnswer(t *testing.T) {
	world, alice := setupRecommendations(t)
	world.provider = func(string, string) (int, string) {
		return 200, assistantCompletion(`{"reply": "Comme tu as fini "The Office", je te conseille une autre comédie.", "scope": "any", "titles": [{"title": "Hot Fuzz", "year": 2007, "type": "movie"}]}`)
	}
	code, answer := recommend(t, alice, `{"use_history":true,"messages":[{"role":"user","content":"en te basant sur les séries que j'ai regardées les dernières semaines, dis-moi quelle série je devrais regarder"}]}`)
	if code != http.StatusOK {
		t.Fatalf("HTTP %d", code)
	}
	if len(answer.Titles) != 1 || answer.Titles[0].TMDBID != 4638 || !strings.Contains(answer.Reply, `"The Office"`) {
		t.Fatalf("réponse = %+v", answer)
	}
	if !strings.Contains(world.sent()[0], "The Office (2005)") {
		t.Fatalf("l'historique n'est pas joint : %s", world.sent()[0])
	}
}

// Le modèle propose ce que le compte a déjà vu malgré la consigne : le serveur
// l'écarte, pour ce compte seulement (un film terminé, ou une série dont un
// épisode est terminé), puis redemande une fois en nommant ce qui a été vu.
func TestRecommendationsLeaveOutWhatTheAccountHasSeen(t *testing.T) {
	world, alice := setupRecommendations(t)
	seenDraft := `{"reply":"Des valeurs sûres.","scope":"any","titles":[
		{"title":"The Office","year":2005,"type":"tv","season":2},
		{"title":"Superbad","year":2007,"type":"movie"}]}`
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(seenDraft) }
	if _, err := database.DB.Exec(
		`INSERT INTO progressions (user_id, media_id, is_finished) VALUES (?, 10, 1)`, alice); err != nil {
		t.Fatal(err)
	}
	code, answer := recommend(t, alice, `{"messages":[{"role":"user","content":"une série courte"}]}`)
	// Le modèle s'entête : la relance rend les mêmes titres, comptés une fois.
	if code != http.StatusOK || len(answer.Titles) != 0 || answer.AlreadySeen != 2 {
		t.Fatalf("alice : HTTP %d, %+v : The Office et SuperGrave déjà vus, écartés même sans l'historique", code, answer)
	}
	sent := world.sent()
	if len(sent) != 2 || !strings.Contains(sent[1], "J'ai déjà vu tout ce que tu proposes (The Office (2005) ; SuperGrave (2007))") {
		t.Fatalf("requêtes = %v : une relance qui nomme ce qui a été vu", sent)
	}
	// Tout le serveur est vu : la consigne ne cite plus la bibliothèque.
	if strings.Contains(sent[0], "pas encore vus") {
		t.Fatalf("la consigne cite des titres vus comme à voir : %s", sent[0])
	}
	if strings.Contains(answer.Context, "The Office") || strings.Contains(answer.Context, "SuperGrave") {
		t.Fatalf("contexte = %s : le tour renvoyé au modèle ne cite pas ce qui a été écarté", answer.Context)
	}

	// La relance trouve autre chose : c'est cela qui revient.
	world.provider = func(_, body string) (int, string) {
		if strings.Contains(body, "Propose d'autres titres") {
			return 200, assistantCompletion(`{"reply":"Une comédie.","scope":"any","titles":[{"title":"Hot Fuzz","year":2007,"type":"movie"}]}`)
		}
		return 200, assistantCompletion(seenDraft)
	}
	code, answer = recommend(t, alice, `{"messages":[{"role":"user","content":"une série courte"}]}`)
	if code != http.StatusOK || len(answer.Titles) != 1 || answer.Titles[0].TMDBID != 4638 || answer.AlreadySeen != 2 {
		t.Fatalf("relance : HTTP %d, %+v : Hot Fuzz, et les deux vus comptés", code, answer)
	}
	if answer.Remaining != 18 {
		t.Fatalf("reste = %d : la relance ne compte pas une demande de plus", answer.Remaining)
	}

	bob := createTestUser(t, "bob", false, models.Permissions{})
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(seenDraft) }
	code, answer = recommend(t, bob, `{"messages":[{"role":"user","content":"une série courte"}]}`)
	if code != http.StatusOK || len(answer.Titles) != 2 || answer.AlreadySeen != 0 {
		t.Fatalf("bob : HTTP %d, %+v : il n'a rien vu", code, answer)
	}
	if office := answer.Titles[0]; office.MediaID != 20 || office.MediaType != "show" || office.SeasonNumber != 0 {
		t.Fatalf("The Office = %+v : la série entière, pas une saison", office)
	}
	if !strings.Contains(answer.Context, `"title":"The Office"`) {
		t.Fatalf("contexte = %s : ce que bob a reçu", answer.Context)
	}
}
