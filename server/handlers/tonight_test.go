package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/parental"
	"project-player/server/push"
)

// seedTonight : léa a vu « Les Marées noires », et le serveur a deux autres
// thrillers, dont un en deux fichiers.
func seedTonight(t *testing.T) {
	t.Helper()
	seedPushUser(t, false, false)
	for _, query := range []string{
		`INSERT INTO medias (id, type, title, file_path, poster_url, tmdb_id) VALUES
			(1, 'movie', 'Les Marées noires', '/f/1.mkv', 'https://image.tmdb.org/t/p/w500/un.jpg', 101),
			(2, 'movie', 'Le Dernier Phare', '/f/2.mkv', 'https://image.tmdb.org/t/p/w500/deux.jpg', 102),
			(3, 'movie', 'Le Dernier Phare', '/f/3.mkv', 'https://image.tmdb.org/t/p/w500/deux.jpg', 102),
			(4, 'movie', 'Station Borée', '/f/4.mkv', 'https://image.tmdb.org/t/p/w500/trois.jpg', 104)`,
		`INSERT INTO media_genres (media_id, genre_id) VALUES (1, 53), (2, 53), (3, 53), (4, 53)`,
		`INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished) VALUES (1, 1, 60, 1)`,
	} {
		if _, err := database.DB.Exec(query); err != nil {
			t.Fatal(err)
		}
	}
}

func readTonight(t *testing.T, recorder *httptest.ResponseRecorder) tonightResponse {
	t.Helper()
	var answer tonightResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &answer); err != nil || recorder.Code != http.StatusOK || answer.Ideas == nil {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	return answer
}

func nextTonight(t *testing.T, body tonightNextRequest) tonightResponse {
	t.Helper()
	raw, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	recorder := httptest.NewRecorder()
	NextTonight(recorder, httptest.NewRequest(http.MethodPost, "/api/tonight/next", strings.NewReader(string(raw))), nil, 1)
	return readTonight(t, recorder)
}

// Une app d'avant ne lit que « idea », et passe d'un film au suivant.
func TestTonightGoesFromOneIdeaToTheNextThenToNone(t *testing.T) {
	seedTonight(t)
	recorder := httptest.NewRecorder()
	GetTonight(recorder, httptest.NewRequest(http.MethodGet, "/api/tonight", nil), nil, 1)
	answer := readTonight(t, recorder)
	if len(answer.Ideas) != 2 {
		t.Fatalf("%d idées", len(answer.Ideas))
	}
	titles := map[string]bool{}
	for answer.Idea != nil {
		idea := answer.Idea
		if titles[idea.Media.Title] {
			t.Fatalf("« %s » proposé deux fois", idea.Media.Title)
		}
		titles[idea.Media.Title] = true
		if idea.Because != "Les Marées noires" || len(idea.Genres) != 1 {
			t.Errorf("idée = %+v", idea)
		}
		if idea.Media.Title == "Le Dernier Phare" && len(idea.Media.Versions) != 2 {
			t.Errorf("%d versions", len(idea.Media.Versions))
		}
		answer = nextTonight(t, tonightNextRequest{MediaID: idea.Media.ID})
	}
	if len(titles) != 2 || len(answer.Ideas) != 0 {
		t.Errorf("proposés : %v, reste %d", titles, len(answer.Ideas))
	}
}

