package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/mediahub"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// La suppression d'un bout à l'autre : l'app, un proxy qui remplace les corps
// comme Cloudflare, Onyx, parfois un second proxy, un faux MediaHub qui répond
// comme le vrai (next-app/app/api/integrations/player/v1/library/removals).

const proxyPage = `<!DOCTYPE html><title>onyx | 502: Bad gateway</title>`

// behindCloudflare relaie vers next et remplace le corps des 502 et 504, comme
// Cloudflare hors de son offre Enterprise.
func behindCloudflare(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec := httptest.NewRecorder()
		next.ServeHTTP(rec, r)
		if rec.Code == http.StatusBadGateway || rec.Code == http.StatusGatewayTimeout {
			w.Header().Set("Content-Type", "text/html; charset=UTF-8")
			w.WriteHeader(rec.Code)
			_, _ = io.WriteString(w, proxyPage)
			return
		}
		for key, values := range rec.Header() {
			w.Header()[key] = values
		}
		w.WriteHeader(rec.Code)
		_, _ = w.Write(rec.Body.Bytes())
	})
}

// chainHub est un faux MediaHub v1. removal répond au retrait ; nil : la route
// n'existe pas.
type chainHub struct {
	features string
	user     string
	removal  http.HandlerFunc
	posts    atomic.Int32
}

func (h *chainHub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	path := strings.TrimPrefix(r.URL.Path, mediahub.V1Path)
	switch {
	case path == "/ping":
		user := h.user
		if user == "" {
			user = `null`
		}
		_, _ = io.WriteString(w, `{"status":"ok","service":"mediahub","version":"0.9.700","apiVersion":1,"features":[`+h.features+`],"user":`+user+`}`)
	case path == "/requests":
		_, _ = io.WriteString(w, `{"requests":[],"nextBefore":null}`)
	case strings.HasPrefix(path, "/library/removals") && h.removal != nil:
		if r.Method != http.MethodPost {
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		h.posts.Add(1)
		h.removal(w, r)
	default:
		w.Header().Set("Content-Type", "text/html")
		w.WriteHeader(http.StatusNotFound)
		_, _ = io.WriteString(w, `<html>This page could not be found.</html>`)
	}
}

func hubAnswer(status int, body string) http.HandlerFunc {
	return func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_, _ = io.WriteString(w, body)
	}
}

// appDelete supprime comme l'app : par le proxy, avec la langue de l'app.
func appDelete(t *testing.T, id, userID int, query, lang string) (int, string) {
	t.Helper()
	onyx := i18n.Middleware(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		AdminDeleteStorage(w, r, httprouter.Params{{Key: "id", Value: strconv.Itoa(id)}}, userID)
	}))
	front := httptest.NewServer(behindCloudflare(onyx))
	defer front.Close()
	req, err := http.NewRequest(http.MethodDelete, front.URL+"/api/admin/storage/"+strconv.Itoa(id)+query, nil)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Accept-Language", lang)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	return resp.StatusCode, string(raw)
}

func allOnDisk(files []string) bool {
	for _, f := range files {
		if _, err := os.Stat(f); err != nil {
			return false
		}
	}
	return true
}

func shortForget(t *testing.T, d time.Duration) {
	t.Helper()
	before := adminStorageForgetTimeout
	adminStorageForgetTimeout = d
	t.Cleanup(func() { adminStorageForgetTimeout = before })
}

