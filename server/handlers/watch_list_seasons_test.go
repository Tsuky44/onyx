package handlers

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"sort"
	"strings"
	"testing"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"
)

// Une saison se range seule dans une liste (ADR
// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).

// seedLokiShow range Loki sur le serveur avec sa seule saison 1, et fait
// répondre TMDB : des épisodes spéciaux, puis deux saisons.
func seedLokiShow(t *testing.T) {
	t.Helper()
	for _, stmt := range []string{
		`INSERT INTO medias (id, type, title, tmdb_id) VALUES (30, 'show', 'Loki', 84958)`,
		`INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (31, 'season', 'Saison 1', 30, 1)`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (33, 'episode', 'S1E1', 31, 1, '/l11.mkv')`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (34, 'episode', 'S1E2', 31, 2, '/l12.mkv')`,
		`INSERT INTO medias (id, type, title, file_path, tmdb_id) VALUES (40, 'movie', 'Thor', '/t.mkv', 10195)`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatalf("seed Loki: %v", err)
		}
	}
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	previous := tmdbFastClient
	forget := func() {
		for _, lang := range []string{"fr", "en"} {
			tmdbSeasonsCache.Delete("84958/" + lang)
			tmdbSeasonsCache.Delete("999/" + lang)
		}
	}
	forget()
	t.Cleanup(func() {
		tmdbFastClient = previous
		forget()
	})
	tmdbFastClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		if r.URL.Path != "/3/tv/84958" && !strings.HasSuffix(r.URL.Path, "/tv/84958") {
			return &http.Response{StatusCode: 404, Body: io.NopCloser(strings.NewReader(`{}`))}, nil
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"seasons":[
			{"season_number":0,"name":"Épisodes spéciaux","episode_count":3},
			{"season_number":1,"name":"Saison 1","episode_count":6,"air_date":"2021-06-09"},
			{"season_number":2,"name":"","episode_count":6,"air_date":"2023-10-05"}]}`))}, nil
	})}
}

func listSeasons(t *testing.T, query string) (int, []models.WatchListSeason) {
	t.Helper()
	rec := httptest.NewRecorder()
	ListWatchListSeasons(rec, httptest.NewRequest(http.MethodGet, "/api/list-seasons?"+query, nil), nil, 1)
	var body models.WatchListSeasons
	if rec.Code == http.StatusOK {
		if err := json.NewDecoder(rec.Body).Decode(&body); err != nil {
			t.Fatal(err)
		}
	}
	return rec.Code, body.Seasons
}

func TestTheSeasonsOfASeriesListWithWhatTheServerHolds(t *testing.T) {
	setupAuthDB(t)
	createTestUser(t, "lea", false, models.DefaultPermissions())
	seedLokiShow(t)

	for _, query := range []string{"media_id=30", "tmdb_id=84958"} {
		code, seasons := listSeasons(t, query)
		if code != http.StatusOK || len(seasons) != 2 {
			t.Fatalf("%s : HTTP %d, %+v : deux saisons, sans les épisodes spéciaux", query, code, seasons)
		}
		one, two := seasons[0], seasons[1]
		if one.SeasonNumber != 1 || !one.OnServer || one.EpisodeCount != 6 || one.AirDate != "2021-06-09" || one.Name != "Saison 1" {
			t.Fatalf("%s : saison 1 = %+v : sur le serveur", query, one)
		}
		if two.SeasonNumber != 2 || two.OnServer || two.Name == "" {
			t.Fatalf("%s : saison 2 = %+v : pas sur le serveur, et nommée malgré TMDB", query, two)
		}
	}

	// Sans TMDB, les saisons du serveur restent rangeables.
	if _, err := database.DB.Exec(`UPDATE medias SET tmdb_id = NULL WHERE id = 30`); err != nil {
		t.Fatal(err)
	}
	if code, seasons := listSeasons(t, "media_id=30"); code != http.StatusOK || len(seasons) != 1 ||
		seasons[0].SeasonNumber != 1 || !seasons[0].OnServer || seasons[0].EpisodeCount != 2 {
		t.Fatalf("sans TMDB : HTTP %d, %+v", code, seasons)
	}

	if code, _ := listSeasons(t, "media_id=40"); code != http.StatusNotFound {
		t.Fatalf("un film : HTTP %d, attendu 404", code)
	}
	if code, _ := listSeasons(t, ""); code != http.StatusBadRequest {
		t.Fatalf("sans paramètre : HTTP %d, attendu 400", code)
	}
	if code, seasons := listSeasons(t, "tmdb_id=999"); code != http.StatusOK || len(seasons) != 0 {
		t.Fatalf("série inconnue : HTTP %d, %+v", code, seasons)
	}
}

func TestASeasonEntersAListThroughTheRoutes(t *testing.T) {
	setupAuthDB(t)
	seedLokiShow(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel"}`)

	decode := func(rec *httptest.ResponseRecorder) models.WatchListItem {
		t.Helper()
		if rec.Code != http.StatusOK {
			t.Fatalf("ajout : HTTP %d %s", rec.Code, rec.Body.String())
		}
		var item models.WatchListItem
		if err := json.NewDecoder(rec.Body).Decode(&item); err != nil {
			t.Fatal(err)
		}
		return item
	}
	whole := decode(addToList(t, alice, list.ID, `{"media_id":30}`))
	one := decode(addToList(t, alice, list.ID, `{"media_id":30,"season_number":1}`))
	two := decode(addToList(t, alice, list.ID, `{"tmdb_id":84958,"media_type":"show","title":"Loki","season_number":2}`))
	if whole.SeasonNumber != 0 || one.SeasonNumber != 1 || two.SeasonNumber != 2 || whole.ID == one.ID || one.ID == two.ID {
		t.Fatalf("série %+v, saisons %+v et %+v : trois éléments", whole, one, two)
	}
	if one.MediaID != 30 || one.Media == nil || two.MediaID != 0 {
		t.Fatalf("saison 1 %+v sur le serveur, saison 2 %+v à demander", one, two)
	}
	if again := decode(addToList(t, alice, list.ID, `{"media_id":30,"season_number":1}`)); again.ID != one.ID {
		t.Fatalf("la saison 1 est doublée : %d puis %d", one.ID, again.ID)
	}
	if rec := addToList(t, alice, list.ID, `{"media_id":40,"season_number":1}`); rec.Code != http.StatusBadRequest {
		t.Fatalf("un film avec une saison : HTTP %d, attendu 400", rec.Code)
	}

	// Un lot range une saison entre deux films, dans l'ordre donné.
	rec := httptest.NewRecorder()
	AddWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch", strings.NewReader(
		`{"sections":[{"name":"Phase 4","items":[
			{"tmdb_id":497698,"media_type":"movie","title":"Black Widow"},
			{"tmdb_id":84958,"media_type":"show","title":"Loki","season_number":3},
			{"media_id":40}]}]}`)), listParams(list.ID), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("lot : HTTP %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	GetWatchList(rec, httptest.NewRequest(http.MethodGet, "/api/lists/x", nil), listParams(list.ID), alice)
	var detail models.WatchListDetail
	if err := json.NewDecoder(rec.Body).Decode(&detail); err != nil {
		t.Fatal(err)
	}
	// La liste arrive du plus récent au plus ancien ; position porte l'ordre
	// rangé.
	sort.Slice(detail.Items, func(i, j int) bool { return detail.Items[i].Position < detail.Items[j].Position })
	var phase []string
	for _, item := range detail.Items {
		if item.SectionID != 0 {
			phase = append(phase, strings.TrimSpace(item.Title+" "+strings.Repeat("S", item.SeasonNumber)))
		}
	}
	if strings.Join(phase, ", ") != "Black Widow, Loki SSS, Thor" {
		t.Fatalf("Phase 4 = %v : la saison 3 de Loki entre les deux films", phase)
	}
}

