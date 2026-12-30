package handlers

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/ttlcache"

	"github.com/julienschmidt/httprouter"
)

// La saga dans la recherche, et ce que l'assistant ajoute autour (ADR
// 2026-12-30-fytroz-la-saga-dans-la-recherche).

// potterPage est la saga telle que TMDB la rend : dans le désordre, avec un
// film sans date.
const potterPage = `{"id":1241,"name":"Harry Potter - Saga","overview":"Un sorcier.","poster_path":"/p.jpg","backdrop_path":"/b.jpg","parts":[
	{"id":672,"title":"La Chambre des secrets","release_date":"2002-11-13"},
	{"id":999,"title":"Le film annoncé","release_date":""},
	{"id":12445,"title":"Les Reliques de la mort","release_date":"2011-07-12"},
	{"id":671,"title":"À l'école des sorciers","release_date":"2001-11-16"}]}`

// setupCollections branche un TMDB qui connaît deux sagas, sur une base qui a
// deux films de l'une et un film de l'autre.
func setupCollections(t *testing.T, tmdbAnswers map[string]string) {
	t.Helper()
	previous := collectionTMDBClient
	collectionInfos = ttlcache.New[models.CollectionInfo](time.Hour, 16)
	collectionSearches = ttlcache.New[[]models.CollectionInfo](time.Hour, 16)
	collectionKnown = ttlcache.New[[]models.CollectionInfo](time.Hour, 16)
	t.Cleanup(func() { collectionTMDBClient = previous })
	collectionTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		key := r.URL.Path[strings.Index(r.URL.Path, "/3")+2:]
		if query := r.URL.Query().Get("query"); query != "" {
			key += "?" + query
		}
		status, answer := http.StatusNotFound, `{}`
		if strings.HasPrefix(key, "/search/") {
			status, answer = http.StatusOK, `{"results":[]}`
		}
		if known, ok := tmdbAnswers[key]; ok {
			status, answer = http.StatusOK, known
		}
		return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	for _, stmt := range []string{
		`INSERT INTO medias (id, type, title, file_path, tmdb_id) VALUES
			(501, 'movie', 'Harry Potter à l''école des sorciers', '/hp1.mkv', 671),
			(502, 'movie', 'Harry Potter et la Chambre des secrets', '/hp2.mkv', 672),
			(503, 'movie', 'La Mémoire dans la peau', '/b1.mkv', 2501),
			(504, 'movie', 'Sans saga', '/x.mkv', 77)`,
		`INSERT INTO title_traits (media_type, tmdb_id, traits) VALUES
			('movie', 671, '{"collection":1241}'), ('movie', 672, '{"collection":1241}'),
			('movie', 2501, '{"collection":31562}'), ('movie', 77, '{}')`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
}

func searchCollections(t *testing.T, query string, userID int) []models.CollectionMatch {
	t.Helper()
	code, body := call(SearchCollections, http.MethodGet, "/api/collections?query="+strings.ReplaceAll(query, " ", "+"), "", nil, userID)
	if code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", code, body)
	}
	var answer models.CollectionSearch
	if err := json.Unmarshal([]byte(body), &answer); err != nil {
		t.Fatal(err)
	}
	return answer.Collections
}

func collectionDetails(t *testing.T, id, userID int) models.CollectionDetails {
	t.Helper()
	code, body := call(GetCollectionDetails, http.MethodGet, "/", "",
		httprouter.Params{{Key: "id", Value: fmt.Sprint(id)}}, userID)
	if code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", code, body)
	}
	var details models.CollectionDetails
	if err := json.Unmarshal([]byte(body), &details); err != nil {
		t.Fatal(err)
	}
	return details
}

func TestASagaIsInReleaseOrder(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, map[string]string{"/collection/1241": potterPage})

	var order []int
	for _, part := range collectionDetails(t, 1241, world.parent).Parts {
		order = append(order, part.TMDBID)
	}
	if fmt.Sprint(order) != "[671 672 12445 999]" {
		t.Fatalf("ordre = %v : du plus ancien au plus récent, le film sans date à la fin", order)
	}
}