// Quel que soit l'échec, l'app reçoit l'explication d'Onyx à travers le proxy,
// rien n'est effacé, et ce qui est incertain est dit incertain.
func TestEveryRemovalFailureReachesTheAppWithItsExplanation(t *testing.T) {
	const down = `{"error":"sorraa n’a pas retiré le titre : sorraa injoignable : fetch failed","code":"manager_failed"}`
	cases := []struct {
		name      string
		removal   http.HandlerFunc
		proxied   bool // MediaHub est lui aussi derrière un proxy
		query     string
		says      string
		english   string
		uncertain bool
	}{
		{"MediaHub sans la route", nil, false, "", "MediaHub est trop ancien", "too old", false},
		{"MediaHub sans la route, derrière un proxy", nil, true, "", "MediaHub est trop ancien", "too old", false},
		{"MediaHub sans la route du suivi", nil, false, "?stop_tracking=false", "ne sait pas garder le suivi", "cannot keep tracking", false},
		{"sorraa éteinte", hubAnswer(502, down), false, "", "sorraa injoignable", "sorraa injoignable", false},
		{"sorraa éteinte, MediaHub qui répond 424", hubAnswer(424, down), true, "", "sorraa injoignable", "sorraa injoignable", false},
		{"sorraa éteinte, l'explication perdue en route", hubAnswer(502, down), true, "", "un proxy devant lui, a répondu 502", "a proxy in front of it, answered 502", true},
		{"sorraa trop longue", hubAnswer(424, `{"error":"sorraa met trop de temps.","code":"manager_timeout"}`), false, "", "se termine peut-être encore", "may still be finishing", true},
		{"sorraa trop longue, MediaHub plus ancien", hubAnswer(502, `{"error":"sorraa n’a pas retiré le titre : sorraa injoignable : The operation was aborted due to timeout","code":"manager_failed"}`), false, "", "se termine peut-être encore", "may still be finishing", true},
		{"compte sans droit", hubAnswer(403, `{"error":"Vous n’avez pas le droit de faire cela.","code":"forbidden"}`), false, "", "pas le droit de supprimer", "isn't allowed", false},
		{"clé refusée", hubAnswer(401, `{"error":"Clé d’intégration invalide.","code":"unauthorized"}`), false, "", "refuse la clé d'intégration", "refuses", false},
		{"pare-feu", hubAnswer(403, `<html>denied</html>`), false, "", "un proxy devant lui, a répondu 403 sans explication. Rien", "a proxy in front of it, answered 403", false},
		{"passerelle qui répond en JSON", hubAnswer(504, `{"error":"Gateway Time-out"}`), false, "", "Gateway Time-out. La suppression se termine peut-être encore", "may still be finishing", true},
		{"issue inconnue, suivi gardé", hubAnswer(504, `<html>`), false, "?stop_tracking=false", "ses fichiers sont intacts", "its files are untouched", true},
		{"adresse qui redirige", func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, r.URL.Path, http.StatusMovedPermanently)
		}, false, "", "redirige ailleurs (code 301)", "redirects elsewhere", false},
		{"MediaHub plante", hubAnswer(500, ``), false, "", "a répondu 500 sans explication", "answered 500", true},
		{"MediaHub indisponible", hubAnswer(503, `{"error":"Service indisponible sur MediaHub.","code":"unavailable"}`), false, "", "Service indisponible sur MediaHub. Rien", "Nothing was deleted", false},
		{"paramètres refusés", hubAnswer(400, `{"error":"Paramètres manquants.","code":"bad_request"}`), false, "", "Paramètres manquants. Rien", "Nothing was deleted", false},
		{"réponse illisible", hubAnswer(200, `<html></html>`), false, "", "peut-être encore le titre", "may still be removing", true},
		{"MediaHub trop long", func(_ http.ResponseWriter, r *http.Request) {
			select {
			case <-r.Context().Done():
			case <-time.After(3 * time.Second):
			}
		}, false, "", "n'a pas répondu à temps", "didn't answer in time", true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			setupDirectory(t)
			quietPlayback(t)
			shortForget(t, 700*time.Millisecond)
			admin := createTestUser(t, "admin", true, models.DefaultPermissions())
			show, _, files := showOnDisk(t)
			hub := &chainHub{removal: tc.removal}
			if tc.proxied {
				companionStub(t, behindCloudflare(hub).ServeHTTP)
			} else {
				companionStub(t, hub.ServeHTTP)
			}

			for lang, want := range map[string]string{"fr": tc.says, "en": tc.english} {
				mediahub.Reset()
				status, body := appDelete(t, show, admin, tc.query, lang)
				if status != http.StatusFailedDependency {
					t.Fatalf("%s : HTTP %d, attendu 424 (%s)", lang, status, body)
				}
				var got storageDeleteFailure
				if err := json.Unmarshal([]byte(body), &got); err != nil {
					t.Fatalf("%s : l'app ne peut pas lire %q", lang, body)
				}
				if !strings.Contains(got.Error, want) || got.Uncertain != tc.uncertain {
					t.Errorf("%s : %+v, attendu « %s », incertain = %v", lang, got, want, tc.uncertain)
				}
				if tc.uncertain && strings.Contains(strings.ToLower(got.Error), "rien n'a été supprimé") {
					t.Errorf("l'issue est inconnue, le message affirme le contraire : %s", got.Error)
				}
			}
			if !allOnDisk(files) {
				t.Fatal("un fichier est parti alors que le titre est peut-être encore suivi")
			}
			var n int
			_ = database.DB.QueryRow(`SELECT COUNT(*) FROM medias WHERE id = ?`, show).Scan(&n)
			if n != 1 {
				t.Fatal("la série a quitté le catalogue")
			}
		})
	}
}

