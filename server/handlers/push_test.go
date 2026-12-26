package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/mediahub"
	"project-player/server/notify"
	"project-player/server/push"
	"project-player/server/webpush"
)

const pushToken = "jeton-de-lea"

func pushCall(t *testing.T, handle func(http.ResponseWriter, *http.Request), method string, body any) *httptest.ResponseRecorder {
	t.Helper()
	raw, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	request := httptest.NewRequest(method, "/api/me/push", bytes.NewReader(raw))
	request.Header.Set("Authorization", "Bearer "+pushToken)
	recorder := httptest.NewRecorder()
	handle(recorder, request)
	return recorder
}

func savePush(w http.ResponseWriter, r *http.Request) { SavePushSubscription(w, r, nil, 1) }

func phone(kinds ...string) pushSubscriptionRequest {
	return pushSubscriptionRequest{
		Endpoint: "https://fcm.googleapis.com/fcm/send/abc",
		P256DH:   "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
		Auth:     "BTBZMqHH6r4Tts7J_aSIgg",
		Language: "en",
		Kinds:    kinds,
	}
}

// seedPushUser ouvre une base avec léa, sa session et les droits donnés.
func seedPushUser(t *testing.T, manage, request bool) {
	t.Helper()
	seedRequestUser(t, 1, "lea")
	config.LoadCache()
	if _, err := database.DB.Exec(`UPDATE users SET perm_manage_settings = ?, perm_request_media = ? WHERE id = 1`, manage, request); err != nil {
		t.Fatal(err)
	}
	if err := storeSession(database.DB, pushToken, 1); err != nil {
		t.Fatal(err)
	}
}