func TestASearchFindsTheSagaOfItsFilms(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, map[string]string{
		"/collection/1241": potterPage,
		// Le nom de la saga, que ses films ne portent pas.
		"/search/collection?bourne": `{"results":[{"id":5,"name":"Bourne inconnu"},{"id":31562,"name":"Jason Bourne - Saga"}]}`,
		"/search/collection?dune":   `{"results":[{"id":9,"name":"Dune - Saga","poster_path":"/d.jpg"}]}`,
	})

	// Une recherche en cours de frappe, que TMDB ne comprend pas encore.
	for _, query := range []string{"harry", "Harry Pot", "chambre des secrets"} {
		found := searchCollections(t, query, world.parent)
		if len(found) != 1 || found[0].ID != 1241 || found[0].Name != "Harry Potter - Saga" || found[0].Owned != 2 {
			t.Fatalf("%q = %+v : la saga Harry Potter, deux films sur le serveur", query, found)
		}
	}
	if found := searchCollections(t, "bourne", world.parent); len(found) != 1 || found[0].ID != 31562 || found[0].Owned != 1 {
		t.Fatalf("bourne = %+v : la seule saga dont le serveur a un film", found)
	}
	// Rien sur le serveur : la saga reste ouverte à qui peut demander ses films.
	if found := searchCollections(t, "dune", world.parent); len(found) != 1 || found[0].ID != 9 || found[0].Owned != 0 {
		t.Fatalf("dune = %+v", found)
	}
	if found := searchCollections(t, "h", world.parent); len(found) != 0 {
		t.Fatalf("une lettre = %+v : rien", found)
	}
	noRequest := createTestUser(t, "lea", false, models.Permissions{})
	if found := searchCollections(t, "dune", noRequest); len(found) != 0 {
		t.Fatalf("dune sans droit de demander = %+v : un titre absent n'y mène nulle part", found)
	}
}

func TestAChildFindsNoSagaOfHiddenFilms(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, map[string]string{
		"/collection/1241":        potterPage,
		"/search/collection?dune": `{"results":[{"id":9,"name":"Dune - Saga","poster_path":"/d.jpg"}]}`,
	})
	for _, query := range []string{"harry", "dune"} {
		if found := searchCollections(t, query, world.child); len(found) != 0 {
			t.Fatalf("%s = %+v : ces films ne sont pas de son âge", query, found)
		}
	}
	// Un seul film pour l'enfant : la saga paraît, et ne compte que lui.
	if _, err := database.DB.Exec(`INSERT INTO title_ages (media_type, tmdb_id, min_age) VALUES ('movie', 671, 0)`); err != nil {
		t.Fatal(err)
	}
	if found := searchCollections(t, "harry", world.child); len(found) != 1 || found[0].Owned != 1 {
		t.Fatalf("harry = %+v : un film visible", found)
	}
}

const potterDraft = `{"reply":"Le monde des sorciers.","sections":[
	{"name":"Films dérivés","titles":[
		{"title":"The Secrets of Dumbledore","year":2022,"type":"movie"},
		{"title":"Fantastic Beasts","year":2016,"type":"movie"},
		{"title":"Chamber of Secrets","year":2002,"type":"movie"}]},
	{"name":"Inventés","titles":[{"title":"Un film inventé","year":2012,"type":"movie"}]},
	{"name":"Séries","titles":[{"title":"Wizards of Baking","year":2024,"type":"tv","season":1}]}]}`