const sagaDraft = `{"reply":"La saga, saisons comprises.","sections":[{"name":"Phase 4","titles":[
	{"title":"Thor","year":2011,"type":"movie","season":2},
	{"title":"Loki","year":2021,"type":"tv","season":1},
	{"title":"Loki","year":2021,"type":"tv","season":"Season 2"},
	{"title":"Loki","year":2021,"type":"tv","season":9},
	{"title":"Loki","year":2021,"type":"tv"}]}]}`

func TestTheAssistantProposesASeasonAndSaysWhetherTheServerHoldsIt(t *testing.T) {
	world := setupAssistant(t)
	seedLokiShow(t)
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(sagaDraft) }
	listAssistantTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		answer := `{"results":[]}`
		switch {
		case strings.HasSuffix(r.URL.Path, "/search/tv") && r.URL.Query().Get("query") == "Loki":
			answer = `{"results":[{"id":84958,"name":"Loki","first_air_date":"2021-06-09","poster_path":"/loki.jpg"}]}`
		case strings.HasSuffix(r.URL.Path, "/search/movie") && r.URL.Query().Get("query") == "Thor":
			answer = `{"results":[{"id":10195,"title":"Thor","release_date":"2011-04-21"}]}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	alice := createTestUser(t, "alice", false, models.Permissions{})
	enableAssistant(t, config.UpdateRequest{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	if rec := addToList(t, alice, list.ID, `{"media_id":30,"season_number":1}`); rec.Code != http.StatusOK {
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
	if len(answer.Sections) != 1 || len(answer.Sections[0].Titles) != 4 || answer.Unresolved != 1 {
		t.Fatalf("réponse = %+v : la saison 9, que TMDB ne connaît pas, est écartée et comptée", answer)
	}
	titles := answer.Sections[0].Titles
	thor, one, two, whole := titles[0], titles[1], titles[2], titles[3]
	if thor.SeasonNumber != 0 || thor.MediaID != 40 {
		t.Fatalf("Thor = %+v : un film n'a pas de saison", thor)
	}
	if one.SeasonNumber != 1 || one.MediaID != 30 || !one.InList || one.MediaType != "show" {
		t.Fatalf("saison 1 = %+v : sur le serveur et déjà dans la liste", one)
	}
	if two.SeasonNumber != 2 || two.MediaID != 0 || two.InList {
		t.Fatalf("saison 2 = %+v : la série est là, pas cette saison", two)
	}
	if whole.SeasonNumber != 0 || whole.MediaID != 30 || whole.InList {
		t.Fatalf("série entière = %+v : un autre élément que ses saisons", whole)
	}
	if one.ReplacesSeries || two.ReplacesSeries {
		t.Fatalf("saisons = %+v, %+v : la liste n'a pas la série entière", one, two)
	}
	if !strings.Contains(answer.Context, `"season":1`) {
		t.Fatalf("contexte = %q : une retouche doit repartir des saisons proposées", answer.Context)
	}
	// La liste décrite au modèle dit quelle saison elle contient déjà.
	if sent := world.sent(); len(sent) != 1 || !strings.Contains(sent[0], "Loki, saison 1") {
		t.Fatalf("requête au fournisseur = %v", sent)
	}
}

// Une série entière déjà dans la liste : ses saisons proposées disent qu'elles
// la remplacent, et l'ajout qui le demande la retire, puis la remet.
func TestProposedSeasonsReplaceTheSeriesTheListHolds(t *testing.T) {
	world := setupAssistant(t)
	seedLokiShow(t)
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(sagaDraft) }
	listAssistantTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		answer := `{"results":[]}`
		if strings.HasSuffix(r.URL.Path, "/search/tv") {
			answer = `{"results":[{"id":84958,"name":"Loki","first_air_date":"2021-06-09","poster_path":"/loki.jpg"}]}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	alice := createTestUser(t, "alice", false, models.Permissions{})
	enableAssistant(t, config.UpdateRequest{})
	list := createList(t, alice, `{"name":"Marvel"}`)
	if rec := addToList(t, alice, list.ID, `{"media_id":30}`); rec.Code != http.StatusOK {
		t.Fatalf("add: %d %s", rec.Code, rec.Body.String())
	}

	var answer models.ListAssistantAnswer
	if err := json.NewDecoder(askAssistant(t, alice, list.ID, askMarvel).Body).Decode(&answer); err != nil {
		t.Fatal(err)
	}
	titles := answer.Sections[0].Titles
	if len(titles) != 3 || !titles[0].ReplacesSeries || !titles[1].ReplacesSeries || titles[0].InList {
		t.Fatalf("titres = %+v : les deux saisons remplacent la série", titles)
	}
	if whole := titles[2]; !whole.InList || whole.ReplacesSeries {
		t.Fatalf("série entière = %+v : déjà dans la liste", whole)
	}

	rec := httptest.NewRecorder()
	AddWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch", strings.NewReader(
		`{"replace_series":true,"sections":[{"name":"Phase 4","items":[
			{"media_id":30,"season_number":1},
			{"tmdb_id":84958,"media_type":"show","title":"Loki","season_number":2}]}]}`)), listParams(list.ID), alice)
	var batch models.WatchListBatch
	if err := json.NewDecoder(rec.Body).Decode(&batch); err != nil || rec.Code != http.StatusOK {
		t.Fatalf("lot : HTTP %d, %v", rec.Code, err)
	}
	if len(batch.ItemIDs) != 2 || len(batch.Replaced) != 1 || batch.Replaced[0].MediaID != 30 {
		t.Fatalf("lot = %+v : la série sort, ses deux saisons entrent", batch)
	}

	body, _ := json.Marshal(batch)
	rec = httptest.NewRecorder()
	UndoWatchListBatch(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/batch/undo", strings.NewReader(string(body))),
		listParams(list.ID), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("annulation : HTTP %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	GetWatchList(rec, httptest.NewRequest(http.MethodGet, "/api/lists/x", nil), listParams(list.ID), alice)
	var detail models.WatchListDetail
	if err := json.NewDecoder(rec.Body).Decode(&detail); err != nil {
		t.Fatal(err)
	}
	if len(detail.Items) != 1 || detail.Items[0].SeasonNumber != 0 || detail.Items[0].MediaID != 30 {
		t.Fatalf("après annulation = %+v : la série entière est revenue seule", detail.Items)
	}
}
