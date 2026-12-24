package handlers

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/julienschmidt/httprouter"

	"project-player/server/database"
	"project-player/server/episodeorder"
	"project-player/server/httpx"
	"project-player/server/mediahub"
	"project-player/server/push"
)

// Le contrat avec MediaHub, vu d'Onyx (ADR-0089).
//
// contract/mediahub/ est une copie des exemples de MediaHub
// (docs/player-integration/v1/examples/ dans son dépôt) : ce que MediaHub
// écrit doit se lire ici sans rien perdre, et ce qu'Onyx envoie doit valoir
// le fichier. Changer un format, c'est changer le fichier des deux côtés.

const mediaHubContractDir = "../../contract/mediahub"

func mediaHubContract(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(mediaHubContractDir, name))
	if err != nil {
		t.Fatalf("contract/mediahub/%s : %v", name, err)
	}
	return data
}

// v1Stub monte un faux MediaHub v1 : routes sous V1Path, ping compris.
func v1Stub(t *testing.T, routes map[string]http.HandlerFunc) {
	t.Helper()
	companionStub(t, func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer cle" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		key := r.Method + " " + strings.TrimPrefix(r.URL.Path, mediahub.V1Path)
		if handler, ok := routes[key]; ok {
			handler(w, r)
			return
		}
		if key == "GET /ping" {
			_, _ = w.Write(mediaHubContract(t, "ping.json"))
			return
		}
		t.Errorf("appel inattendu à MediaHub : %s", key)
		http.NotFound(w, r)
	})
}

func seedRequestUser(t *testing.T, id int, name string) {
	t.Helper()
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "mediahub.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	if _, err := database.DB.Exec(`INSERT INTO users (id, username, password_hash) VALUES (?, ?, 'x')`, id, name); err != nil {
		t.Fatalf("insert user: %v", err)
	}
}

func TestMediaHubContractLinkTestReadsTheV1PingInTheNameOfTheAdmin(t *testing.T) {
	seedRequestUser(t, 1, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /ping": func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("X-Player-Username") != "lea" {
				t.Errorf("ping sans le compte de l'administrateur : %q", r.Header.Get("X-Player-Username"))
			}
			_, _ = w.Write(mediaHubContract(t, "ping.json"))
		},
	})
	result := runLinkTest(t, `{}`)
	if !result.OK || result.Service != "mediahub" || result.Version != "0.9.691" || len(result.Notes) != 0 {
		t.Fatalf("résultat = %+v", result)
	}
}