func TestAShowAlreadySeenJoinsTheHistoryWithAllItsEpisodes(t *testing.T) {
	seedTonight(t)
	if _, err := database.DB.Exec(`INSERT INTO medias (id, type, title, poster_url, tmdb_id, parent_id) VALUES
		(20, 'show', 'Borée', '/p.jpg', 900, NULL), (21, 'season', 'Saison 1', '', 0, 20),
		(22, 'episode', 'Un', '', 0, 21), (23, 'episode', 'Deux', '', 0, 21)`); err != nil {
		t.Fatal(err)
	}
	recorder := httptest.NewRecorder()
	GetTonight(recorder, httptest.NewRequest(http.MethodGet, "/api/tonight", nil), nil, 1)
	answer := readTonight(t, recorder)
	if len(answer.Ideas) != 3 || answer.Ideas[1].Media.ID != 20 || answer.Idea.Media.Type != models.TypeMovie {
		t.Fatalf("réponse = %+v", answer)
	}
	answer = nextTonight(t, tonightNextRequest{MediaID: 20, Seen: true})
	for _, idea := range answer.Ideas {
		if idea.Media.ID == 20 {
			t.Error("la série vue est encore proposée")
		}
	}
	var seen int
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM progressions WHERE user_id = 1 AND is_finished = 1 AND media_id IN (22, 23)`).Scan(&seen); err != nil || seen != 2 {
		t.Errorf("%d épisodes vus, %v", seen, err)
	}
}

func TestTonightNextNeedsTheFilmShown(t *testing.T) {
	seedTonight(t)
	recorder := httptest.NewRecorder()
	NextTonight(recorder, httptest.NewRequest(http.MethodPost, "/api/tonight/next", strings.NewReader(`{}`)), nil, 1)
	if recorder.Code != http.StatusBadRequest {
		t.Errorf("HTTP %d", recorder.Code)
	}
}

// L'heure des essais : un soir, sans notification récente.
func tonightAt(day int) time.Time {
	return time.Date(2026, 12, day, 19, 30, 0, 0, time.Local)
}

// announceAt passe à cette heure-là, que la cloche lit aussi.
func announceAt(t *testing.T, now time.Time) {
	t.Helper()
	before := notices.Now
	notices.Now = func() time.Time { return now }
	defer func() { notices.Now = before }()
	if err := announceTonight(now); err != nil {
		t.Fatal(err)
	}
}

func TestTheEveningNotificationIsTheFirstIdeaOfTheHomePage(t *testing.T) {
	seedTonight(t)
	now := tonightAt(1)
	sent := captureNotices(t)
	subscribePhone(t, "new_request")
	announceAt(t, now)
	if len(sent.messages) != 0 {
		t.Fatalf("sans l'avoir demandée : %v", sent.messages)
	}
	// Demandée ensuite, elle n'attend pas le tour qu'elle n'a pas pris.
	subscribePhone(t, "tonight_idea")
	announceAt(t, now)
	if len(sent.messages) != 1 {
		t.Fatalf("%d notifications", len(sent.messages))
	}
	home, err := tonightFor(1, parental.Limit{}, mediaLanguage{code: "en"}, now)
	if err != nil || len(home) != 2 {
		t.Fatalf("%v, %v", home, err)
	}
	// Le téléphone est en anglais.
	message := sent.messages[0]
	if message.Kind != push.KindTonightIdea || message.Title != "An idea for tonight" ||
		message.Body != home[0].Media.Title+", because you watched Les Marées noires" ||
		message.TMDBID != home[0].Media.TMDBID || message.MediaType != "movie" ||
		message.Route != notify.RouteTitle || message.PosterPath == nil {
		t.Errorf("message = %+v", message)
	}
}

func TestTheEveningNotificationOnlyComesNowAndThen(t *testing.T) {
	seedTonight(t)
	sent := captureNotices(t)
	subscribePhone(t, "tonight_idea")
	last, count := 0, 0
	for day := 1; day <= 28; day++ {
		// Chaque minute de la soirée, comme RunTonight.
		for minute := range 3 {
			announceAt(t, tonightAt(day).Add(time.Duration(minute)*time.Minute))
		}
		if len(sent.messages) == count {
			continue
		}
		if len(sent.messages) != count+1 {
			t.Fatalf("%d notifications le même soir", len(sent.messages)-count)
		}
		count++
		if gap := day - last; last != 0 && (gap < tonightMinDays || gap > tonightMaxDays) {
			t.Errorf("%d jours entre deux idées", gap)
		}
		last = day
	}
	if count < 4 {
		t.Errorf("%d idées en quatre semaines", count)
	}
}

// Une notification vient de sonner : l'idée laisse passer deux heures.
func TestTheEveningNotificationWaitsAfterAnother(t *testing.T) {
	seedTonight(t)
	sent := captureNotices(t)
	subscribePhone(t, "tonight_idea")
	now := tonightAt(1)
	before := notices.Now
	notices.Now = func() time.Time { return now }
	t.Cleanup(func() { notices.Now = before })
	if _, err := database.DB.Exec(`UPDATE push_subscriptions SET follows_account = 1`); err != nil {
		t.Fatal(err)
	}
	if _, err := database.DB.Exec(`UPDATE notification_groups SET kinds = '{"tonight_idea":true}'`); err != nil {
		t.Fatal(err)
	}
	other := notify.Rights()
	other.UserID = 1
	notices.Post(other)
	if len(sent.messages) != 1 {
		t.Fatalf("%d notifications", len(sent.messages))
	}
	announceAt(t, now.Add(tonightRest-time.Minute))
	if len(sent.messages) != 1 {
		t.Fatal("l'idée s'est ajoutée à la notification qui venait de sonner")
	}
	announceAt(t, now.Add(tonightRest))
	if len(sent.messages) != 2 {
		t.Error("l'idée n'est jamais partie")
	}
}

// Un téléphone qui suit trois comptes n'annonce que l'idée de celui qu'il montre.
func TestTheEveningNotificationIsForTheAccountOnScreen(t *testing.T) {
	for _, current := range []bool{true, false} {
		seedTonight(t)
		sent := captureNotices(t)
		device := phone("tonight_idea")
		device.CurrentAccount = &current
		if recorder := pushCall(t, savePush, http.MethodPut, device); recorder.Code != http.StatusNoContent {
			t.Fatalf("HTTP %d", recorder.Code)
		}
		announceAt(t, tonightAt(1))
		if got := len(sent.messages) == 1; got != current {
			t.Errorf("compte ouvert %v : %d notifications", current, len(sent.messages))
		}
	}
}
