package handlers

import (
	"database/sql"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/mediahub"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// Le stockage d'Onyx fonctionne comme celui de MediaHub : la case « Arrêter le
// suivi », et un titre qu'on regarde qui ne se supprime pas.

// trackingHub monte un MediaHub v1 qui annonce ou non « garder le suivi », et
// note les routes de retrait appelées.
func trackingHub(t *testing.T, keeps bool) *[]string {
	t.Helper()
	var calls []string
	features := `[]`
	if keeps {
		features = `["library-removals","removal-keep-tracking"]`
	}
	companionStub(t, func(w http.ResponseWriter, r *http.Request) {
		path := strings.TrimPrefix(r.URL.Path, mediahub.V1Path)
		switch {
		case path == "/ping":
			_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","apiVersion":1,"features":` + features + `}`))
		case path == "/requests":
			_, _ = w.Write([]byte(`{"requests":[],"nextBefore":null}`))
		case path == "/library/removals" || keeps && path == "/library/removals/requests":
			body, _ := io.ReadAll(r.Body)
			calls = append(calls, path+" "+string(body))
			_, _ = w.Write([]byte(`{"manager":"sorraa","managerRemoved":false,"requestsRemoved":1}`))
		default:
			http.NotFound(w, r)
		}
	})
	return &calls
}

func callAdminDeleteKeepingTracking(id, userID int) *httptest.ResponseRecorder {
	rec := httptest.NewRecorder()
	AdminDeleteStorage(rec, httptest.NewRequest(http.MethodDelete, "/api/admin/storage/"+strconv.Itoa(id)+"?stop_tracking=false", nil),
		httprouter.Params{{Key: "id", Value: strconv.Itoa(id)}}, userID)
	return rec
}

// playing pose une lecture en cours, sans passer par le rapport d'un appareil.
func playing(t *testing.T, name string, mediaID, showID int, since time.Duration) *activePlayback {
	t.Helper()
	now := time.Now()
	entry := &activePlayback{NowPlaying: NowPlaying{Username: name, MediaID: mediaID, UpdatedAt: now.Add(-since)}}
	if showID > 0 {
		entry.showID = sql.NullInt64{Int64: int64(showID), Valid: true}
	}
	key := sessionKey(name)
	playbackActivity.mu.Lock()
	playbackActivity.byKey[key] = entry
	playbackActivity.mu.Unlock()
	return entry
}

func quietPlayback(t *testing.T) {
	t.Helper()
	before := playbackActivity
	playbackActivity = &playbackTracker{now: time.Now, byKey: map[[32]byte]*activePlayback{}}
	t.Cleanup(func() { playbackActivity = before })
}

func episodeOf(t *testing.T, season int) int {
	t.Helper()
	var id int
	if err := database.DB.QueryRow(`SELECT id FROM medias WHERE parent_id = ? AND type = 'episode'`, season).Scan(&id); err != nil {
		t.Fatalf("épisode de %d : %v", season, err)
	}
	return id
}

// Case décochée : MediaHub n'oublie que les demandes, par une route à part, et
// Onyx efface lui-même les fichiers.
func TestAdminDeleteKeepsTrackingWhenAskedTo(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	_, season2, files := showOnDisk(t)
	calls := trackingHub(t, true)

	rec := callAdminDeleteKeepingTracking(season2, admin)
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	if len(*calls) != 1 || !strings.HasPrefix((*calls)[0], "/library/removals/requests ") || !strings.Contains((*calls)[0], `"season":2`) {
		t.Fatalf("appels = %v", *calls)
	}
	if _, err := os.Stat(files[1]); !os.IsNotExist(err) {
		t.Fatal("la saison 2 reste sur le disque")
	}
	if _, err := os.Stat(files[0]); err != nil {
		t.Fatalf("la saison 1 a disparu : %v", err)
	}
}

// Un MediaHub plus ancien ne connaît pas la route : rien ne part, plutôt que
// de retirer le titre du gestionnaire contre l'avis de l'administrateur.
func TestAdminDeleteRefusesToKeepTrackingWithAnOlderMediaHub(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	calls := trackingHub(t, false)

	rec := callAdminDeleteKeepingTracking(show, admin)
	if rec.Code != http.StatusFailedDependency || !strings.Contains(rec.Body.String(), "garder le suivi") {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	if len(*calls) != 0 {
		t.Fatalf("MediaHub a retiré le titre : %v", *calls)
	}
	for _, f := range files {
		if _, err := os.Stat(f); err != nil {
			t.Fatalf("un fichier est parti : %v", err)
		}
	}
}

func TestAdminDeleteRefusesATitleSomeoneIsWatching(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, season2, files := showOnDisk(t)
	calls := trackingHub(t, true)
	entry := playing(t, "lea", episodeOf(t, season2), show, 0)

	for _, id := range []int{show, season2} {
		for _, call := range []func(int, int) *httptest.ResponseRecorder{callAdminDelete, callAdminDeleteKeepingTracking} {
			rec := call(id, admin)
			if rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), "lea regarde") {
				t.Fatalf("média %d : HTTP %d %s", id, rec.Code, rec.Body.String())
			}
		}
	}
	if len(*calls) != 0 {
		t.Fatalf("MediaHub a été prévenu d'une suppression refusée : %v", *calls)
	}

	// Passée sur un autre appareil, la lecture n'est plus ici : rien à protéger.
	entry.handedOffTo = "Salon"
	if rec := callAdminDelete(season2, admin); rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	if _, err := os.Stat(files[1]); !os.IsNotExist(err) {
		t.Fatal("la saison 2 reste sur le disque")
	}
}