func subscribePhone(t *testing.T, kinds ...string) {
	t.Helper()
	if recorder := pushCall(t, savePush, http.MethodPut, phone(kinds...)); recorder.Code != http.StatusNoContent {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestThePushKeyStaysTheSameAndIsNeverInTheSettings(t *testing.T) {
	seedPushUser(t, true, true)
	read := func() string {
		recorder := pushCall(t, func(w http.ResponseWriter, r *http.Request) { GetPushKey(w, r, nil, 1) }, http.MethodGet, nil)
		var answer pushKeyResponse
		if err := json.Unmarshal(recorder.Body.Bytes(), &answer); err != nil || answer.PublicKey == "" {
			t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
		}
		return answer.PublicKey
	}
	first := read()
	config.LoadCache() // redémarrage
	if read() != first {
		t.Error("la clé a changé : chaque appareil devrait se réabonner")
	}
	var private string
	if err := database.DB.QueryRow(`SELECT value FROM app_settings WHERE key = 'push_vapid_key'`).Scan(&private); err != nil {
		t.Fatal(err)
	}
	if _, err := webpush.ParseKey(private); err != nil {
		t.Fatal(err)
	}
	settings, err := json.Marshal(config.Snapshot())
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(settings), private) || strings.Contains(string(settings), "vapid") {
		t.Error("la clé privée sort par GET /api/settings")
	}
}

func TestThePhoneIsOnlyOfferedWhatTheCompanionCanTell(t *testing.T) {
	t.Setenv("MEDIAHUB_URL", "http://hub.test")
	t.Setenv("MEDIAHUB_API_KEY", "cle")
	for service, want := range map[string]int{"mediahub": 3, "overseerr": 2} {
		t.Setenv("REQUEST_SERVICE", service)
		if got := pushKinds(); len(got) != want {
			t.Errorf("%s : %v", service, got)
		}
	}
	t.Setenv("MEDIAHUB_URL", "")
	if got := pushKinds(); !slices.Equal(got, []push.Kind{push.KindTonightIdea}) {
		t.Errorf("sans compagnon : %v", got)
	}
}

func TestAPhoneSubscribesAndUnsubscribesItsOwnSession(t *testing.T) {
	seedPushUser(t, true, true)
	subscribePhone(t, "new_request", "from_the_future")
	subs, err := push.DevicesOf(database.DB, 1)
	if err != nil || len(subs) != 1 {
		t.Fatalf("%v, %v", subs, err)
	}
	if subs[0].Session != database.SessionTokenDigest(pushToken) || subs[0].Language != "en" || len(subs[0].Kinds) != 1 {
		t.Errorf("enregistré : %+v", subs[0])
	}
	pushCall(t, func(w http.ResponseWriter, r *http.Request) { DeletePushSubscription(w, r, nil, 1) }, http.MethodDelete, nil)
	if subs, _ := push.DevicesOf(database.DB, 1); len(subs) != 0 {
		t.Error("toujours abonné")
	}
}

func TestAnAddressOnTheLocalNetworkIsRefused(t *testing.T) {
	seedPushUser(t, true, true)
	body := phone("new_request")
	body.Endpoint = "https://192.168.1.1/reboot"
	if recorder := pushCall(t, savePush, http.MethodPut, body); recorder.Code != http.StatusBadRequest {
		t.Errorf("HTTP %d, attendu 400", recorder.Code)
	}
}

func TestPushCanBeTurnedOff(t *testing.T) {
	seedPushUser(t, true, true)
	if !slices.Contains(pingPayload().Capabilities, CapabilityPush) {
		t.Error("la capacité manque")
	}
	t.Setenv("PUSH_NOTIFICATIONS", "off")
	if slices.Contains(pingPayload().Capabilities, CapabilityPush) {
		t.Error("l'app s'abonnerait à un serveur qui n'envoie rien")
	}
	if recorder := pushCall(t, savePush, http.MethodPut, phone("new_request")); recorder.Code != http.StatusNotImplemented {
		t.Errorf("HTTP %d, attendu 501", recorder.Code)
	}
}

// sentMessages retient ce qui serait parti.
type sentMessages struct{ messages []push.Message }

func (s *sentMessages) send(_ push.Subscription, message push.Message) {
	s.messages = append(s.messages, message)
}

// captureNotices retient ce que la cloche envoie aux téléphones.
func captureNotices(t *testing.T) *sentMessages {
	t.Helper()
	sent, before := &sentMessages{}, notices.Send
	notices.Send = sent.send
	t.Cleanup(func() { notices.Send = before })
	return sent
}

func TestANewRequestIsAnnouncedOnceToTheAdministrator(t *testing.T) {
	seedPushUser(t, true, true)
	var asked []string
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests/feed": func(w http.ResponseWriter, r *http.Request) {
			after := r.URL.Query().Get("after")
			asked = append(asked, after)
			if after == "41" {
				_, _ = w.Write([]byte(`{"cursor":43,"requests":[
					{"id":42,"mediaType":"tv","tmdbId":1399,"title":"Game of Thrones","posterPath":"/got.jpg","seasons":[1],"requester":"paul"},
					{"id":43,"mediaType":"tv","tmdbId":1399,"title":"Game of Thrones","posterPath":"/got.jpg","seasons":[2],"requester":"paul"}]}`))
				return
			}
			cursor := after
			if cursor == "" {
				cursor = "41"
			}
			_, _ = fmt.Fprintf(w, `{"cursor":%s,"requests":[]}`, cursor)
		},
	})
	subscribePhone(t, "new_request")
	watch := newRequestWatch{cursors: map[int]int{}}
	sent := captureNotices(t)
	for range 3 {
		watch.check(context.Background(), time.Now())
	}
	if !slices.Equal(asked, []string{"", "41", "43"}) {
		t.Errorf("curseurs demandés : %q", asked)
	}
	if len(sent.messages) != 1 {
		t.Fatalf("%d messages, attendu 1 : %+v", len(sent.messages), sent.messages)
	}
	got := sent.messages[0]
	if got.Title != "New request from paul" || got.Body != "Game of Thrones · Seasons 1, 2" ||
		got.ID != 42 || got.TMDBID != 1399 || got.PosterPath == nil {
		t.Errorf("message : %+v", got)
	}
}

func TestSomeoneWhoIsNotAnAdministratorLearnsNothingOfOthersRequests(t *testing.T) {
	seedPushUser(t, false, true)
	v1Stub(t, map[string]http.HandlerFunc{})
	subscribePhone(t, "new_request")
	watch := newRequestWatch{cursors: map[int]int{1: 3}}
	sent := captureNotices(t)
	watch.check(context.Background(), time.Now()) // v1Stub refuse tout appel
	if len(sent.messages) != 0 {
		t.Errorf("annoncé : %+v", sent.messages)
	}
}

func statusChange(requester, previous, status string, season int, note string) mediahub.RequestEventData {
	data := mediahub.RequestEventData{PreviousStatus: previous, Request: mediahub.Request{
		// MediaHub numérote une demande par saison.
		ID: 40 + season, MediaType: "tv", TMDBID: 1399, Title: "Game of Thrones", Seasons: []int{season}, Status: status, Requester: requester,
	}}
	if note != "" {
		data.Request.Note = &note
	}
	return data
}

// updatesAfter joue des évènements et rend ce qui s'annonce, une fois le
// délai de regroupement passé.
func updatesAfter(t *testing.T, events ...mediahub.RequestEventData) []push.Message {
	t.Helper()
	sent := captureNotices(t)
	watch := newRequestUpdateWatch(time.Hour)
	for _, event := range events {
		watch.observe(event)
	}
	keys := []string{}
	for key := range watch.pending {
		keys = append(keys, key)
	}
	slices.Sort(keys)
	for _, key := range keys {
		watch.flush(key)
	}
	return sent.messages
}

