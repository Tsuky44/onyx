package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"

	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

const playingState = `{"playback":"playing","media":{"id":7,"title":"Pilote","show_title":"Severance","season":1,"episode":1},
"position_ms":61000,"duration_ms":3300000,"rate":1,"skip_intro":true,"skip_recap":true,"next_episode":{"id":8,"title":"Half Loop"},
"audio":[{"id":"a1","label":"Anglais 5.1","selected":true}],"subtitles":[{"id":"s2","label":"Français","selected":false}],
"prompt":"next_up","prompt_seconds":8,
"settings":[{"setting":"quality","choices":[{"id":"auto","label":"Auto","detail":"1080p","selected":true},{"id":"720p","label":"720p"}]}]}`

func publishRemoteState(t *testing.T, userID int, token, body string) int {
	t.Helper()
	rec := httptest.NewRecorder()
	PublishRemoteState(rec, remoteRequest("PUT", "/", token, body), nil, userID)
	return rec.Code
}

func readRemoteState(t *testing.T, userID int, token string, device int64) (int, remoteStateResponse) {
	t.Helper()
	rec := httptest.NewRecorder()
	ps := httprouter.Params{{Key: "id", Value: strconv.FormatInt(device, 10)}}
	WaitRemoteDeviceState(rec, remoteRequest("GET", "/", token, ""), ps, userID)
	var out remoteStateResponse
	if rec.Code == http.StatusOK {
		if err := json.NewDecoder(rec.Body).Decode(&out); err != nil {
			t.Fatalf("decode state: %v", err)
		}
	}
	return rec.Code, out
}

func TestTheRemoteReadsWhatTheTVPublished(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", true, models.DefaultPermissions())
	alex := createTestUser(t, "alex", false, models.DefaultPermissions())
	openRemoteSession(t, lea, "lea-phone")
	tv := openRemoteSession(t, lea, "lea-tv")
	openRemoteSession(t, alex, "alex-phone")
	joinRemoteInbox(t, lea, "lea-tv")

	if code := publishRemoteState(t, lea, "lea-tv", playingState); code != http.StatusNoContent {
		t.Fatalf("publish: %d, want 204", code)
	}
	code, got := readRemoteState(t, lea, "lea-phone", tv)
	if code != http.StatusOK || !got.Reachable || got.OtherProfile || got.Version == 0 {
		t.Fatalf("state: %d %+v", code, got)
	}
	s := got.State
	if s == nil || s.Playback != "playing" || s.Media == nil || s.Media.ID != 7 || !s.SkipIntro || !s.SkipRecap ||
		s.NextEpisode == nil || len(s.Audio) != 1 || s.Prompt != "next_up" || s.PromptSeconds != 8 ||
		len(s.Settings) != 1 || s.Settings[0].Key != "quality" || s.Settings[0].Choices[0].Detail != "1080p" {
		t.Fatalf("state = %+v", s)
	}
	if code, _ := readRemoteState(t, alex, "alex-phone", tv); code != http.StatusNotFound {
		t.Fatalf("another account reads the TV: %d, want 404", code)
	}
}

func TestAnUnreadableStateIsRefused(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", true, models.DefaultPermissions())
	openRemoteSession(t, lea, "lea-tv")
	for name, body := range map[string]string{
		"unknown playback":      `{"playback":"rewinding","media":{"id":7}}`,
		"playing nothing":       `{"playback":"playing"}`,
		"negative position":     `{"playback":"paused","media":{"id":7},"position_ms":-5}`,
		"two selected tracks":   `{"playback":"paused","media":{"id":7},"audio":[{"id":"a","selected":true},{"id":"b","selected":true}]}`,
		"track id with a space": `{"playback":"paused","media":{"id":7},"subtitles":[{"id":"s 1"}]}`,
		"unknown question":      `{"playback":"paused","media":{"id":7},"prompt":"rate_us"}`,
		"unknown setting":       `{"playback":"paused","media":{"id":7},"settings":[{"setting":"volume","choices":[]}]}`,
		"setting twice":         `{"playback":"paused","media":{"id":7},"settings":[{"setting":"speed","choices":[]},{"setting":"speed","choices":[]}]}`,
		"not json":              `playing`,
	} {
		if code := publishRemoteState(t, lea, "lea-tv", body); code != http.StatusBadRequest {
			t.Errorf("%s: %d, want 400", name, code)
		}
	}
	if code := publishRemoteState(t, lea, "lea-tv", `{"playback":"idle","media":{"id":7}}`); code != http.StatusNoContent {
		t.Fatalf("idle: %d, want 204", code)
	}
}