func TestLinkTestSaysWhatMediaHubStillMisses(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /ping": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","version":"1.0.0","apiVersion":1,"features":[],"webhookConfigured":false,"user":{"linked":false,"id":0,"name":"admin","role":"user","can":{}}}`))
		},
	})
	result := runLinkTest(t, `{}`)
	if !result.OK || len(result.Notes) != 2 ||
		!strings.Contains(result.Notes[0], "« admin »") || !strings.Contains(result.Notes[1], "ONYX_WEBHOOK_URL") {
		t.Fatalf("réserves = %+v", result)
	}
}

func TestLinkTestSaysMediaHubRefusesTheKey(t *testing.T) {
	v1Stub(t, nil)
	refused := runLinkTest(t, `{"mediahub_api_key":"autre"}`)
	if refused.OK || refused.Service != "mediahub" || !strings.Contains(refused.Message, "refuse") {
		t.Fatalf("clé refusée = %+v", refused)
	}
}

func TestMediaHubContractAvailabilityKeepsSeasonsAndTheReasonToWait(t *testing.T) {
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /availability/1399": func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("type") != "tv" {
				t.Errorf("type = %q", r.URL.Query().Get("type"))
			}
			_, _ = w.Write(mediaHubContract(t, "availability.json"))
		},
	})
	got := fetchMediaHubAvailability(1399, "tv", httpx.Fast)
	if got == nil || got.Status != "partial" || len(got.Seasons) != 2 || got.Seasons[1].Status != "processing" || got.Seasons[0].TotalEpisodes != 10 {
		t.Fatalf("disponibilité lue = %+v", got)
	}
	// L'ordre de diffusion se dit par un groupe vide, pas par l'absence du
	// champ (mediahub_episode_order_test.go).
	if got.EpisodeOrder == nil || got.EpisodeOrder.GroupID != "" || got.EpisodeOrder.Seasons == nil {
		t.Errorf("ordre d'épisodes lu = %+v", got.EpisodeOrder)
	}
}

func TestMediaHubContractCatalogPageGoesOutInOneBatch(t *testing.T) {
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /availability": func(w http.ResponseWriter, r *http.Request) {
			body, _ := io.ReadAll(r.Body)
			sameContractJSON(t, "mediahub", mediaHubContract(t, "availability_batch_request.json"), "availability_batch_request.json", body)
			_, _ = w.Write(mediaHubContract(t, "availability_batch.json"))
		},
	})
	items := []catalogItem{{ID: 603, MediaType: "movie"}, {ID: 1399, MediaType: "tv"}}
	enrichFromMediaHub(items)
	if items[0].Status != "available" || items[1].Status != "partial" {
		t.Fatalf("statuts lus = %q %q", items[0].Status, items[1].Status)
	}
}

func TestMediaHubContractRequestIsRelayedAsSentWithTheAccount(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /requests": func(w http.ResponseWriter, r *http.Request) {
			body, _ := io.ReadAll(r.Body)
			sameContractJSON(t, "mediahub", mediaHubContract(t, "request_create.json"), "request_create.json", body)
			// L'id survit à tout ; MediaHub y lie le compte (ADR-0090).
			if r.Header.Get("X-Player-Username") != "lea" || r.Header.Get("X-Player-Id") != "3" {
				t.Errorf("compte transmis : %q / %q", r.Header.Get("X-Player-Username"), r.Header.Get("X-Player-Id"))
			}
			w.WriteHeader(http.StatusCreated)
			_, _ = w.Write(mediaHubContract(t, "request_create_response.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubRequest(recorder, httptest.NewRequest(http.MethodPost, "/api/requests", bytes.NewReader(mediaHubContract(t, "request_create.json"))), nil, 3)
	if recorder.Code != http.StatusCreated {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestMyRequestsFromMediaHubComeAsLotsWithTheReasonToWait(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("scope") != "mine" || r.Header.Get("X-Player-Username") != "lea" {
				t.Errorf("liste demandée : %s pour %q", r.URL.RawQuery, r.Header.Get("X-Player-Username"))
			}
			_, _ = w.Write(mediaHubContract(t, "requests_list.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubMyRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/mine", nil), nil, 3)
	var got myRequestsResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &got); err != nil || recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	if len(got.Requests) != 1 {
		t.Fatalf("lots = %+v", got.Requests)
	}
	lot := got.Requests[0]
	if lot.TMDBID != 603 || lot.Status != "approved" || lot.Waiting == nil ||
		lot.Waiting.ReleaseDate != "2026-12-01T00:00:00Z" || len(lot.RequestIDs) != 1 || lot.RequestIDs[0] != 40 {
		t.Fatalf("lot = %+v", lot)
	}
}

func TestMyRequestsFollowMediaHubPages(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	pages := 0
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, r *http.Request) {
			pages++
			if r.URL.Query().Get("before") == "" {
				_, _ = w.Write([]byte(`{"requests":[{"id":9,"mediaType":"tv","tmdbId":1399,"seasons":[2],"status":"pending"}],"nextBefore":9}`))
				return
			}
			_, _ = w.Write([]byte(`{"requests":[{"id":8,"mediaType":"tv","tmdbId":1399,"seasons":[1],"status":"available"}],"nextBefore":null}`))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubMyRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/mine", nil), nil, 3)
	var got myRequestsResponse
	_ = json.Unmarshal(recorder.Body.Bytes(), &got)
	if pages != 2 || len(got.Requests) != 1 || got.Requests[0].Status != "partial" || len(got.Requests[0].SeasonStatuses) != 2 {
		t.Fatalf("%d pages, lots = %+v", pages, got.Requests)
	}
}

func TestMediaHubContractFeedLeavesOutTheReadersOwnRequests(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests/feed": func(w http.ResponseWriter, r *http.Request) {
			if r.URL.RawQuery != "after=41" {
				t.Errorf("curseur relayé : %q", r.URL.RawQuery)
			}
			_, _ = w.Write(mediaHubContract(t, "request_feed.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubRequestFeed(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/feed?after=41", nil), nil, 1)
	var feed mediahub.Feed
	if err := json.Unmarshal(recorder.Body.Bytes(), &feed); err != nil || recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	if feed.Cursor != 42 || len(feed.Requests) != 1 || feed.Requests[0].Requester != "lea" || feed.Requests[0].ID != 41 {
		t.Fatalf("flux = %+v", feed)
	}

	// La même demande, lue par « lea », ne la notifie pas d'elle-même.
	seedRequestUser(t, 2, "Lea")
	recorder = httptest.NewRecorder()
	MediaHubRequestFeed(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/feed?after=41", nil), nil, 2)
	_ = json.Unmarshal(recorder.Body.Bytes(), &feed)
	if len(feed.Requests) != 0 {
		t.Fatalf("flux de lea = %+v", feed.Requests)
	}
}

func TestMediaHubContractModerationSendsTheDecisionForEachLine(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	var patched []string
	decline := func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		sameContractJSON(t, "mediahub", mediaHubContract(t, "request_moderate.json"), "request_moderate.json", body)
		patched = append(patched, r.URL.Path)
		_, _ = w.Write(mediaHubContract(t, "request_detail.json"))
	}
	v1Stub(t, map[string]http.HandlerFunc{"PATCH /requests/41": decline, "PATCH /requests/42": decline})

	recorder := httptest.NewRecorder()
	body := `{"requestIds":[41,42],"action":"decline","reason":"Doublon avec une demande existante"}`
	MediaHubModerateRequests(recorder, httptest.NewRequest(http.MethodPost, "/api/requests/moderation", strings.NewReader(body)), nil, 1)
	if recorder.Code != http.StatusOK || len(patched) != 2 {
		t.Fatalf("HTTP %d, %d lignes : %s", recorder.Code, len(patched), recorder.Body.String())
	}
}

func TestModerationRelaysMediaHubsRefusal(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	v1Stub(t, map[string]http.HandlerFunc{
		"DELETE /requests/41": func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusForbidden)
			_, _ = w.Write([]byte(`{"error":"Forbidden","code":"forbidden"}`))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubModerateRequests(recorder, httptest.NewRequest(http.MethodPost, "/api/requests/moderation", strings.NewReader(`{"requestIds":[41],"action":"delete"}`)), nil, 1)
	if recorder.Code != http.StatusForbidden || !strings.Contains(recorder.Body.String(), "forbidden") {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestModerationRefusesAnUnknownAction(t *testing.T) {
	for _, body := range []string{`{"requestIds":[1],"action":"ban"}`, `{"requestIds":[],"action":"approve"}`, `{"requestIds":[0],"action":"approve"}`} {
		recorder := httptest.NewRecorder()
		MediaHubModerateRequests(recorder, httptest.NewRequest(http.MethodPost, "/api/requests/moderation", strings.NewReader(body)), nil, 1)
		if recorder.Code != http.StatusBadRequest {
			t.Errorf("%s : HTTP %d, attendu 400", body, recorder.Code)
		}
	}
}

func TestMediaHubContractAccessCarriesTheAccountsRights(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, nil)
	recorder := httptest.NewRecorder()
	MediaHubRequestAccess(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/access", nil), nil, 3)
	var access mediahub.Access
	if err := json.Unmarshal(recorder.Body.Bytes(), &access); err != nil {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	if access.Service != "mediahub" || !access.Linked || !access.Can.Request || access.Can.Moderate {
		t.Fatalf("droits = %+v", access)
	}
}

// Un compte sans homonyme chez MediaHub : celui qui annonce my-requests-by-name
// lui rend ses demandes par son nom, un plus ancien non. Le test du lien et
// les droits du compte le disent.
func TestAnUnknownNameFindsItsRequestsOnlyWhereMediaHubSaysSo(t *testing.T) {
	cases := []struct {
		name     string
		features string
		want     bool
		note     string
	}{
		{"MediaHub à jour", `"my-requests","my-requests-by-name"`, true, "retrouve ses demandes par son nom"},
		{"MediaHub d'avant", `"my-requests"`, false, "sans retrouver ses demandes"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			seedRequestUser(t, 1, "admin")
			v1Stub(t, map[string]http.HandlerFunc{
				"GET /ping": func(w http.ResponseWriter, _ *http.Request) {
					_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","version":"1.0.0","apiVersion":1,"features":[` + c.features +
						`],"webhookConfigured":true,"user":{"linked":false,"id":0,"name":"admin","role":"user","can":{"request":true}}}`))
				},
			})
			recorder := httptest.NewRecorder()
			MediaHubRequestAccess(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/access", nil), nil, 1)
			var access mediahub.Access
			if err := json.Unmarshal(recorder.Body.Bytes(), &access); err != nil {
				t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
			}
			if access.Linked || access.RequestsByName != c.want {
				t.Fatalf("droits = %+v", access)
			}
			result := runLinkTest(t, `{}`)
			if !result.OK || len(result.Notes) != 1 || !strings.Contains(result.Notes[0], "« admin »") ||
				!strings.Contains(result.Notes[0], c.note) {
				t.Fatalf("réserves = %+v", result)
			}
		})
	}
}