// Regarder une saison ne protège pas les autres.
func TestAdminDeleteAllowsAnotherSeasonOfAShowSomeoneIsWatching(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, season2, _ := showOnDisk(t)
	trackingHub(t, true)
	var season1 int
	if err := database.DB.QueryRow(`SELECT id FROM medias WHERE parent_id = ? AND season_number = 1`, show).Scan(&season1); err != nil {
		t.Fatal(err)
	}
	playing(t, "lea", episodeOf(t, season1), show, 0)

	if rec := callAdminDelete(season2, admin); rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
}

func adminStorageNow(t *testing.T, admin int) adminStorageList {
	t.Helper()
	rec := httptest.NewRecorder()
	AdminStorage(rec, httptest.NewRequest(http.MethodGet, "/api/admin/storage", nil), nil, admin)
	var list adminStorageList
	if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil || rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	return list
}

// Plus de trois cents demandes : celles d'avant comptent, sans quoi leur titre
// passerait pour « jamais demandé ».
func TestAdminStorageReadsRequestsToTheLastOne(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	heat := insertMediaRow(t, "movie", "Heat", "/films/heat.mkv", 0)
	setStorageRow(t, heat, 8_000, 949, 0)
	endless := false
	companionStub(t, func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/ping") {
			_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","apiVersion":1}`))
			return
		}
		before, _ := strconv.Atoi(r.URL.Query().Get("before"))
		if before == 0 {
			before = 6
		}
		if endless {
			_, _ = w.Write([]byte(`{"requests":[],"nextBefore":5}`))
			return
		}
		next, tmdb := strconv.Itoa(before-1), 1000+before
		if before == 2 {
			// La cinquième page, la dernière : la demande de Heat.
			next, tmdb = "null", 949
		}
		_, _ = w.Write([]byte(`{"requests":[{"id":` + strconv.Itoa(before) + `,"mediaType":"movie","tmdbId":` + strconv.Itoa(tmdb) +
			`,"title":"x","status":"available","requester":"lea","requestedAt":"2026-01-01T10:00:00Z"}],"nextBefore":` + next + `}`))
	})

	list := adminStorageNow(t, admin)
	if !list.RequestsAvailable || len(list.Items) != 1 || len(list.Items[0].Requests) != 1 {
		t.Fatalf("la demande la plus ancienne manque : %+v", list)
	}

	// Une liste dont on ne voit pas la fin ne prouve rien.
	endless = true
	if list := adminStorageNow(t, admin); list.RequestsAvailable || len(list.Items[0].Requests) != 0 {
		t.Fatalf("une liste tronquée passe pour complète : %+v", list)
	}
}

// La case du suivi a sa propre échéance : des demandes trop longues à lire ne
// la font pas disparaître.
func TestAdminStorageOffersTheTrackingChoiceEvenWhenRequestsAreSlow(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	before := adminStorageRequestsTimeout
	adminStorageRequestsTimeout = 400 * time.Millisecond
	t.Cleanup(func() { adminStorageRequestsTimeout = before })
	companionStub(t, func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/ping") {
			_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","apiVersion":1,"features":["removal-keep-tracking"]}`))
			return
		}
		select {
		case <-r.Context().Done():
		case <-time.After(2 * time.Second):
		}
	})
	list := adminStorageNow(t, admin)
	if list.RequestsAvailable || !list.TrackingChoice {
		t.Fatalf("demandes = %v, case = %v", list.RequestsAvailable, list.TrackingChoice)
	}
}

func TestAdminStorageSaysWhoIsWatchingAndWhetherTrackingIsAChoice(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	heat := insertMediaRow(t, "movie", "Heat", "/films/heat.mkv", 0)
	dune := insertMediaRow(t, "movie", "Dune", "/films/dune.mkv", 0)
	show := insertMediaRow(t, "show", "Dark", "", 0)
	season := insertMediaRow(t, "season", "Saison 1", "", show)
	episode := insertMediaRow(t, "episode", "E1", "/tv/Dark/S01/e1.mkv", season)
	playing(t, "max", heat, 0, 0)
	playing(t, "lea", episode, show, 0)
	// Muette depuis trop longtemps : la lecture est finie.
	playing(t, "zoe", dune, 0, playbackStaleAfter+time.Minute)

	trackingHub(t, true)
	list := adminStorageNow(t, admin)
	if !list.TrackingChoice {
		t.Error("MediaHub sait garder le suivi : la case doit être proposée")
	}
	watching := map[int][]string{heat: {"max"}, dune: {}, show: {"lea"}}
	for _, item := range list.Items {
		if !slices.Equal(item.PlayingBy, watching[item.ID]) || item.PlayingBy == nil {
			t.Errorf("%s est regardé par %v, attendu %v", item.Title, item.PlayingBy, watching[item.ID])
		}
	}

	trackingHub(t, false)
	if adminStorageNow(t, admin).TrackingChoice {
		t.Error("un MediaHub plus ancien ne sait pas garder le suivi : pas de case")
	}
}
