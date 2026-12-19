package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/playbackauth"
)

// weekOf écrit des règles qui valent pour les sept jours.
func weekOf(day string) string {
	return `{"days":[` + strings.Repeat(day+",", 6) + day + `]}`
}

func setupFamily(t *testing.T) (world childWorld, mum int) {
	t.Helper()
	world = setupChildWorld(t)
	mum = createTestUser(t, "maman", false, models.Permissions{})
	if code, _ := setGuardians(t, world.parent, world.child, fmt.Sprintf(`{"guardian_ids":[%d]}`, mum)); code != http.StatusOK {
		t.Fatalf("SetChildGuardians : HTTP %d", code)
	}
	return world, mum
}

func readChildPage(t *testing.T, code int, raw string) childPage {
	t.Helper()
	var page childPage
	if err := json.Unmarshal([]byte(raw), &page); err != nil || code != http.StatusOK {
		t.Fatalf("page de l'enfant : HTTP %d %s", code, raw)
	}
	return page
}

// Tout ce que le parent règle se lit sur la page, et s'applique à l'enfant.
func TestAParentRunsTheirChildFromOnePage(t *testing.T) {
	world, mum := setupFamily(t)
	for _, step := range []struct {
		change AuthenticatedHandle
		media  int
	}{{AddTitleForChild, adultEpisode}, {HideTitleForChild, kidMovie}} {
		if code, body := call(step.change, http.MethodPut, "/", "", childParams(step.media, world.child), mum); code != http.StatusOK {
			t.Fatalf("fiche %d : HTTP %d %s", step.media, code, body)
		}
	}
	stamp := historyStamp(time.Now())
	if _, err := database.DB.Exec(`
		INSERT INTO playback_history (user_id, media_id, media_type, title, started_at, ended_at, watched_seconds)
		VALUES (?, ?, 'movie', 'Totoro', ?, ?, 600)`, world.child, kidMovie, stamp, stamp); err != nil {
		t.Fatal(err)
	}

	code, raw := call(GetChildPage, http.MethodGet, "/", "", idParams(world.child), mum)
	page := readChildPage(t, code, raw)
	if page.Username != "enfant" || page.MaxAge != 10 || page.SelectionOnly || len(page.Guardians) != 1 {
		t.Errorf("profil = %+v", page)
	}
	if len(page.Titles) != 2 || page.Titles[0].Media.Title != "Totoro" || !page.Titles[0].Hidden ||
		page.Titles[1].Media.Title != "Dexter" || page.Titles[1].Hidden || page.Titles[1].By != "maman" || *page.Titles[1].Age != 18 {
		t.Errorf("titres = %+v", page.Titles)
	}
	if len(page.History) != 1 || page.History[0].Title != "Totoro" {
		t.Errorf("historique = %+v", page.History)
	}
	if page.ScreenTime.Over != "" || page.ScreenTime.RemainingSeconds != nil || len(page.ScreenTime.Rules.Days) != 7 {
		t.Errorf("temps d'écran sans règle = %+v", page.ScreenTime)
	}

	// L'accueil de l'enfant annonce l'ajout, pas ce qui est caché.
	_, raw = call(Home, http.MethodGet, "/api/home", "", nil, world.child)
	var home models.HomeResponse
	if err := json.Unmarshal([]byte(raw), &home); err != nil || len(home.AddedForYou) != 1 ||
		home.AddedForYou[0].Media.Title != "Dexter" || home.AddedForYou[0].By != "maman" {
		t.Errorf("« Ajouté pour toi » = %+v, %v", home.AddedForYou, err)
	}
	if strings.Contains(raw, "Totoro") {
		t.Error("le titre caché est encore sur l'accueil")
	}
	if _, raw := call(Home, http.MethodGet, "/api/home", "", nil, mum); strings.Contains(raw, "added_for_you") {
		t.Error("la rangée n'existe que chez un enfant")
	}

	code, raw = call(SetChildView, http.MethodPut, "/", `{"max_age":12,"selection_only":true}`, idParams(world.child), mum)
	if page := readChildPage(t, code, raw); page.MaxAge != 12 || !page.SelectionOnly {
		t.Errorf("après le réglage : %+v", page)
	}
	if _, body := call(GetShows, http.MethodGet, "/api/shows", "", nil, world.child); strings.Contains(body, "Bluey") || !strings.Contains(body, "Dexter") {
		t.Errorf("sélection seulement : %s", body)
	}
	if user, err := LoadUser(world.child); err != nil || !user.ChildSelectionOnly {
		t.Errorf("le compte le dit aussi à l'app : %+v, %v", user, err)
	}
}