func TestSeasonChoiceFollowsMediaHubsAllSeasonsSetting(t *testing.T) {
	cases := []struct {
		name string
		ping string
		want bool
	}{
		{"réglage coupé", `"requestAllSeasons":false,`, true},
		{"toutes les saisons forcées", `"requestAllSeasons":true,`, false},
		{"MediaHub d'avant le champ", ``, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			seedRequestUser(t, 3, "lea")
			v1Stub(t, map[string]http.HandlerFunc{
				"GET /ping": func(w http.ResponseWriter, _ *http.Request) {
					_, _ = w.Write([]byte(`{"status":"ok","service":"mediahub","version":"1.0.0","apiVersion":1,` + c.ping + `"user":{"linked":true,"id":3,"name":"lea","role":"Membre","can":{"request":true}}}`))
				},
			})
			recorder := httptest.NewRecorder()
			MediaHubRequestAccess(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/access", nil), nil, 3)
			var access mediahub.Access
			if err := json.Unmarshal(recorder.Body.Bytes(), &access); err != nil {
				t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
			}
			if access.SeasonChoice != c.want {
				t.Fatalf("seasonChoice = %v, attendu %v", access.SeasonChoice, c.want)
			}
		})
	}
}

func TestOnyxHubOffersNoModeration(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	hubStub(t, func(w http.ResponseWriter, r *http.Request) { http.NotFound(w, r) })
	recorder := httptest.NewRecorder()
	MediaHubAllRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/all", nil), nil, 1)
	if recorder.Code != http.StatusNotImplemented {
		t.Fatalf("HTTP %d, attendu 501", recorder.Code)
	}
}

