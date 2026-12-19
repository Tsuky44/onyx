package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/playbackauth"

	"github.com/julienschmidt/httprouter"
)

// childWorld : un parent propriétaire, un profil enfant de 10 ans, et une
// bibliothèque où chaque titre pour l'enfant a son pendant pour adultes.
type childWorld struct {
	parent, child int
}

const (
	kidMovie, adultMovie, unratedMovie = 10, 11, 12
	kidShow, adultShow                 = 20, 30
	kidEpisode, adultEpisode           = 22, 32
)

func setupChildWorld(t *testing.T) childWorld {
	t.Helper()
	setupAuthDB(t)
	world := childWorld{
		parent: createTestUser(t, "parent", true, models.AllPermissions()),
		child:  createTestUser(t, "enfant", false, models.DefaultPermissions()),
	}
	for _, stmt := range []string{
		fmt.Sprintf(`UPDATE users SET child_max_age = 10 WHERE id = %d`, world.child),
		`INSERT INTO medias (id, type, title, file_path, duration, tmdb_id) VALUES
			(10, 'movie', 'Totoro', '/films/totoro.mkv', 5000, 8392),
			(11, 'movie', 'Alien', '/films/alien.mkv', 7000, 348),
			(12, 'movie', 'Inconnu', '/films/inconnu.mkv', 6000, 999)`,
		`INSERT INTO medias (id, type, title, tmdb_id) VALUES (20, 'show', 'Bluey', 82728), (30, 'show', 'Dexter', 1405)`,
		`INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (21, 'season', 'S1', 20, 1), (31, 'season', 'S1', 30, 1)`,
		`INSERT INTO medias (id, type, title, parent_id, season_number, episode_number, file_path, duration) VALUES
			(22, 'episode', 'Le jeu', 21, 1, 1, '/series/bluey/1.mkv', 400),
			(32, 'episode', 'Dexter 1', 31, 1, 1, '/series/dexter/1.mkv', 3000)`,
		`INSERT INTO title_ages (media_type, tmdb_id, min_age) VALUES
			('movie', 8392, 0), ('movie', 348, 16), ('movie', 999, NULL), ('show', 82728, 0), ('show', 1405, 18)`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatalf("%s: %v", stmt, err)
		}
	}
	return world
}

// call lance un handler au nom d'un compte et rend le code et le corps.
func call(handler AuthenticatedHandle, method, target, body string, ps httprouter.Params, userID int) (int, string) {
	rec := httptest.NewRecorder()
	handler(rec, httptest.NewRequest(method, target, strings.NewReader(body)), ps, userID)
	return rec.Code, rec.Body.String()
}

// Aucune réponse du catalogue ne nomme à l'enfant un titre qui n'est pas de
// son âge, ni un titre dont l'âge est inconnu. Le parent, lui, voit tout.
func TestTheCatalogueOfAChildNamesOnlyTheirTitles(t *testing.T) {
	world := setupChildWorld(t)
	// L'enfant a commencé les deux épisodes avant que le profil ne change.
	for _, userID := range []int{world.parent, world.child} {
		for _, id := range []int{kidMovie, adultMovie, kidEpisode, adultEpisode} {
			if _, err := database.DB.Exec(`INSERT INTO progressions (user_id, media_id, current_position_seconds) VALUES (?, ?, 300)`, userID, id); err != nil {
				t.Fatal(err)
			}
		}
	}
	for name, handler := range map[string]AuthenticatedHandle{"home": Home, "movies": GetMovies, "shows": GetShows} {
		code, body := call(handler, http.MethodGet, "/api/"+name, "", nil, world.child)
		if code != http.StatusOK {
			t.Fatalf("%s : HTTP %d %s", name, code, body)
		}
		for _, hidden := range []string{"Alien", "Inconnu", "Dexter"} {
			if strings.Contains(body, hidden) {
				t.Errorf("%s montre %s à l'enfant", name, hidden)
			}
		}
		if !strings.Contains(body, "Totoro") && !strings.Contains(body, "Bluey") {
			t.Errorf("%s ne montre rien à l'enfant : %s", name, body)
		}
		_, full := call(handler, http.MethodGet, "/api/"+name, "", nil, world.parent)
		if !strings.Contains(full, "Alien") && !strings.Contains(full, "Dexter") {
			t.Errorf("%s cache des titres au parent : %s", name, full)
		}
	}
	code, body := call(GetLibraryTMDBIndex, http.MethodGet, "/", "", nil, world.child)
	if code != http.StatusOK || strings.Contains(body, `"348"`) || !strings.Contains(body, `"8392"`) {
		t.Errorf("index TMDB de l'enfant : HTTP %d %s", code, body)
	}
}