func TestOnlyAParentOpensTheChildPage(t *testing.T) {
	world, mum := setupFamily(t)
	rules := weekOf(`{"minutes":60}`)
	for _, tt := range []struct {
		name          string
		handler       AuthenticatedHandle
		body          string
		caller, child int
		want          int
	}{
		{"le propriétaire, sans être parent", GetChildPage, "", world.parent, world.child, http.StatusNotFound},
		{"l'enfant", SetChildScreenTime, rules, world.child, world.child, http.StatusNotFound},
		{"un compte qui n'est pas un enfant", GetChildPage, "", mum, world.parent, http.StatusNotFound},
		{"un réglage par un tiers", SetChildView, `{"max_age":12}`, world.parent, world.child, http.StatusNotFound},
		{"du temps donné par un tiers", GiveChildTime, `{"minutes":30}`, world.parent, world.child, http.StatusNotFound},
		{"retirer le mode enfant", SetChildView, `{"max_age":0}`, mum, world.child, http.StatusBadRequest},
		{"des règles sans jours", SetChildScreenTime, `{}`, mum, world.child, http.StatusBadRequest},
		{"trop de temps d'un coup", GiveChildTime, `{"minutes":600}`, mum, world.child, http.StatusBadRequest},
		{"un corps illisible", SetChildScreenTime, `[`, mum, world.child, http.StatusBadRequest},
	} {
		if code, body := call(tt.handler, http.MethodPut, "/", tt.body, idParams(tt.child), tt.caller); code != tt.want {
			t.Errorf("%s : HTTP %d %s, attendu %d", tt.name, code, body, tt.want)
		}
	}
}

// Le temps écoulé, aucun ticket de lecture ne sort, ceux en circulation
// tombent, et un téléchargement continue. Du temps accordé rouvre tout.
func TestPlaybackStopsWhenTheScreenTimeIsUp(t *testing.T) {
	world, mum := setupFamily(t)
	saved := PlaybackTickets
	t.Cleanup(func() { PlaybackTickets = saved })
	PlaybackTickets = playbackauth.NewStore()
	ticket := func(userID int, purpose string) (int, string) {
		code, raw := call(CreatePlaybackTicket, http.MethodPost, "/", fmt.Sprintf(`{"media_id":%d,"purpose":%q}`, kidMovie, purpose), nil, userID)
		var resp playbackTicketResponse
		_ = json.Unmarshal([]byte(raw), &resp)
		return code, resp.Ticket
	}
	live := func(token string) bool {
		_, ok := PlaybackTickets.Validate(token, kidMovie)
		return ok
	}
	_, watching := ticket(world.child, "")
	_, casting := ticket(world.child, "cast")
	_, downloading := ticket(world.child, "download")
	_, parents := ticket(mum, "")

	stopChildrenOutOfTime()
	if !live(watching) {
		t.Fatal("sans règle, rien ne s'arrête")
	}
	code, raw := call(SetChildScreenTime, http.MethodPut, "/", weekOf(`{"minutes":0}`), idParams(world.child), mum)
	if page := readChildPage(t, code, raw); page.ScreenTime.Over != parental.OverDay {
		t.Fatalf("temps d'écran = %+v", page.ScreenTime)
	}
	stopChildrenOutOfTime()
	if live(watching) || live(casting) {
		t.Error("la lecture et la diffusion continuent")
	}
	if !live(downloading) || !live(parents) {
		t.Error("le téléchargement de l'enfant et la lecture du parent devaient continuer")
	}
	for purpose, want := range map[string]int{"": http.StatusLocked, "cast": http.StatusLocked, "download": http.StatusOK} {
		if code, _ := ticket(world.child, purpose); code != want {
			t.Errorf("ticket %q : HTTP %d, attendu %d", purpose, code, want)
		}
	}
	_, raw = call(GetMyScreenTime, http.MethodGet, "/", "", nil, world.child)
	var mine parental.ScreenTime
	if err := json.Unmarshal([]byte(raw), &mine); err != nil || mine.Over != parental.OverDay || mine.RemainingSeconds == nil || *mine.RemainingSeconds != 0 {
		t.Errorf("ce que lit l'enfant : %s, %v", raw, err)
	}

	code, raw = call(GiveChildTime, http.MethodPost, "/", `{"minutes":30}`, idParams(world.child), mum)
	if page := readChildPage(t, code, raw); page.ScreenTime.Over != "" || page.ScreenTime.FreeUntil == nil {
		t.Errorf("trente minutes de plus : %+v", page.ScreenTime)
	}
	if code, _ := ticket(world.child, ""); code != http.StatusOK {
		t.Errorf("lecture après trente minutes accordées : HTTP %d", code)
	}
}