// postEvent envoie un évènement signé comme MediaHub le signe.
func postEvent(t *testing.T, body []byte, key, signKey string) *httptest.ResponseRecorder {
	t.Helper()
	signature := ""
	if signKey != "" {
		signature = "sha256=" + hex.EncodeToString(mediahub.Sign(body, signKey))
	}
	return postEventSigned(t, body, key, signature)
}

func postEventSigned(t *testing.T, body []byte, key, signature string) *httptest.ResponseRecorder {
	t.Helper()
	mediahub.Reset()
	request := httptest.NewRequest(http.MethodPost, "/api/integrations/mediahub/events", bytes.NewReader(body))
	if key != "" {
		request.Header.Set("Authorization", "Bearer "+key)
	}
	if signature != "" {
		request.Header.Set("X-MediaHub-Signature", signature)
	}
	recorder := httptest.NewRecorder()
	MediaHubEvents(recorder, request, nil)
	return recorder
}

func TestMediaHubContractImportEventForgetsTheCachedStatus(t *testing.T) {
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	mediaHubStatusCache.Put("1399", map[int]string{1: "processing"})
	if recorder := postEvent(t, mediaHubContract(t, "event_media_imported.json"), "cle", "cle"); recorder.Code != http.StatusAccepted {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	if _, ok := mediaHubStatusCache.Get("1399"); ok {
		t.Fatal("le statut en cache aurait masqué la saison qui vient d'arriver")
	}
}

func TestMediaHubContractRequestEventsAreAccepted(t *testing.T) {
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	// Le vrai guetteur annoncerait le changement trois secondes plus tard, en
	// lisant la base d'un autre test pendant que celui-ci la remplace.
	previous := requestUpdatePush
	requestUpdatePush = newRequestUpdateWatch(time.Hour, func(push.Subscription, push.Message) {})
	t.Cleanup(func() { requestUpdatePush = previous })
	for _, name := range []string{"event_request_created.json", "event_request_status_changed.json"} {
		mediaHubStatusCache.Put("1399", map[int]string{1: "pending"})
		if recorder := postEvent(t, mediaHubContract(t, name), "cle", "cle"); recorder.Code != http.StatusAccepted {
			t.Errorf("%s : HTTP %d : %s", name, recorder.Code, recorder.Body.String())
		}
		if _, ok := mediaHubStatusCache.Get("1399"); ok {
			t.Errorf("%s : statut en cache gardé", name)
		}
	}
	if len(requestUpdatePush.pending) != 1 {
		t.Errorf("%d annonces en attente pour le demandeur, attendu 1", len(requestUpdatePush.pending))
	}
}

func TestMediaHubEventsNeedTheKeyAndTheSignature(t *testing.T) {
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	body := mediaHubContract(t, "event_media_imported.json")
	cases := map[string]*httptest.ResponseRecorder{
		"sans clé":           postEvent(t, body, "", "cle"),
		"mauvaise clé":       postEvent(t, body, "autre", "cle"),
		"sans signature":     postEvent(t, body, "cle", ""),
		"signé d'une autre":  postEvent(t, body, "cle", "autre"),
		"corps changé après": postEventSigned(t, append(bytes.Clone(body), ' '), "cle", "sha256="+hex.EncodeToString(mediahub.Sign(body, "cle"))),
	}
	for name, recorder := range cases {
		if recorder.Code != http.StatusUnauthorized {
			t.Errorf("%s : HTTP %d, attendu 401", name, recorder.Code)
		}
	}
}

func TestMediaHubEventsTolerateAnUnknownEvent(t *testing.T) {
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	body := []byte(`{"id":"e-unknown","event":"request.renamed","apiVersion":1,"data":{}}`)
	if recorder := postEvent(t, body, "cle", "cle"); recorder.Code != http.StatusAccepted {
		t.Fatalf("HTTP %d, attendu 202 : une version plus récente de MediaHub peut en ajouter", recorder.Code)
	}
}

func TestMediaHubEventsAreAppliedOncePerDelivery(t *testing.T) {
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	body := mediaHubContract(t, "event_media_imported.json")
	signature := "sha256=" + hex.EncodeToString(mediahub.Sign(body, "cle"))
	postEventSigned(t, body, "cle", signature)

	// MediaHub réessaie la même livraison : elle est acceptée sans être rejouée.
	mediaHubStatusCache.Put("1399", map[int]string{1: "processing"})
	request := httptest.NewRequest(http.MethodPost, "/api/integrations/mediahub/events", bytes.NewReader(body))
	request.Header.Set("Authorization", "Bearer cle")
	request.Header.Set("X-MediaHub-Signature", signature)
	recorder := httptest.NewRecorder()
	MediaHubEvents(recorder, request, nil)
	if recorder.Code != http.StatusAccepted {
		t.Fatalf("HTTP %d", recorder.Code)
	}
	if _, ok := mediaHubStatusCache.Get("1399"); !ok {
		t.Fatal("la même livraison a été appliquée deux fois")
	}
}

// Le suivi par release : ce que MediaHub écrit de chaque release (étape,
// état, vitesse, fichier en cours de copie…) arrive à l'app sans qu'un champ
// se perde, résumé d'avant compris.
func TestMediaHubContractProgressRelaysEachReleaseUntouched(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /progress/1399": func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("type") != "tv" || r.Header.Get("X-Player-Username") != "lea" {
				t.Errorf("suivi demandé : %s pour %q", r.URL.RawQuery, r.Header.Get("X-Player-Username"))
			}
			_, _ = w.Write(mediaHubContract(t, "progress.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubProgress(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/progress?tmdbId=1399&type=tv", nil), nil, 3)
	if recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	var want, have interface{}
	if err := json.Unmarshal(mediaHubContract(t, "progress.json"), &want); err != nil {
		t.Fatalf("contract/mediahub/progress.json illisible : %v", err)
	}
	if err := json.Unmarshal(recorder.Body.Bytes(), &have); err != nil {
		t.Fatalf("réponse illisible : %v", err)
	}
	if !reflect.DeepEqual(want, have) {
		t.Fatalf("Onyx perd ou change un champ du suivi de MediaHub (contract/mediahub/progress.json).\nRendu à l'app : %s", recorder.Body.String())
	}
}