func TestANamedTitleIsNotFoundForAChild(t *testing.T) {
	world := setupChildWorld(t)
	childToken, parentToken := createTestSession(t, world.child), createTestSession(t, world.parent)
	status := func(id int, token string) int {
		called := false
		rec := httptest.NewRecorder()
		RequireVisibleMedia(okHandler(&called))(rec, authedRequest(http.MethodGet, "/", "", token), idParams(id))
		if called != (rec.Code == http.StatusOK) {
			t.Fatalf("fiche %d : handler appelé = %v, HTTP %d", id, called, rec.Code)
		}
		return rec.Code
	}
	for _, id := range []int{kidMovie, kidShow, kidEpisode} {
		if code := status(id, childToken); code != http.StatusOK {
			t.Errorf("fiche %d de l'enfant : HTTP %d", id, code)
		}
	}
	for _, id := range []int{adultMovie, unratedMovie, adultShow, adultEpisode, 404} {
		if code := status(id, childToken); code != http.StatusNotFound {
			t.Errorf("fiche %d cachée à l'enfant : HTTP %d", id, code)
		}
	}
	if code := status(adultMovie, parentToken); code != http.StatusOK {
		t.Errorf("fiche du parent : HTTP %d", code)
	}

	called := false
	rec := httptest.NewRecorder()
	RefuseChild(okHandler(&called))(rec, authedRequest(http.MethodPost, "/", "", childToken), nil)
	if called || rec.Code != http.StatusForbidden {
		t.Errorf("RefuseChild : appelé = %v, HTTP %d", called, rec.Code)
	}
}

// Sans ticket, rien ne se lit : c'est là que la limite tient même pour un
// identifiant deviné.
func TestAChildGetsNoTicketForAnAdultTitle(t *testing.T) {
	world := setupChildWorld(t)
	saved := PlaybackTickets
	t.Cleanup(func() { PlaybackTickets = saved })
	PlaybackTickets = playbackauth.NewStore()

	ask := func(userID, mediaID int, purpose string) (int, playbackTicketResponse) {
		t.Helper()
		code, body := call(CreatePlaybackTicket, http.MethodPost, "/api/playback/tickets",
			fmt.Sprintf(`{"media_id":%d,"purpose":%q}`, mediaID, purpose), nil, userID)
		var resp playbackTicketResponse
		if code < 300 {
			if err := json.Unmarshal([]byte(body), &resp); err != nil {
				t.Fatal(err)
			}
		}
		return code, resp
	}
	if code, _ := ask(world.child, adultEpisode, ""); code != http.StatusNotFound {
		t.Fatalf("ticket d'un épisode pour adultes : HTTP %d", code)
	}
	code, kid := ask(world.child, kidEpisode, "")
	if code >= 300 || kid.Ticket == "" {
		t.Fatalf("ticket de l'enfant : HTTP %d", code)
	}

	// L'âge part avec un téléchargement, pour que l'app le garde hors ligne.
	if _, resp := ask(world.parent, adultEpisode, "download"); resp.MinAge == nil || *resp.MinAge != 18 {
		t.Errorf("âge du téléchargement = %v, attendu 18", resp.MinAge)
	}
	if _, resp := ask(world.parent, unratedMovie, "download"); resp.MinAge != nil {
		t.Errorf("un âge inconnu ne s'invente pas : %d", *resp.MinAge)
	}

	// Le titre est classé pour adultes pendant la lecture : elle s'arrête au
	// renouvellement du ticket.
	if code, body := call(SetTitleAge, http.MethodPut, "/", `{"manual_age":16}`, idParams(kidShow), world.parent); code != http.StatusOK {
		t.Fatalf("SetTitleAge : HTTP %d %s", code, body)
	}
	code, _ = call(UpdatePlaybackTicket, http.MethodPut, "/api/playback/tickets", fmt.Sprintf(`{"ticket":%q}`, kid.Ticket), nil, world.child)
	if code != http.StatusNotFound {
		t.Errorf("renouvellement : HTTP %d", code)
	}
	if _, live := PlaybackTickets.Validate(kid.Ticket, kidEpisode); live {
		t.Error("le ticket refusé vit encore")
	}
}