// MediaHub éteint : rien n'est parti, et le message le dit.
func TestDeletingWithAMuteMediaHubSaysNothingWasDeleted(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	companionStub(t, (&chainHub{}).ServeHTTP)
	t.Setenv("MEDIAHUB_URL", "http://127.0.0.1:1")

	status, body := appDelete(t, show, admin, "", "fr")
	if status != http.StatusFailedDependency || !strings.Contains(body, "MediaHub ne répond pas : rien n'a été supprimé.") || strings.Contains(body, "uncertain") {
		t.Fatalf("HTTP %d %s", status, body)
	}
	if !allOnDisk(files) {
		t.Fatal("un fichier est parti")
	}
}

// Les deux MediaHub qui savent retirer : celui qui l'annonce et celui d'avant
// l'annonce.
func TestDeletingWorksWithEveryMediaHubThatHasTheRoute(t *testing.T) {
	for name, features := range map[string]string{"FyTrOz": `"library-removals","removal-keep-tracking"`, "tsuky": ``} {
		t.Run(name, func(t *testing.T) {
			setupDirectory(t)
			quietPlayback(t)
			admin := createTestUser(t, "admin", true, models.DefaultPermissions())
			show, _, files := showOnDisk(t)
			hub := &chainHub{features: features, removal: hubAnswer(200, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":1}`)}
			companionStub(t, hub.ServeHTTP)
			if blocked := adminStorageNow(t, admin).DeletionBlocked; blocked != "" {
				t.Fatalf("la suppression est bloquée : %s", blocked)
			}
			status, body := appDelete(t, show, admin, "", "fr")
			if status != http.StatusOK || hub.posts.Load() != 1 {
				t.Fatalf("HTTP %d %s, %d appels", status, body, hub.posts.Load())
			}
			for _, f := range files {
				if _, err := os.Stat(f); !os.IsNotExist(err) {
					t.Fatalf("%s reste sur le disque", f)
				}
			}
		})
	}
}

// La page dit avant l'appui ce qui ne pourra pas se faire, dans la langue de
// l'app, sans jamais demander de retrait pour le savoir.
func TestAdminStorageSaysBeforehandThatDeletingIsBlocked(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	const noRight = `{"linked":true,"can":{"deleteMedia":false}}`
	cases := []struct {
		name, french, english string
		hub                   *chainHub
	}{
		{"sans la route", "MediaHub 0.9.700 ne sait pas retirer", "MediaHub 0.9.700 can't remove", &chainHub{}},
		{"à jour", "", "", &chainHub{features: `"library-removals"`, removal: hubAnswer(500, ``)}},
		{"d'avant l'annonce", "", "", &chainHub{removal: hubAnswer(500, ``)}},
		{"compte sans droit", "n'a pas le droit de supprimer", "isn't allowed to delete", &chainHub{features: `"library-removals"`, user: noRight, removal: hubAnswer(500, ``)}},
	}
	for _, tc := range cases {
		companionStub(t, tc.hub.ServeHTTP)
		for lang, want := range map[string]string{"fr": tc.french, "en": tc.english} {
			req := httptest.NewRequest(http.MethodGet, "/api/admin/storage", nil)
			req.Header.Set("Accept-Language", lang)
			rec := httptest.NewRecorder()
			AdminStorage(rec, req, nil, admin)
			var list adminStorageList
			if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil || rec.Code != http.StatusOK {
				t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
			}
			if (want == "") != (list.DeletionBlocked == "") || !strings.Contains(list.DeletionBlocked, want) {
				t.Errorf("%s (%s) : « %s », attendu « %s »", tc.name, lang, list.DeletionBlocked, want)
			}
		}
		if n := tc.hub.posts.Load(); n != 0 {
			t.Fatalf("%s : lire la liste a demandé %d retrait(s)", tc.name, n)
		}
	}

	hubStub(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/integration/ping" {
			_, _ = io.WriteString(w, `{"status":"ok","service":"onyxhub"}`)
			return
		}
		http.NotFound(w, r)
	})
	if blocked := adminStorageNow(t, admin).DeletionBlocked; !strings.Contains(blocked, "OnyxHub") {
		t.Errorf("OnyxHub : « %s »", blocked)
	}
	// Un proxy qui répond 404 pendant que MediaHub redémarre n'est pas OnyxHub.
	hubStub(t, func(w http.ResponseWriter, r *http.Request) { http.NotFound(w, r) })
	if blocked := adminStorageNow(t, admin).DeletionBlocked; blocked != "" {
		t.Errorf("proxy sans MediaHub : « %s »", blocked)
	}
	// Une adresse sans clé : la suppression serait refusée, et ça se dit.
	t.Setenv("MEDIAHUB_API_KEY", "")
	if blocked := adminStorageNow(t, admin).DeletionBlocked; !strings.Contains(blocked, "Aucune clé") {
		t.Errorf("sans clé : « %s »", blocked)
	}
	// Un MediaHub muet ou absent ne bloque rien : l'essai le dira.
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	t.Setenv("MEDIAHUB_URL", "http://127.0.0.1:1")
	if blocked := adminStorageNow(t, admin).DeletionBlocked; blocked != "" {
		t.Errorf("MediaHub muet : « %s »", blocked)
	}
	t.Setenv("MEDIAHUB_URL", "")
	if blocked := adminStorageNow(t, admin).DeletionBlocked; blocked != "" {
		t.Errorf("sans MediaHub : « %s »", blocked)
	}
}