// Un MediaHub d'avant le suivi par release ne rend pas `transfers` : l'app
// reçoit une liste vide, pas null, et retombe sur le résumé.
func TestMediaHubProgressWithoutTransfersRendersAnEmptyList(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /progress/603": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"active":true,"downloading":true,"download":{"progress":10,"timeleft":null,"speed":null,"size":null,"sizeLeft":null,"releaseTitle":"Matrix"},"imports":[]}`))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubProgress(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/progress?tmdbId=603&type=movie", nil), nil, 3)
	if !strings.Contains(recorder.Body.String(), `"transfers":[]`) {
		t.Fatalf("transfers attendu vide : %s", recorder.Body.String())
	}
}

// Une demande en route dit où en est son titre sur le parcours : l'app en
// tire les quatre étapes de « Mes demandes ».
func TestMyRequestsCarryWhereTheTitleStandsOnItsJourney(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write(mediaHubContract(t, "requests_list_downloading.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubMyRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/mine", nil), nil, 3)
	var got myRequestsResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &got); err != nil || recorder.Code != http.StatusOK || len(got.Requests) != 1 {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	transfer := got.Requests[0].Transfer
	if transfer == nil || transfer.Step != "download" || transfer.State != "active" || transfer.Progress != 80.8 || transfer.Count != 2 {
		t.Fatalf("parcours du lot = %+v", transfer)
	}
}