// Une liste partagée par un parent ne montre à l'enfant que ses titres, et son
// résumé ne trahit pas les autres.
func TestASharedListIsCutDownForAChild(t *testing.T) {
	world := setupChildWorld(t)
	mixed := createList(t, world.parent, `{"name":"Dimanche","is_shared":true}`)
	adult := createList(t, world.parent, `{"name":"Frissons","is_shared":true}`)
	for _, add := range []struct {
		list int
		body string
	}{
		{mixed.ID, `{"media_id":10}`}, {mixed.ID, `{"media_id":11}`},
		{mixed.ID, `{"tmdb_id":550,"media_type":"movie","title":"Fight Club"}`}, {adult.ID, `{"media_id":30}`},
	} {
		if rec := addToList(t, world.parent, add.list, add.body); rec.Code != http.StatusOK {
			t.Fatalf("ajout %s : HTTP %d %s", add.body, rec.Code, rec.Body.String())
		}
	}

	code, body := call(GetWatchList, http.MethodGet, "/", "", listParams(mixed.ID), world.child)
	var detail models.WatchListDetail
	if err := json.Unmarshal([]byte(body), &detail); err != nil || code != http.StatusOK {
		t.Fatalf("liste de l'enfant : HTTP %d, %v", code, err)
	}
	if len(detail.Items) != 1 || detail.Items[0].MediaID != kidMovie || detail.ItemCount != 1 || detail.OnServerCount != 1 {
		t.Fatalf("liste de l'enfant = %+v", detail)
	}
	if detail.NextItem == nil || detail.NextItem.MediaID != kidMovie {
		t.Fatalf("prochain titre = %+v", detail.NextItem)
	}

	_, body = call(ListWatchLists, http.MethodGet, "/api/lists", "", nil, world.child)
	var lists models.WatchListsResponse
	if err := json.Unmarshal([]byte(body), &lists); err != nil {
		t.Fatal(err)
	}
	if len(lists.Shared) != 1 || lists.Shared[0].ID != mixed.ID || lists.Shared[0].ItemCount != 1 {
		t.Fatalf("listes partagées = %+v : « Frissons » n'a rien pour lui", lists.Shared)
	}
	if len(lists.Mine) == 0 {
		t.Fatal("ses listes vides restent")
	}

	own := createList(t, world.child, `{"name":"À moi"}`)
	for body, want := range map[string]int{
		`{"media_id":20}`: http.StatusOK,
		`{"media_id":11}`: http.StatusNotFound,
		`{"tmdb_id":550,"media_type":"movie","title":"Fight Club"}`: http.StatusForbidden,
	} {
		if rec := addToList(t, world.child, own.ID, body); rec.Code != want {
			t.Errorf("ajout %s : HTTP %d, attendu %d", body, rec.Code, want)
		}
	}
}

func TestAChildDoesNotJoinAnAdultWatchParty(t *testing.T) {
	world := setupChildWorld(t)
	saved := watchParties
	t.Cleanup(func() { watchParties = saved })
	watchParties = newTestWatchPartyStore()

	join := func(mediaID int) int {
		t.Helper()
		party, err := watchParties.create(&watchPartyMember{ID: fmt.Sprintf("hote-%d", mediaID), UserID: world.parent}, mediaID, 0, true, time.Now())
		if err != nil {
			t.Fatal(err)
		}
		code, _ := call(JoinWatchParty, http.MethodPost, "/", "", httprouter.Params{{Key: "code", Value: party.Code}}, world.child)
		return code
	}
	if code := join(adultMovie); code != http.StatusForbidden {
		t.Errorf("séance pour adultes : HTTP %d", code)
	}
	if code := join(kidMovie); code != http.StatusOK {
		t.Errorf("séance pour l'enfant : HTTP %d", code)
	}
}

