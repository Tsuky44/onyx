package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strconv"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// historyPlay est une ligne d'historique écrite à la main. Les champs laissés
// vides sont ceux d'un film sain, regardé dix minutes sur l'ordinateur.
type historyPlay struct {
	user      int
	media     any
	show      any
	title     string
	showTitle string
	device    string
	method    string
	ago       time.Duration
	watched   int
	failed    bool
	buffering any
}

func (fx *activityFixture) play(t *testing.T, p historyPlay) int64 {
	t.Helper()
	if p.user == 0 {
		p.user = 3
	}
	if p.device == "" {
		p.device = "Bureau"
	}
	if p.method == "" {
		p.method = "direct"
	}
	if p.watched == 0 {
		p.watched = 600
	}
	kind := models.TypeMovie
	if p.showTitle != "" {
		kind = models.TypeEpisode
	}
	at := historyStamp(fx.clock.Add(-p.ago))
	res, err := database.DB.Exec(`INSERT INTO playback_history (user_id, media_id, media_type, title, show_id, show_title,
		device_name, play_method, started_at, ended_at, watched_seconds, has_error, buffering_events)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		p.user, p.media, kind, p.title, p.show, p.showTitle, p.device, p.method, at, at, p.watched, p.failed, p.buffering)
	if err != nil {
		t.Fatalf("insert play: %v", err)
	}
	id, _ := res.LastInsertId()
	return id
}

func getHistory(t *testing.T, path string, out any) int {
	t.Helper()
	router := httprouter.New()
	router.GET("/api/admin/history", RequirePermission(models.PermManageUsers, ListPlaybackHistory))
	router.GET("/api/admin/history/:id/title", RequirePermission(models.PermManageUsers, GetHistoryTitleStats))
	router.GET("/api/admin/history-filters", RequirePermission(models.PermManageUsers, GetHistoryFilters))
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, bearerRequest(http.MethodGet, path, "admin-web", nil))
	if rec.Code == http.StatusOK && out != nil {
		if err := json.Unmarshal(rec.Body.Bytes(), out); err != nil {
			t.Fatalf("%s: %v", path, err)
		}
	}
	return rec.Code
}

func historyTitles(entries []HistoryEntry) []string {
	out := []string{}
	for _, e := range entries {
		out = append(out, e.Title)
	}
	return out
}

func TestHistoryFiltersNarrowTheList(t *testing.T) {
	fx := setupActivityTestDB(t)
	insertSession(t, "admin-web", 2)
	fx.play(t, historyPlay{title: "Le Fabuleux Destin d’Amélie Poulain", ago: 10 * 24 * time.Hour})
	fx.play(t, historyPlay{title: "Hello", showTitle: "Severance", device: "Salon", method: "transcode", buffering: 3, ago: 2 * time.Hour})
	fx.play(t, historyPlay{title: "Dune", user: 1, buffering: 0, ago: time.Hour})
	fx.play(t, historyPlay{title: "Coupé", watched: 4, failed: true})
	fx.play(t, historyPlay{title: "Ouvert par erreur", watched: 4})

	since := url.QueryEscape(fx.clock.Add(-7 * 24 * time.Hour).Format(time.RFC3339))
	for name, tc := range map[string]struct {
		query string
		want  []string
	}{
		"tout, échecs compris":   {"", []string{"Coupé", "Dune", "Hello", "Le Fabuleux Destin d’Amélie Poulain"}},
		"période":                {"since=" + since, []string{"Coupé", "Dune", "Hello"}},
		"appareil":               {"device=Salon", []string{"Hello"}},
		"méthode":                {"method=transcode", []string{"Hello"}},
		"compte":                 {"user_id=1", []string{"Dune"}},
		"à problème":             {"issues=1", []string{"Coupé", "Hello"}},
		"titre sans accent":      {"q=amelie+destin", []string{"Le Fabuleux Destin d’Amélie Poulain"}},
		"titre de la série":      {"q=SEVER", []string{"Hello"}},
		"rien que ponctuation":   {"q=%21", []string{}},
		"filtres qui s’ajoutent": {"issues=1&device=Bureau", []string{"Coupé"}},
	} {
		var got []HistoryEntry
		if code := getHistory(t, "/api/admin/history?"+tc.query, &got); code != http.StatusOK {
			t.Fatalf("%s : %d", name, code)
		}
		if titles := historyTitles(got); !slices.Equal(titles, tc.want) {
			t.Errorf("%s : %q, attendu %q", name, titles, tc.want)
		}
	}
	if code := getHistory(t, "/api/admin/history?since=hier", nil); code != http.StatusBadRequest {
		t.Errorf("une date illisible répond %d, attendu 400", code)
	}
}

// La page de l'enfant ne montre que ce qu'il a regardé : un échec de quatre
// secondes ne regarde que l'administrateur.
func TestShortFailuresStayOutOfTheOtherHistories(t *testing.T) {
	fx := setupActivityTestDB(t)
	fx.play(t, historyPlay{title: "Coupé", watched: 4, failed: true})
	entries, err := queryHistory(historyFilter{UserID: 3}, 50, 0)
	if err != nil || len(entries) != 0 {
		t.Fatalf("history = %+v (%v), want none", entries, err)
	}
}

func TestHistoryEntriesSayWhatCanBeOpened(t *testing.T) {
	fx := setupActivityTestDB(t)
	var showID int
	if err := database.DB.QueryRow(`SELECT id FROM medias WHERE type = 'show'`).Scan(&showID); err != nil {
		t.Fatal(err)
	}
	if _, err := database.DB.Exec(`UPDATE medias SET poster_url = '/still.jpg' WHERE id = ?`, fx.episodeID); err != nil {
		t.Fatal(err)
	}
	fx.play(t, historyPlay{title: "Retiré", showTitle: "Partie", show: 9999})
	fx.play(t, historyPlay{title: "Dune", media: fx.movieID})
	fx.play(t, historyPlay{title: "Hello", media: fx.episodeID, show: showID, showTitle: "Severance", buffering: 0})

	entries, err := queryHistory(historyFilter{Failures: true}, 50, 0)
	if err != nil || len(entries) != 3 {
		t.Fatalf("history = %+v (%v)", entries, err)
	}
	episode, movie, gone := entries[0], entries[1], entries[2]
	if episode.ShowID != showID || episode.StillURL != "/still.jpg" || episode.PosterURL != "/sev.jpg" {
		t.Errorf("épisode : %+v", episode)
	}
	if episode.Buffering == nil || *episode.Buffering != 0 {
		t.Errorf("aucune coupure doit se dire, pas se taire : %v", episode.Buffering)
	}
	if movie.ShowID != 0 || movie.StillURL != "" || movie.PosterURL != "/dune.jpg" || movie.Buffering != nil {
		t.Errorf("film : %+v", movie)
	}
	if gone.ShowID != 0 || gone.MediaID != 0 {
		t.Errorf("un titre retiré ne s'ouvre pas : %+v", gone)
	}
}

func TestHistoryKeepsHowAPlayWentOnceItsLogIsGone(t *testing.T) {
	fx := setupActivityTestDB(t)
	insertSession(t, "lea-tv", 3)
	id := fx.play(t, historyPlay{title: "Dune", media: fx.movieID})
	send := func(payload map[string]any) {
		t.Helper()
		payload["history_id"] = id
		if rec := postLogs(t, "lea-tv", payload); rec.Code != http.StatusOK {
			t.Fatalf("journal : %d %s", rec.Code, rec.Body)
		}
	}
	send(map[string]any{"stats": map[string]any{"sample_count": 12, "buffering_events": 2}})
	// Un envoi sans mesures garde celles d'avant ; un relevé vide n'en est pas un.
	send(map[string]any{"lines": []map[string]any{{"level": "error", "message": "coupé"}}})
	send(map[string]any{
		"lines": []map[string]any{{"level": "error", "message": "coupé"}},
		"stats": map[string]any{"sample_count": 0, "buffering_events": 0},
	})
	if _, err := database.DB.Exec(`DELETE FROM playback_logs`); err != nil {
		t.Fatal(err)
	}
	entries, err := queryHistory(historyFilter{Issues: true}, 50, 0)
	if err != nil || len(entries) != 1 {
		t.Fatalf("history = %+v (%v)", entries, err)
	}
	if e := entries[0]; !e.HasError || e.Buffering == nil || *e.Buffering != 2 {
		t.Errorf("état perdu avec le journal : %+v", e)
	}
}

func TestHistoryMarksThePlayStillRunning(t *testing.T) {
	fx := setupActivityTestDB(t)
	report := func(event string, position int) {
		t.Helper()
		if err := playbackActivity.report(sessionKey("lea-tv"), 3, "lea", sessionClient{device: "Salon"}, PlaybackReport{
			MediaID: fx.movieID, Event: event, Position: position, Duration: 9000, PlayMethod: "direct",
		}); err != nil {
			t.Fatal(err)
		}
	}
	active := func() bool {
		t.Helper()
		entries, err := queryHistory(historyFilter{}, 50, 0)
		if err != nil || len(entries) != 1 {
			t.Fatalf("history = %+v (%v)", entries, err)
		}
		return entries[0].Active
	}
	report("start", 0)
	for i := 1; i <= 4; i++ {
		fx.advance(15 * time.Second)
		report("progress", i*15)
	}
	if !active() {
		t.Error("une lecture en cours se donne pour arrêtée")
	}
	report("stop", 60)
	if active() {
		t.Error("une lecture arrêtée se donne pour en cours")
	}
}

func TestHistoryTitleStatsCountTheWholeShowForEveryAccount(t *testing.T) {
	fx := setupActivityTestDB(t)
	insertSession(t, "admin-web", 2)
	id := fx.play(t, historyPlay{title: "Un", show: 7, showTitle: "Severance", watched: 100})
	fx.play(t, historyPlay{title: "Deux", show: 7, showTitle: "Severance", watched: 200})
	fx.play(t, historyPlay{title: "Un", show: 7, showTitle: "Severance", watched: 300, user: 1})
	fx.play(t, historyPlay{title: "Un", show: 7, showTitle: "Severance", watched: 4, failed: true, user: 2})
	fx.play(t, historyPlay{title: "Un", show: 8, showTitle: "Autre"})
	movie := fx.play(t, historyPlay{title: "Parti"})
	fx.play(t, historyPlay{title: "Parti", user: 1})

	for _, tc := range []struct {
		id   int64
		want historyTitleStats
	}{
		{id, historyTitleStats{Users: 2, Plays: 3, Watched: 600}},
		{movie, historyTitleStats{Users: 2, Plays: 2, Watched: 1200}},
	} {
		var got historyTitleStats
		code := getHistory(t, "/api/admin/history/"+strconv.FormatInt(tc.id, 10)+"/title", &got)
		if code != http.StatusOK || got != tc.want {
			t.Errorf("titre de %d : %d %+v, attendu %+v", tc.id, code, got, tc.want)
		}
	}
	if code := getHistory(t, "/api/admin/history/9999/title", nil); code != http.StatusNotFound {
		t.Errorf("une lecture inconnue répond %d, attendu 404", code)
	}
}

func TestHistoryFacetsFollowTheOtherFilters(t *testing.T) {
	fx := setupActivityTestDB(t)
	insertSession(t, "admin-web", 2)
	fx.play(t, historyPlay{title: "A", device: "Salon", buffering: 1})
	fx.play(t, historyPlay{title: "B", device: "Salon"})
	fx.play(t, historyPlay{title: "C", device: "Bureau", failed: true, watched: 3})
	fx.play(t, historyPlay{title: "D", device: "Téléphone", user: 1, buffering: 4})

	var got historyFacets
	getHistory(t, "/api/admin/history-filters?user_id=3&device=Bureau", &got)
	if got.Issues != 1 || !slices.Equal(got.Devices, []string{"Salon", "Bureau"}) {
		t.Errorf("filtres = %+v, attendu un problème sur Bureau et les deux appareils du compte", got)
	}
}