// Une demande arrivée depuis peu garde le temps mis à chaque étape : la carte
// de « Mes demandes » le montre dix heures au lieu de se réduire à
// « Disponible ».
func TestMyRequestsCarryWhatJustArrivedAndTheTimeItTook(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write(mediaHubContract(t, "requests_list_arrived.json"))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubMyRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/mine", nil), nil, 3)
	var got myRequestsResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &got); err != nil || recorder.Code != http.StatusOK || len(got.Requests) != 1 {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	lot := got.Requests[0]
	arrived := lot.Arrived
	if lot.Status != "available" || arrived == nil || arrived.Count != 1 || arrived.ImportedAt != "2026-11-30T20:06:46.000Z" {
		t.Fatalf("arrivée du lot = %s, %+v", lot.Status, arrived)
	}
	recap := arrived.Recap
	if recap.WaitSeconds == nil || *recap.WaitSeconds != 12 || recap.DownloadSeconds == nil || *recap.DownloadSeconds != 92 ||
		recap.ImportSeconds == nil || *recap.ImportSeconds != 14 || recap.TransferSeconds != 106 || recap.TotalSeconds != 118 {
		t.Fatalf("récap = %+v", recap)
	}
}

// Relancer un import échoué : Onyx demande à MediaHub, au nom du compte, de
// le remettre en file ; le refus de MediaHub (rien à relancer) passe tel quel.
func TestRetryImportAsksMediaHubInTheNameOfTheAccount(t *testing.T) {
	seedRequestUser(t, 1, "admin")
	asked := ""
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /transfers/812/import": func(w http.ResponseWriter, r *http.Request) {
			asked = r.Header.Get("X-Player-Username")
			_, _ = w.Write([]byte(`{"success":true}`))
		},
		"POST /transfers/813/import": func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusConflict)
			_, _ = w.Write([]byte(`{"error":"L’import ne peut pas être relancé.","code":"conflict"}`))
		},
	})

	retry := func(id string) *httptest.ResponseRecorder {
		recorder := httptest.NewRecorder()
		MediaHubRetryImport(recorder, httptest.NewRequest(http.MethodPost, "/api/requests/transfers/"+id+"/import", nil),
			httprouter.Params{{Key: "id", Value: id}}, 1)
		return recorder
	}
	if done := retry("812"); done.Code != http.StatusOK || asked != "admin" {
		t.Fatalf("HTTP %d pour %q : %s", done.Code, asked, done.Body.String())
	}
	if refused := retry("813"); refused.Code != http.StatusConflict || !strings.Contains(refused.Body.String(), "relancé") {
		t.Fatalf("refus de MediaHub non relayé : HTTP %d %s", refused.Code, refused.Body.String())
	}
	if bad := retry("abc"); bad.Code != http.StatusBadRequest {
		t.Fatalf("identifiant invalide accepté : HTTP %d", bad.Code)
	}
}

