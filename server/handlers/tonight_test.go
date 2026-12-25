package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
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

func readTonight(t *testing.T, recorder *httptest.ResponseRecorder) *tonightIdea {
	t.Helper()
	var answer tonightResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &answer); err != nil || recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	return answer.Idea
}

func TestTonightGoesFromOneIdeaToTheNextThenToNone(t *testing.T) {
	seedTonight(t)
	recorder := httptest.NewRecorder()
	GetTonight(recorder, httptest.NewRequest(http.MethodGet, "/api/tonight", nil), nil, 1)
	idea := readTonight(t, recorder)
	titles := map[string]bool{}
	for idea != nil {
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
		body, _ := json.Marshal(tonightNextRequest{MediaID: idea.Media.ID})
		recorder = httptest.NewRecorder()
		NextTonight(recorder, httptest.NewRequest(http.MethodPost, "/api/tonight/next", strings.NewReader(string(body))), nil, 1)
		idea = readTonight(t, recorder)
	}
	if len(titles) != 2 {
		t.Errorf("proposés : %v", titles)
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
	var sent sentMessages
	subscribePhone(t, "new_request")
	if err := announceTonight(now, sent.send); err != nil || len(sent.messages) != 0 {
		t.Fatalf("sans l'avoir demandée : %v, %v", sent.messages, err)
	}
	subscribePhone(t, "tonight_idea")
	for range 2 {
		if err := announceTonight(now, sent.send); err != nil {
			t.Fatal(err)
		}
	}
	if len(sent.messages) != 1 {
		t.Fatalf("%d notifications", len(sent.messages))
	}
	idea, err := tonightFor(1, parental.Limit{}, mediaLanguage{code: "en"}, now)
	if err != nil || idea == nil {
		t.Fatalf("%v, %v", idea, err)
	}
	// Le téléphone est en anglais ; le film est celui de l'accueil.
	message := sent.messages[0]
	if message.Kind != push.KindTonightIdea || message.Title != "An idea for tonight" ||
		message.Body != idea.Media.Title+", because you watched Les Marées noires" ||
		message.TMDBID != idea.Media.TMDBID || message.PosterPath == nil {
		t.Errorf("message = %+v", message)
	}
}