// Le mode retire tous les droits sans les oublier, et seul un compte qui gère
// les autres le pose.
func TestChildModeTakesTheRightsAwayAndGivesThemBack(t *testing.T) {
	world := setupChildWorld(t)
	teen := createTestUser(t, "ado", false, models.Permissions{RequestMedia: true, ShareMedia: true})
	admin := createTestUser(t, "admin", false, models.Permissions{ManageUsers: true})

	set := func(caller, target int, body string) int {
		t.Helper()
		code, _ := call(SetChildMode, http.MethodPut, "/", body, idParams(target), caller)
		return code
	}
	load := func(id int) models.User {
		t.Helper()
		user, err := LoadUser(id)
		if err != nil {
			t.Fatal(err)
		}
		return user
	}
	if code := set(world.parent, teen, `{"max_age":12}`); code != http.StatusOK {
		t.Fatalf("pose du mode : HTTP %d", code)
	}
	if user := load(teen); !user.IsChild() || user.ChildMaxAge != 12 || user.Permissions != (models.Permissions{}) {
		t.Fatalf("profil enfant = %+v", user)
	}
	token, called := createTestSession(t, teen), false
	rec := httptest.NewRecorder()
	RequirePermission(models.PermRequestMedia, okHandler(&called))(rec, authedRequest(http.MethodGet, "/", "", token), nil)
	if called {
		t.Error("le catalogue des demandes reste ouvert à l'enfant")
	}
	if code, _ := call(UpdateUserPermissions, http.MethodPut, "/", `{"permissions":{"request_media":true}}`, idParams(teen), world.parent); code != http.StatusConflict {
		t.Errorf("droits d'un profil enfant : HTTP %d", code)
	}

	for _, bad := range []string{`{"max_age":18}`, `{"max_age":-1}`, `non`} {
		if code := set(world.parent, teen, bad); code != http.StatusBadRequest {
			t.Errorf("%s : HTTP %d", bad, code)
		}
	}
	if code := set(world.parent, admin, `{"max_age":12}`); code != http.StatusConflict {
		t.Errorf("un administrateur en profil enfant : HTTP %d", code)
	}
	if code := set(admin, world.parent, `{"max_age":12}`); code != http.StatusForbidden {
		t.Errorf("le propriétaire par un administrateur : HTTP %d", code)
	}

	if code := set(world.parent, teen, `{"max_age":0}`); code != http.StatusOK {
		t.Fatalf("retrait du mode : HTTP %d", code)
	}
	if user := load(teen); user.IsChild() || !user.Permissions.RequestMedia || !user.Permissions.ShareMedia {
		t.Fatalf("droits retrouvés = %+v", user)
	}
}

func TestTheAdministratorRatesATitleTMDBDoesNotKnow(t *testing.T) {
	world := setupChildWorld(t)
	rate := func(body string) (int, string) {
		return call(SetTitleAge, http.MethodPut, "/", body, idParams(unratedMovie), world.parent)
	}
	visible := func() bool {
		_, body := call(GetMovies, http.MethodGet, "/api/movies", "", nil, world.child)
		return strings.Contains(body, "Inconnu")
	}
	if code, body := rate(`{"manual_age":6}`); code != http.StatusOK || strings.TrimSpace(body) != `{"tmdb_age":null,"manual_age":6}` {
		t.Fatalf("HTTP %d %s", code, body)
	}
	if !visible() {
		t.Error("le titre classé reste caché")
	}
	if code, _ := rate(`{"manual_age":null}`); code != http.StatusOK || visible() {
		t.Errorf("HTTP %d : sans choix, l'âge redevient inconnu et le titre se cache", code)
	}
	if code, _ := rate(`{"manual_age":19}`); code != http.StatusBadRequest {
		t.Errorf("âge hors bornes : HTTP %d", code)
	}
}