func TestTheAssistantCompletesASagaForEveryone(t *testing.T) {
	world := setupAssistant(t)
	setupCollections(t, map[string]string{"/collection/1241": potterPage})
	world.provider = func(string, string) (int, string) { return 200, assistantCompletion(potterDraft) }
	listAssistantTMDBClient = &http.Client{Transport: tmdbRoundTrip(func(r *http.Request) (*http.Response, error) {
		answer := `{"results":[]}`
		switch r.URL.Query().Get("query") {
		case "The Secrets of Dumbledore":
			answer = `{"results":[{"id":338953,"title":"Les Secrets de Dumbledore","release_date":"2022-04-06"}]}`
		case "Fantastic Beasts":
			answer = `{"results":[{"id":259316,"title":"Les Animaux fantastiques","release_date":"2016-11-16","poster_path":"/f.jpg"}]}`
		case "Chamber of Secrets":
			answer = `{"results":[{"id":672,"title":"La Chambre des secrets","release_date":"2002-11-13"}]}`
		case "Wizards of Baking":
			answer = `{"results":[{"id":266508,"name":"Wizards of Baking","first_air_date":"2024-11-14"}]}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(answer))}, nil
	})}
	alice := createTestUser(t, "alice", false, models.Permissions{})
	bob := createTestUser(t, "bob", false, models.Permissions{})
	enableAssistant(t, config.UpdateRequest{})
	if _, err := database.DB.Exec(
		`INSERT INTO medias (id, type, title, file_path, tmdb_id) VALUES (600, 'movie', 'Les Animaux fantastiques', '/fb.mkv', 259316)`); err != nil {
		t.Fatal(err)
	}

	if extras := collectionDetails(t, 1241, bob).Extras; len(extras) != 0 {
		t.Fatalf("avant la demande = %+v", extras)
	}
	saga := httprouter.Params{{Key: "id", Value: "1241"}}
	code, body := call(CompleteCollection, http.MethodPost, "/", "", saga, alice)
	if code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", code, body)
	}
	var answer models.CollectionExtras
	if err := json.Unmarshal([]byte(body), &answer); err != nil {
		t.Fatal(err)
	}
	// L'inventé, sa catégorie et le film que la saga a déjà sont écartés ; le
	// reste est dans l'ordre de sortie.
	if len(answer.Extras) != 2 || answer.Remaining != 19 || len(answer.Extras[0].Titles) != 2 ||
		answer.Extras[0].Titles[0].TMDBID != 259316 || answer.Extras[0].Titles[0].LocalID != 600 ||
		answer.Extras[0].Titles[0].Year != "2016" || answer.Extras[0].Titles[1].LocalID != 0 ||
		answer.Extras[1].Name != "Séries" || answer.Extras[1].Titles[0].MediaType != "show" {
		t.Fatalf("réponse = %+v", answer)
	}
	sent := world.sent()
	if len(sent) != 1 || !strings.Contains(sent[0], "Harry Potter - Saga") || strings.Contains(sent[0], "alice") {
		t.Fatalf("requête au fournisseur = %v : la saga, jamais le compte", sent)
	}

	// Bob ouvre la page : la même chose, sans nouvelle demande.
	if extras := collectionDetails(t, 1241, bob).Extras; len(extras) != 2 || extras[0].Titles[0].LocalID != 600 {
		t.Fatalf("la page de bob = %+v", extras)
	}
	if len(world.sent()) != 1 {
		t.Fatal("ouvrir la page a coûté une demande")
	}

	// Une réponse vide n'efface pas ce qu'on avait ; un échec non plus, et il ne
	// compte pas.
	world.provider = func(string, string) (int, string) {
		return 200, assistantCompletion(`{"reply":"Rien d'autre.","sections":[]}`)
	}
	if code, body := call(CompleteCollection, http.MethodPost, "/", "", saga, alice); code != http.StatusOK || !strings.Contains(body, "Animaux") {
		t.Fatalf("HTTP %d : %s", code, body)
	}
	world.provider = func(string, string) (int, string) { return 500, `{}` }
	if code, _ := call(CompleteCollection, http.MethodPost, "/", "", saga, alice); code == http.StatusOK {
		t.Fatal("le fournisseur est en panne, la réponse dit que tout va bien")
	}
	if left, err := listAssistantUsage().Remaining(alice, 20); err != nil || left != 18 {
		t.Fatalf("reste %d (%v) : l'échec ne se compte pas", left, err)
	}
	if extras := collectionDetails(t, 1241, bob).Extras; len(extras) != 2 {
		t.Fatalf("après l'échec = %+v", extras)
	}
}

func TestAChildNeitherAsksNorSeesTheExtrasOfASaga(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, map[string]string{"/collection/1241": potterPage})
	if err := saveCollectionExtras(1241, "fr/fr", []models.CollectionGroup{
		{Name: "Pour tous", Titles: []models.CatalogItem{{TMDBID: 8392, Title: "Totoro", MediaType: "movie"}, {TMDBID: 348, Title: "Alien", MediaType: "movie"}}},
		{Name: "Absents", Titles: []models.CatalogItem{{TMDBID: 1, Title: "Ailleurs", MediaType: "movie"}}},
	}); err != nil {
		t.Fatal(err)
	}
	extras := collectionDetails(t, 1241, world.child).Extras
	if len(extras) != 1 || len(extras[0].Titles) != 1 || extras[0].Titles[0].Title != "Totoro" {
		t.Fatalf("l'enfant voit %+v : seul Totoro est de son âge", extras)
	}
	if len(collectionDetails(t, 1241, world.parent).Extras) != 2 {
		t.Fatal("le parent voit tout")
	}
	code, _ := call(CompleteCollection, http.MethodPost, "/", "", httprouter.Params{{Key: "id", Value: "1241"}}, world.child)
	if code != http.StatusForbidden {
		t.Fatalf("HTTP %d : un profil enfant n'a pas l'assistant", code)
	}
}