// Sorraa nomme les fichiers de Blue Box dans le groupe « Seasons » et le dit
// (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie) : Onyx retient l'ordre,
// pour lire S02E05 comme l'épisode 30 de la diffusion TMDB.
func TestMediaHubContractImportEventCarriesTheEpisodeOrder(t *testing.T) {
	setupAuthDB(t)
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	if recorder := postEvent(t, mediaHubContract(t, "event_media_renamed.json"), "cle", "cle"); recorder.Code != http.StatusAccepted {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	var groupID, source string
	if err := database.DB.QueryRow(`SELECT group_id, source FROM show_episode_orders WHERE tmdb_id = 207347`).Scan(&groupID, &source); err != nil {
		t.Fatalf("ordre non retenu : %v", err)
	}
	if groupID != "6ac230bc8528f5c94746ac93" || source != episodeorder.SourceManager {
		t.Errorf("ordre = %q (%s)", groupID, source)
	}
}

// Radarr, Sonarr ou un sorraa plus ancien ne disent rien de l'ordre : celui
// qu'Onyx connaît reste.
func TestMediaHubContractImportEventWithoutOrderKeepsTheKnownOne(t *testing.T) {
	setupAuthDB(t)
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	if _, err := episodeorder.Set(1399, "g", episodeorder.SourceManager); err != nil {
		t.Fatal(err)
	}
	if recorder := postEvent(t, mediaHubContract(t, "event_media_imported.json"), "cle", "cle"); recorder.Code != http.StatusAccepted {
		t.Fatalf("HTTP %d", recorder.Code)
	}
	var groupID string
	if err := database.DB.QueryRow(`SELECT group_id FROM show_episode_orders WHERE tmdb_id = 1399`).Scan(&groupID); err != nil || groupID != "g" {
		t.Errorf("ordre = %q, %v", groupID, err)
	}
}

func TestASilentMediaHubIsToldApartFromATitleItDoesNotKnow(t *testing.T) {
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /availability/603": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"status":"unknown"}`))
		},
		"GET /availability/604": func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusBadGateway)
		},
	})
	if got, unreachable := titleAvailability(603, "movie", httpx.Fast); got == nil || unreachable {
		t.Fatalf("titre inconnu de MediaHub = %+v, muet = %v", got, unreachable)
	}
	if got, unreachable := titleAvailability(604, "movie", httpx.Fast); got != nil || !unreachable {
		t.Fatalf("MediaHub en panne = %+v, muet = %v", got, unreachable)
	}
}
