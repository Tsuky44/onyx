package mediahub

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// supportHub est un MediaHub v1 qui répond ping (pingStatus) et dont la route
// du retrait existe ou non. Il note tout appel qui pourrait effacer.
func supportHub(t *testing.T, pingStatus int, ping string, route bool) (Client, *[]string) {
	t.Helper()
	Reset()
	t.Cleanup(Reset)
	var writes []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writes = append(writes, r.Method+" "+r.URL.Path)
		}
		switch r.URL.Path {
		case V1Path + "/ping":
			w.WriteHeader(pingStatus)
			_, _ = w.Write([]byte(ping))
		case V1Path + "/library/removals":
			if route {
				w.WriteHeader(http.StatusMethodNotAllowed)
				return
			}
			http.NotFound(w, r)
		case "/api/integration/ping":
			if ping != "onyxhub" {
				http.NotFound(w, r)
				return
			}
			_, _ = w.Write([]byte(`{"status":"ok","service":"onyxhub"}`))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(server.Close)
	return Client{BaseURL: server.URL, APIKey: "cle", HTTP: &http.Client{Timeout: time.Second}}, &writes
}

// Un MediaHub qui ne sait pas retirer se dit avant que l'on essaie. Dans le
// doute, rien n'est bloqué.
func TestRemovalSupportSaysBeforehandWhatMediaHubCannotDo(t *testing.T) {
	const plain = `{"status":"ok","service":"mediahub","version":"0.9.1","apiVersion":1,"features":["requests-create"]}`
	cases := []struct {
		name       string
		pingStatus int
		ping       string
		route      bool
		want       RemovalSupport
	}{
		{"à jour", 200, `{"status":"ok","version":"0.9.691","features":["library-removals","removal-keep-tracking"]}`, true, RemovalSupport{Version: "0.9.691", KeepsTracking: true}},
		{"celui du contrat, pour un compte ordinaire", 200, string(contractFile(t, "ping.json")), true, RemovalSupport{Block: RemovalForbidden, Version: "0.9.691", KeepsTracking: true}},
		{"main : pas de route", 200, plain, false, RemovalSupport{Block: RemovalMissing, Version: "0.9.1"}},
		{"tsuky : la route sans l'annonce", 200, plain, true, RemovalSupport{Version: "0.9.1"}},
		{"la route annoncée ne se sonde pas", 200, `{"status":"ok","features":["library-removals"]}`, false, RemovalSupport{}},
		{"clé refusée", 401, `{"error":"Clé d’intégration invalide.","code":"unauthorized"}`, true, RemovalSupport{Block: RemovalKeyRefused}},
		{"401 d'un proxy", 401, `<html>login</html>`, true, RemovalSupport{}},
		{"403 d'un pare-feu", 403, `<html>denied</html>`, true, RemovalSupport{}},
		{"OnyxHub", 404, "onyxhub", false, RemovalSupport{Block: RemovalUnsupported}},
		{"proxy sans MediaHub derrière lui", 404, `404 page not found`, false, RemovalSupport{}},
		{"en panne", 502, `<html>bad gateway</html>`, true, RemovalSupport{}},
		{"compte sans le droit", 200, `{"status":"ok","features":["library-removals"],"user":{"linked":true,"can":{"deleteMedia":false}}}`, true, RemovalSupport{Block: RemovalForbidden}},
		{"compte avec le droit", 200, `{"status":"ok","features":["library-removals"],"user":{"linked":true,"can":{"deleteMedia":true}}}`, true, RemovalSupport{}},
		{"droit inconnu", 200, `{"status":"ok","features":["library-removals"],"user":{"linked":true,"can":{}}}`, true, RemovalSupport{}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			client, writes := supportHub(t, tc.pingStatus, tc.ping, tc.route)
			if got := client.RemovalSupport(context.Background(), Account{ID: 1, Username: "admin"}); got != tc.want {
				t.Errorf("= %+v, attendu %+v", got, tc.want)
			}
			if len(*writes) != 0 {
				t.Errorf("se renseigner n'écrit rien : %v", *writes)
			}
		})
	}

	keyless := Client{BaseURL: "http://127.0.0.1:1", HTTP: &http.Client{Timeout: time.Second}}
	if got := keyless.RemovalSupport(context.Background(), Account{}); got.Block != RemovalKeyMissing {
		t.Errorf("sans clé : %+v", got)
	}
	if got := (Client{}).RemovalSupport(context.Background(), Account{}); got != (RemovalSupport{}) {
		t.Errorf("sans MediaHub : %+v", got)
	}
	mute := Client{BaseURL: "http://127.0.0.1:1", APIKey: "cle", HTTP: &http.Client{Timeout: time.Second}}
	Reset()
	if got := mute.RemovalSupport(context.Background(), Account{}); got != (RemovalSupport{}) {
		t.Errorf("injoignable : %+v, rien ne doit être bloqué ni proposé", got)
	}
	if _, err := mute.ForgetRequests(context.Background(), Account{}, 1, "movie", nil); err == nil || errors.Is(err, ErrUnsupported) {
		t.Errorf("injoignable n'est pas « ne sait pas faire » : %v", err)
	}
}