// L'app fermée, ou un proxy qui raccroche, n'interrompt pas une suppression
// confirmée : MediaHub a déjà retiré le titre, Onyx finit.
func TestADeletionGoesThroughWhenTheAppHangsUp(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	ctx, hangUp := context.WithCancel(context.Background())
	hub := &chainHub{removal: func(w http.ResponseWriter, r *http.Request) {
		hangUp()
		time.Sleep(100 * time.Millisecond)
		hubAnswer(200, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":1}`)(w, r)
	}}
	companionStub(t, hub.ServeHTTP)

	rec := httptest.NewRecorder()
	AdminDeleteStorage(rec, httptest.NewRequest(http.MethodDelete, "/api/admin/storage/"+strconv.Itoa(show), nil).WithContext(ctx),
		httprouter.Params{{Key: "id", Value: strconv.Itoa(show)}}, admin)
	if rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	for _, f := range files {
		if _, err := os.Stat(f); !os.IsNotExist(err) {
			t.Fatalf("%s reste sur le disque", f)
		}
	}
}

// Un second appui pendant que le premier travaille ne fait pas partir un second
// retrait ; une fois fini, le titre se supprime de nouveau.
func TestATitleIsOnlyDeletedOnceAtATime(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	started, finish := make(chan struct{}), make(chan struct{})
	var once atomic.Bool
	hub := &chainHub{removal: func(w http.ResponseWriter, r *http.Request) {
		if once.CompareAndSwap(false, true) {
			close(started)
			<-finish
		}
		hubAnswer(502, `{"error":"sorraa injoignable.","code":"manager_failed"}`)(w, r)
	}}
	companionStub(t, hub.ServeHTTP)

	first := make(chan int, 1)
	go func() { first <- callAdminDelete(show, admin).Code }()
	<-started
	rec := callAdminDelete(show, admin)
	if rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), "déjà en cours de suppression") || !strings.Contains(rec.Body.String(), `"uncertain":true`) {
		t.Errorf("second appui : HTTP %d %s", rec.Code, rec.Body.String())
	}
	close(finish)
	if code := <-first; code != http.StatusFailedDependency {
		t.Errorf("premier appui : HTTP %d", code)
	}
	if n := hub.posts.Load(); n != 1 {
		t.Fatalf("%d retraits demandés", n)
	}
	if rec := callAdminDelete(show, admin); rec.Code != http.StatusFailedDependency || hub.posts.Load() != 2 {
		t.Fatalf("la réservation n'est pas rendue : HTTP %d, %d retraits", rec.Code, hub.posts.Load())
	}
	if !allOnDisk(files) {
		t.Fatal("un fichier est parti")
	}
}

