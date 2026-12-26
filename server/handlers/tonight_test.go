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

func TestTheEveningNotificationGoesOnceToThePhonesThatAskedForIt(t *testing.T) {
	seedTonight(t)
	now := time.Now()
	sent := captureNotices(t)
	subscribePhone(t, "new_request")
	if err := announceTonight(now.AddDate(0, 0, -1)); err != nil || len(sent.messages) != 0 {
		t.Fatalf("sans l'avoir demandée : %v, %v", sent.messages, err)
	}
	subscribePhone(t, "tonight_idea")
	for range 2 {
		if err := announceTonight(now); err != nil {
			t.Fatal(err)
		}
	}
	if len(sent.messages) != 1 {
		t.Fatalf("%d notifications", len(sent.messages))
	}
	ideas, err := tonightFor(1, parental.Limit{}, mediaLanguage{code: "en"}, now)
	if err != nil || len(ideas) != 2 {
		t.Fatalf("%v, %v", ideas, err)
	}
	// Le téléphone est en anglais ; les titres sont ceux de l'accueil.
	message := sent.messages[0]
	if message.Kind != push.KindTonightIdea || message.Title != "Ideas for tonight" ||
		message.Body != ideas[0].Media.Title+" or "+ideas[1].Media.Title ||
		message.TMDBID != ideas[0].Media.TMDBID || message.PosterPath == nil {
		t.Errorf("message = %+v", message)
	}
}