// Un échec dont on ignore l'issue ne se confond jamais avec un refus.
func TestARemovalThatMayHaveHappenedIsNotARefusal(t *testing.T) {
	answer := func(status int, body string) http.HandlerFunc {
		return func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(status)
			_, _ = w.Write([]byte(body))
		}
	}
	const page = `<html><title>502: Bad gateway</title></html>`
	cases := []struct {
		name      string
		handler   http.HandlerFunc
		uncertain bool
	}{
		{"sorraa refuse", answer(502, `{"error":"sorraa n’a pas retiré le titre : permission denied","code":"manager_failed"}`), false},
		{"sorraa trop longue, MediaHub d'avant le code", answer(502, `{"error":"sorraa n’a pas retiré le titre : sorraa injoignable : The operation was aborted due to timeout","code":"manager_failed"}`), true},
		{"sorraa trop longue", answer(424, `{"error":"sorraa met trop de temps à répondre.","code":"manager_timeout"}`), true},
		{"passerelle qui répond en JSON", answer(504, `{"error":"Gateway Time-out"}`), true},
		{"MediaHub indisponible", answer(503, `{"error":"Service indisponible sur MediaHub.","code":"unavailable"}`), false},
		{"Sonarr injoignable avant tout retrait", answer(424, `{"error":"Sonarr injoignable, rien n’a été supprimé : timeout of 30000ms exceeded","code":"manager_failed"}`), false},
		{"droit refusé", answer(403, `{"error":"Vous n’avez pas le droit de faire cela.","code":"forbidden"}`), false},
		{"page 502 d'un proxy", answer(502, page), true},
		{"page 504 d'un proxy", answer(504, page), true},
		{"page 524 de Cloudflare", answer(524, page), true},
		{"page 521 de Cloudflare : MediaHub éteint", answer(521, page), false},
		{"page 403 d'un pare-feu", answer(403, page), false},
		{"MediaHub plante après coup", answer(500, ``), true},
		{"pas de route", answer(404, page), false},
		{"réponse illisible", answer(200, `<html>ok</html>`), true},
		{"réponse d'un autre service", answer(200, `{"status":"ok"}`), true},
		{"connexion coupée", func(w http.ResponseWriter, _ *http.Request) {
			conn, _, err := w.(http.Hijacker).Hijack()
			if err == nil {
				conn.Close()
			}
		}, true},
		{"pas de réponse à temps", func(_ http.ResponseWriter, r *http.Request) {
			select {
			case <-r.Context().Done():
			case <-time.After(3 * time.Second):
			}
		}, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			Reset()
			t.Cleanup(Reset)
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if strings.HasSuffix(r.URL.Path, "/ping") {
					_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","apiVersion":1}`))
					return
				}
				tc.handler(w, r)
			}))
			defer server.Close()
			client := Client{BaseURL: server.URL, APIKey: "cle", HTTP: &http.Client{Timeout: 500 * time.Millisecond}}
			for name, forget := range map[string]func(context.Context, Account, int, string, *int) (Removal, error){
				"retrait": client.ForgetMedia, "demandes": client.ForgetRequests,
			} {
				_, err := forget(context.Background(), Account{}, 27205, "movie", nil)
				if err == nil {
					t.Fatalf("%s : aucune erreur", name)
				}
				if got := errors.Is(err, ErrUnconfirmed); got != tc.uncertain {
					t.Errorf("%s : incertain = %v, attendu %v (%v)", name, got, tc.uncertain, err)
				}
			}
		})
	}
}

// MediaHub éteint après avoir été reconnu : la connexion n'aboutit pas, rien
// n'est parti.
func TestARemovalThatNeverLeftIsCertain(t *testing.T) {
	Reset()
	t.Cleanup(Reset)
	client := Client{BaseURL: "http://127.0.0.1:1", APIKey: "cle", HTTP: &http.Client{Timeout: 5 * time.Second}}
	client.Remember(DialectV1)
	_, err := client.ForgetMedia(context.Background(), Account{}, 27205, "movie", nil)
	if !IsUnreachable(err) || errors.Is(err, ErrUnconfirmed) {
		t.Fatalf("erreur = %v", err)
	}
}

// Seerr : une panne au moment d'effacer arrête tout, et une panne après ne
// passe pas pour un refus.
func TestSeerrForgetStopsWhenTheManagerDoesNotAnswer(t *testing.T) {
	broken := func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusInternalServerError) }
	gone := func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) }
	admin := Account{ID: 1, Username: "admin"}

	client, fake := newFakeSeerr(t, ServiceJellyseerr, map[string]http.HandlerFunc{"DELETE /media/29/file": broken, "DELETE /media/29": gone})
	if _, err := client.ForgetMedia(context.Background(), admin, 603, "movie", nil); !errors.Is(err, ErrUnconfirmed) {
		t.Fatalf("gestionnaire en panne : %v", err)
	}
	for _, call := range fake.seen() {
		if strings.HasPrefix(call, "DELETE /media/29 ") {
			t.Fatal("la fiche est partie alors que Radarr suit encore le titre")
		}
	}

	client, _ = newFakeSeerr(t, ServiceJellyseerr, map[string]http.HandlerFunc{"DELETE /media/29/file": gone, "DELETE /media/29": func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusForbidden)
	}})
	if _, err := client.ForgetMedia(context.Background(), admin, 603, "movie", nil); !errors.Is(err, ErrUnconfirmed) {
		t.Fatalf("fichiers effacés, fiche refusée : %v", err)
	}
}