// Le client commun coupe à 30 s : la suppression n'en dépend plus, et ses
// échéances s'emboîtent, MediaHub puis Onyx puis l'app (90 s).
func TestTheRemovalOutlivesTheCommonDeadline(t *testing.T) {
	if adminStorageForgetClient.Timeout != 0 {
		t.Fatalf("le client coupe à %v", adminStorageForgetClient.Timeout)
	}
	if adminStorageForgetTimeout <= 60*time.Second || adminStorageForgetTimeout >= 90*time.Second {
		t.Fatalf("échéance = %v", adminStorageForgetTimeout)
	}
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, _ := showOnDisk(t)
	before := mediaHubHTTPClient
	mediaHubHTTPClient = &http.Client{Timeout: 50 * time.Millisecond}
	t.Cleanup(func() { mediaHubHTTPClient = before })
	companionStub(t, (&chainHub{removal: func(w http.ResponseWriter, r *http.Request) {
		time.Sleep(200 * time.Millisecond)
		hubAnswer(200, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":0}`)(w, r)
	}}).ServeHTTP)
	if rec := callAdminDelete(show, admin); rec.Code != http.StatusOK {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
}

// sorraa efface, le moniteur le voit et oublie le titre avant Onyx : c'est une
// suppression réussie, pas un titre introuvable.
func TestATitleTheMonitorForgotFirstCountsAsDeleted(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	companionStub(t, (&chainHub{removal: func(w http.ResponseWriter, r *http.Request) {
		for _, f := range files {
			_ = os.Remove(f)
		}
		if _, err := database.DB.Exec(`DELETE FROM medias WHERE id = ?`, show); err != nil {
			t.Errorf("delete: %v", err)
		}
		hubAnswer(200, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":1}`)(w, r)
	}}).ServeHTTP)
	rec := callAdminDelete(show, admin)
	var got adminStorageDeleteResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil || rec.Code != http.StatusOK || got.MediaHub == nil || !got.MediaHub.ManagerRemoved {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
}

// Le titre est déjà parti de sorraa : dire « rien n'a été supprimé » serait
// faux.
func TestAnEraseFailureAfterTheRemovalDoesNotPretendNothingHappened(t *testing.T) {
	rec := httptest.NewRecorder()
	writeStorageEraseFailure(rec, &indexer.NotWritableError{Dir: "/films/Heat", Err: errors.New("ro")}, mediahub.Removal{Manager: "sorraa", ManagerRemoved: true})
	if rec.Code != http.StatusConflict || strings.Contains(rec.Body.String(), "Rien n'a été supprimé") ||
		!strings.Contains(rec.Body.String(), "a retiré le titre") || !strings.Contains(rec.Body.String(), "/films/Heat") {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}

	// sorraa ne suivait pas le titre : elle n'a rien retiré, seules les demandes
	// sont parties.
	rec = httptest.NewRecorder()
	writeStorageEraseFailure(rec, &indexer.NotWritableError{Dir: "/films/Heat", Err: errors.New("ro")}, mediahub.Removal{Manager: "sorraa"})
	if strings.Contains(rec.Body.String(), "a retiré le titre") || !strings.Contains(rec.Body.String(), "a supprimé les demandes") {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
}

// Sans retrait chez le gestionnaire, un titre introuvable ne prouve rien : le
// disque a pu se démonter, et le moniteur oublier le titre.
func TestATitleForgottenWithoutARemovalIsNotASuccess(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, _ := showOnDisk(t)
	companionStub(t, (&chainHub{removal: func(w http.ResponseWriter, r *http.Request) {
		if _, err := database.DB.Exec(`DELETE FROM medias WHERE id = ?`, show); err != nil {
			t.Errorf("delete: %v", err)
		}
		hubAnswer(200, `{"manager":"sorraa","managerRemoved":false,"requestsRemoved":0}`)(w, r)
	}}).ServeHTTP)
	if rec := callAdminDelete(show, admin); rec.Code != http.StatusNotFound {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
}

// Une adresse sans clé n'est pas « pas de MediaHub » : un gestionnaire suit
// peut-être le titre.
func TestAMediaHubWithoutItsKeyErasesNothing(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	show, _, files := showOnDisk(t)
	t.Setenv("MEDIAHUB_URL", "http://mediahub.local")
	t.Setenv("MEDIAHUB_API_KEY", "")
	rec := callAdminDelete(show, admin)
	if rec.Code != http.StatusFailedDependency || !strings.Contains(rec.Body.String(), "pas de clé d'intégration") {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	if !allOnDisk(files) {
		t.Fatal("un fichier est parti")
	}
}

// « Saison 4 » gardée avec le numéro 0 : sorraa effacerait les épisodes
// spéciaux à sa place.
func TestDeletingASeasonSendsTheNumberOfItsTitle(t *testing.T) {
	for title, want := range map[string]string{"Saison 4": `"season":4`, "Épisodes spéciaux": `"season":0`} {
		t.Run(title, func(t *testing.T) {
			setupDirectory(t)
			quietPlayback(t)
			admin := createTestUser(t, "admin", true, models.DefaultPermissions())
			_, season2, _ := showOnDisk(t)
			if _, err := database.DB.Exec(`UPDATE medias SET title = ?, season_number = 0 WHERE id = ?`, title, season2); err != nil {
				t.Fatal(err)
			}
			bodies := mediaHubRemovals(t, http.StatusOK, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":0}`)
			if rec := callAdminDelete(season2, admin); rec.Code != http.StatusOK {
				t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
			}
			if len(*bodies) != 1 || !strings.Contains((*bodies)[0], want) {
				t.Fatalf("%v, attendu %s", *bodies, want)
			}
		})
	}
}

// MediaHub retire un film par son TMDB : ses autres versions partent avec, et
// qui en regarde une le protège tout entier.
func TestSomeoneWatchingAnotherVersionProtectsTheFilm(t *testing.T) {
	setupDirectory(t)
	quietPlayback(t)
	admin := createTestUser(t, "admin", true, models.DefaultPermissions())
	hd := insertMediaRow(t, "movie", "Dune", "/films/dune-1080p.mkv", 0)
	uhd := insertMediaRow(t, "movie", "Dune", "/films/dune-4k.mkv", 0)
	heat := insertMediaRow(t, "movie", "Heat", "/films/heat.mkv", 0)
	setStorageRow(t, hd, 1, 438631, 0)
	setStorageRow(t, uhd, 1, 438631, 0)
	setStorageRow(t, heat, 1, 949, 0)
	hub := &chainHub{removal: hubAnswer(200, `{"manager":"sorraa","managerRemoved":true,"requestsRemoved":0}`)}
	companionStub(t, hub.ServeHTTP)
	playing(t, "lea", uhd, 0, 0)
	if rec := callAdminDelete(hd, admin); rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), "lea regarde") {
		t.Fatalf("HTTP %d %s", rec.Code, rec.Body.String())
	}
	family, err := storageFamily(heat)
	if err != nil || len(family) != 1 {
		t.Fatalf("un autre film est protégé à tort : %v (%v)", family, err)
	}
	if hub.posts.Load() != 0 {
		t.Fatal("MediaHub a été prévenu")
	}
}

// Une demande que MediaHub refuse garde son explication derrière un proxy.
func TestARefusedRequestReachesTheAppThroughAProxy(t *testing.T) {
	setupDirectory(t)
	lea := createTestUser(t, "lea", false, models.DefaultPermissions())
	for status, want := range map[int]int{409: 409, 401: 424, 502: 424, 503: 424} {
		v1Stub(t, map[string]http.HandlerFunc{"POST /requests": hubAnswer(status, `{"error":"Radarr a refusé.","code":"error"}`)})
		rec := httptest.NewRecorder()
		MediaHubRequest(rec, httptest.NewRequest(http.MethodPost, "/api/requests", strings.NewReader(`{"tmdbId":1,"mediaType":"movie"}`)), nil, lea)
		if rec.Code != want || !strings.Contains(rec.Body.String(), "Radarr a refusé.") {
			t.Errorf("MediaHub %d : HTTP %d %s, attendu %d", status, rec.Code, rec.Body.String(), want)
		}
	}
}

// Les autres réponses de MediaHub que l'app affiche passent le proxy elles
// aussi, sans se lire comme une session expirée ou un compagnon absent.
func TestMediaHubFailuresReachTheAppThroughAProxy(t *testing.T) {
	const said = `{"error":"Radarr a refusé.","code":"error"}`
	for status, want := range map[int]int{
		400: 400, 401: 424, 403: 403, 404: 404, 409: 409, 424: 424,
		500: 424, 501: 501, 502: 424, 503: 424, 504: 424, 524: 424,
	} {
		rec := httptest.NewRecorder()
		behindCloudflare(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			writeMediaHubFailure(w, "test", &mediahub.StatusError{Status: status, Body: []byte(said)})
		})).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/", nil))
		if rec.Code != want || rec.Body.String() != said {
			t.Errorf("MediaHub %d : HTTP %d %s, attendu %d", status, rec.Code, rec.Body.String(), want)
		}
	}
	for err, want := range map[error]int{
		mediahub.ErrNotConfigured: http.StatusServiceUnavailable, // l'app le lit : pas de compagnon
		mediahub.ErrUnsupported:   http.StatusNotImplemented,
		mediahub.ErrUnreachable:   http.StatusFailedDependency,
	} {
		rec := httptest.NewRecorder()
		writeMediaHubFailure(rec, "test", err)
		if rec.Code != want || !strings.Contains(rec.Body.String(), `"error"`) {
			t.Errorf("%v : HTTP %d %s", err, rec.Code, rec.Body.String())
		}
	}
}