func TestTheRequesterLearnsTheOutcomeInOneMessage(t *testing.T) {
	seedPushUser(t, false, true)
	subscribePhone(t, "request_update")
	cases := []struct {
		name   string
		events []mediahub.RequestEventData
		want   []string
	}{
		{"deux saisons arrivent ensemble",
			[]mediahub.RequestEventData{statusChange("Lea", "processing", "available", 2, ""), statusChange("Lea", "processing", "available", 1, "")},
			[]string{"Your request is available|Game of Thrones · Seasons 1, 2"}},
		{"acceptée", []mediahub.RequestEventData{statusChange("lea", "pending", "approved", 1, "")},
			[]string{"Your request is approved|Game of Thrones · Season 1"}},
		{"refusée, avec le motif", []mediahub.RequestEventData{statusChange("lea", "pending", "declined", 1, " Pas de place ")},
			[]string{"Your request is declined|Game of Thrones · Season 1\nPas de place"}},
		{"déjà acceptée, elle se télécharge", []mediahub.RequestEventData{statusChange("lea", "approved", "processing", 1, "")}, nil},
		{"rien n'a changé", []mediahub.RequestEventData{statusChange("lea", "available", "available", 1, "")}, nil},
		{"celle de quelqu'un d'autre", []mediahub.RequestEventData{statusChange("paul", "pending", "approved", 1, "")}, nil},
		{"sans nom", []mediahub.RequestEventData{statusChange("", "pending", "approved", 1, "")}, nil},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			var got []string
			for _, message := range updatesAfter(t, c.events...) {
				got = append(got, message.Title+"|"+message.Body)
			}
			if !slices.Equal(got, c.want) {
				t.Errorf("%q, attendu %q", got, c.want)
			}
		})
	}
}

// L'évènement « disponible » n'a pas toujours l'affiche ; les étapes d'avant, si.
func TestTheLastStepKeepsThePosterOfTheOthers(t *testing.T) {
	seedPushUser(t, false, true)
	receiveEverything(t)
	subscribeNewApp(t)
	poster := "/got.jpg"
	before := notify.Request(notify.RequestProgress, notify.Title{Name: "Game of Thrones", MediaType: "tv", TMDBID: 1399,
		PosterPath: &poster, Seasons: []int{1}}, notify.RequestDetail{Progress: 98}, nil, time.Now())
	before.UserID, before.RequestIDs = 1, []int{41}
	notices.Post(before)
	got := updatesAfter(t, statusChange("lea", "processing", "available", 1, ""))
	if len(got) != 1 || got[0].PosterPath == nil || *got[0].PosterPath != poster {
		t.Errorf("annoncé : %+v", got)
	}
}

func TestAnAvailabilityThatFlickersIsAnnouncedOnce(t *testing.T) {
	seedPushUser(t, false, true)
	subscribePhone(t, "request_update")
	sent := captureNotices(t)
	watch := newRequestUpdateWatch(time.Hour)
	for range 2 {
		watch.observe(statusChange("lea", "processing", "available", 1, ""))
		for key := range watch.pending {
			watch.flush(key)
		}
	}
	if len(sent.messages) != 1 {
		t.Errorf("%d annonces", len(sent.messages))
	}
}

// Refusée, redemandée, refusée encore : la seconde réponse se dit aussi.
func TestASecondRequestForTheSameTitleGetsItsOwnAnswer(t *testing.T) {
	seedPushUser(t, false, true)
	subscribePhone(t, "request_update")
	sent := captureNotices(t)
	watch := newRequestUpdateWatch(time.Hour)
	for id := range 2 {
		change := statusChange("lea", "pending", "declined", 1, "")
		change.Request.ID = 100 + id
		watch.observe(change)
		for key := range watch.pending {
			watch.flush(key)
		}
	}
	if len(sent.messages) != 2 {
		t.Errorf("%d annonces, attendu 2", len(sent.messages))
	}
}

// Sans cela, une demande faite dans la minute qui suit l'abonnement passerait
// pour ancienne au premier relevé.
func TestSubscribingStartsTheRequestWatchRightAway(t *testing.T) {
	seedPushUser(t, true, true)
	select {
	case <-newRequestPush.nudged:
	default:
	}
	subscribePhone(t, "new_request")
	select {
	case <-newRequestPush.nudged:
	default:
		t.Error("le premier relevé attend la minute")
	}
}