func TestATVShowingSomeoneElseListensWithoutTelling(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", true, models.DefaultPermissions())
	openRemoteSession(t, lea, "lea-phone")
	tv := openRemoteSession(t, lea, "lea-tv")
	movie := insertMediaRow(t, "movie", "Dune", "/films/dune.mkv", 0)
	joinRemoteInbox(t, lea, "lea-tv")
	if code := publishRemoteState(t, lea, "lea-tv", playingState); code != http.StatusNoContent {
		t.Fatalf("publish: %d", code)
	}
	// Une autre personne prend la télé, qui garde le compte de Léa en écoute.
	listenRemoteInbox(t, lea, "lea-tv", false)

	rec := httptest.NewRecorder()
	ListRemoteDevices(rec, remoteRequest("GET", "/", "lea-phone", ""), nil, lea)
	var list remoteDevicesResponse
	if err := json.NewDecoder(rec.Body).Decode(&list); err != nil {
		t.Fatalf("decode devices: %v", err)
	}
	if len(list.Devices) != 1 || !list.Devices[0].Reachable || !list.Devices[0].OtherProfile || list.Devices[0].Playing != nil {
		t.Fatalf("devices = %+v, want the TV reachable on another profile", list.Devices)
	}
	if _, got := readRemoteState(t, lea, "lea-phone", tv); got.State != nil || !got.OtherProfile {
		t.Fatalf("state of another profile leaked: %+v", got)
	}

	// Un envoi l'y attend quand même : c'est lui qui fera passer la télé sur Léa.
	rec = httptest.NewRecorder()
	ps := httprouter.Params{{Key: "id", Value: strconv.FormatInt(tv, 10)}}
	body := `{"action":"play","media_id":` + strconv.Itoa(movie) + `,"from_start":true}`
	SendRemoteCommand(rec, remoteRequest("POST", "/", "lea-phone", body), ps, lea)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("send: %d, want 204", rec.Code)
	}
}

func TestTheNewCommandsReachTheTV(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", true, models.DefaultPermissions())
	openRemoteSession(t, lea, "lea-phone")
	tv := openRemoteSession(t, lea, "lea-tv")
	joinRemoteInbox(t, lea, "lea-tv")
	ps := httprouter.Params{{Key: "id", Value: strconv.FormatInt(tv, 10)}}
	for _, body := range []string{
		`{"action":"seek_by","delta_seconds":-10}`,
		`{"action":"skip_intro"}`,
		`{"action":"set_subtitle","track":"s2"}`,
		`{"action":"answer","prompt":"still_watching","accept":true}`,
	} {
		rec := httptest.NewRecorder()
		SendRemoteCommand(rec, remoteRequest("POST", "/", "lea-phone", body), ps, lea)
		if rec.Code != http.StatusNoContent {
			t.Fatalf("send %s: %d, want 204", body, rec.Code)
		}
	}
	rec := httptest.NewRecorder()
	SendRemoteCommand(rec, remoteRequest("POST", "/", "lea-phone", `{"action":"seek_by","delta_seconds":0}`), ps, lea)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("seek_by 0: %d, want 400", rec.Code)
	}

	rec = httptest.NewRecorder()
	PollRemoteInbox(rec, remoteRequest("GET", "/?since=0", "lea-tv", ""), nil, lea)
	var inbox remoteInboxResponse
	if err := json.NewDecoder(rec.Body).Decode(&inbox); err != nil {
		t.Fatalf("decode inbox: %v", err)
	}
	if len(inbox.Commands) != 4 {
		t.Fatalf("commands = %+v", inbox.Commands)
	}
	c := inbox.Commands
	if c[0].Delta != -10 || c[1].Action != "skip_intro" || c[2].Track != "s2" ||
		c[3].Prompt != "still_watching" || !c[3].Accept {
		t.Fatalf("commands = %+v", c)
	}
}
