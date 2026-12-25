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

	"project-player/server/database"
	"project-player/server/hoststats"
	"project-player/server/i18n"
	"project-player/server/notify"

	"github.com/julienschmidt/httprouter"
)

// noticeCall appelle une route des notifications au nom de léa.
func noticeCall(t *testing.T, handle httprouter.Handle, method, id string, body any) *httptest.ResponseRecorder {
	t.Helper()
	raw, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	request := httptest.NewRequest(method, "/api/me/notifications", bytes.NewReader(raw))
	request.Header.Set("Authorization", "Bearer "+pushToken)
	recorder := httptest.NewRecorder()
	handle(recorder, request, httprouter.Params{{Key: "id", Value: id}})
	return recorder
}

func as(userID int, handle func(http.ResponseWriter, *http.Request, httprouter.Params, int)) httprouter.Handle {
	return func(w http.ResponseWriter, r *http.Request, ps httprouter.Params) { handle(w, r, ps, userID) }
}

func readAnswer[T any](t *testing.T, recorder *httptest.ResponseRecorder) T {
	t.Helper()
	var out T
	if err := json.Unmarshal(recorder.Body.Bytes(), &out); err != nil || recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	return out
}

func subscribeNewApp(t *testing.T) {
	t.Helper()
	body := phone()
	body.FollowsAccount = true
	if recorder := pushCall(t, savePush, http.MethodPut, body); recorder.Code != http.StatusNoContent {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func bellKinds(t *testing.T, userID int) []notify.Kind {
	t.Helper()
	bell, err := notices.BellOf(userID, i18n.Default, time.UTC)
	if err != nil {
		t.Fatal(err)
	}
	kinds := []notify.Kind{}
	for _, item := range bell.Items {
		kinds = append(kinds, item.Kind)
	}
	return kinds
}

func seedMedia(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := database.DB.Exec(sql, args...); err != nil {
		t.Fatal(err)
	}
}

func TestThePersonLeavesTheirGroupAndComesBackToIt(t *testing.T) {
	seedPushUser(t, false, true)
	page := readAnswer[noticeSettings](t, noticeCall(t, as(1, GetNoticeSettings), http.MethodGet, "", nil))
	if page.Custom || page.Level != notify.Balanced || len(page.Kinds) == 0 {
		t.Fatalf("au départ : %+v", page)
	}
	for _, kind := range page.Kinds {
		if kind.Category == notify.CategoryAdmin || kind.Category == notify.CategoryRequests {
			t.Errorf("%s proposée à un compte qui ne la recevra jamais", kind.Kind)
		}
		if kind.Sample.Title == "" {
			t.Errorf("%s : sans exemple", kind.Kind)
		}
	}
	level := notify.Essential
	page.Personal.Level = &level
	page = readAnswer[noticeSettings](t, noticeCall(t, as(1, SaveNoticeSettings), http.MethodPut, "", page.Personal))
	if !page.Custom || page.Level != notify.Essential {
		t.Errorf("après le choix : %+v", page)
	}
	page.Personal.Level = nil
	page = readAnswer[noticeSettings](t, noticeCall(t, as(1, SaveNoticeSettings), http.MethodPut, "", page.Personal))
	if page.Custom || page.Level != notify.Balanced {
		t.Errorf("revenue au groupe : %+v", page)
	}
}

func TestAPausedPhoneStaysSilentButKeepsItsPlace(t *testing.T) {
	seedPushUser(t, false, true)
	sent := captureNotices(t)
	subscribeNewApp(t)
	page := readAnswer[noticeSettings](t, noticeCall(t, as(1, GetNoticeSettings), http.MethodGet, "", nil))
	if len(page.Devices) != 1 || !page.Devices[0].Current || !page.Devices[0].Enabled || !page.Devices[0].Follows {
		t.Fatalf("appareils : %+v", page.Devices)
	}
	id := fmt.Sprint(page.Devices[0].ID)
	page = readAnswer[noticeSettings](t, noticeCall(t, as(1, SetNoticeDevice), http.MethodPut, id, map[string]bool{"enabled": false}))
	if page.Devices[0].Enabled {
		t.Error("toujours allumé")
	}
	notice := notify.Password(false, time.Now())
	notice.UserID = 1
	notices.Post(notice)
	if len(sent.messages) != 0 || len(bellKinds(t, 1)) != 1 {
		t.Errorf("%d envois, cloche %v", len(sent.messages), bellKinds(t, 1))
	}
	// L'appareil d'un autre compte n'existe pas pour celui-ci.
	if recorder := noticeCall(t, as(2, SetNoticeDevice), http.MethodPut, id, map[string]bool{"enabled": true}); recorder.Code != http.StatusNotFound {
		t.Errorf("HTTP %d, attendu 404", recorder.Code)
	}
}

func TestWhatAPhoneHadTurnedOffStaysOffAfterTheUpdate(t *testing.T) {
	seedPushUser(t, true, true)
	subscribePhone(t, "request_update")
	subscribeNewApp(t)
	settings, err := notices.SettingsOf(1)
	if err != nil {
		t.Fatal(err)
	}
	for kind, want := range map[notify.Kind]bool{notify.NewRequest: false, notify.RequestReady: true, notify.TonightIdea: false} {
		entry, _ := notify.Find(kind)
		if got := settings.Channels(entry).Phone; got != want {
			t.Errorf("%s : %v, attendu %v", kind, got, want)
		}
	}
}

func TestAGroupGivesItsLevelToItsMembers(t *testing.T) {
	seedPushUser(t, true, true)
	page := readAnswer[noticeGroups](t, noticeCall(t, as(1, SaveNoticeGroup), http.MethodPost, "",
		notify.Group{Name: "Discrets", Level: notify.Essential, CanAdjust: false, Members: []int{1}}))
	if len(page.Groups) != 2 || len(page.People) != 1 {
		t.Fatalf("groupes : %+v", page)
	}
	settings, err := notices.SettingsOf(1)
	if err != nil || settings.Group.Name != "Discrets" || settings.Level() != notify.Essential {
		t.Errorf("réglages : %+v, %v", settings, err)
	}
	for _, group := range page.Groups {
		recorder := noticeCall(t, as(1, DeleteNoticeGroup), http.MethodDelete, fmt.Sprint(group.ID), nil)
		if want := map[bool]int{true: http.StatusConflict, false: http.StatusOK}[group.IsDefault]; recorder.Code != want {
			t.Errorf("suppression de « %s » : HTTP %d, attendu %d", group.Name, recorder.Code, want)
		}
	}
	if settings, _ = notices.SettingsOf(1); !settings.Group.IsDefault {
		t.Errorf("sans groupe : %+v", settings.Group)
	}
}

// Une seule notification par demande, qui avance : c'est la règle de tout le
// suivi.
func TestARequestIsOneNoticeThatMovesForward(t *testing.T) {
	seedPushUser(t, false, true)
	seedMedia(t, `INSERT INTO notification_settings (user_id, level) VALUES (1, 3)`)
	now := time.Now()
	lot, transfer := "", "[]"
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = fmt.Fprintf(w, `{"requests":[{"id":7,"mediaType":"movie","tmdbId":550,"title":"Fight Club","posterPath":"/f.jpg","seasons":[],
				"requester":"lea","requestedAt":%q,"updatedAt":%q,%s}],"nextBefore":null}`,
				now.UTC().Format(time.RFC3339), now.UTC().Format(time.RFC3339), lot)
		},
		"GET /progress/550": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = fmt.Fprintf(w, `{"transfers":%s}`, transfer)
		},
	})
	sent := captureNotices(t)
	subscribeNewApp(t)
	follow := func() {
		t.Helper()
		if _, err := requestTrack.follow(context.Background(), 1, now); err != nil {
			t.Fatal(err)
		}
	}
	downloading := func(percent int) {
		lot = fmt.Sprintf(`"status":"processing","transfer":{"step":"download","state":"active","progress":%d,"count":1}`, percent)
	}
	lot = `"status":"pending"`
	follow()
	follow()
	downloading(10)
	follow() // trouvée
	follow() // premier pourcentage
	downloading(12)
	follow() // deux points de plus ne se disent pas
	downloading(40)
	follow()
	lot = `"status":"available"`
	follow()
	follow()

	got := []string{}
	for _, message := range sent.messages {
		got = append(got, fmt.Sprintf("%s %v", message.Kind, message.Quiet))
		if message.Thread != sent.messages[0].Thread {
			t.Errorf("fil %q, attendu %q", message.Thread, sent.messages[0].Thread)
		}
	}
	want := []string{"request_sent false", "request_found false", "request_progress false", "request_progress true", "request_ready false"}
	if !slices.Equal(got, want) {
		t.Errorf("envois %q, attendu %q", got, want)
	}
	if kinds := bellKinds(t, 1); !slices.Equal(kinds, []notify.Kind{notify.RequestReady}) {
		t.Errorf("cloche : %v", kinds)
	}
	if steps := sent.messages[len(sent.messages)-1].Steps; len(steps) < 3 || steps[0].At == "" {
		t.Errorf("parcours : %+v", steps)
	}
}

func TestOnlyRecentEpisodesReachThoseWhoFollowTheShow(t *testing.T) {
	seedPushUser(t, false, true)
	seedMedia(t, `INSERT INTO users (id, username, password_hash) VALUES (2, 'paul', 'x')`)
	now := time.Now()
	episode := func(id, number int, aired time.Time) {
		seedMedia(t, `INSERT INTO medias (id, type, title, parent_id, episode_number, release_date, file_path, created_at)
			VALUES (?, 'episode', 'Le phare', 11, ?, ?, ?, ?)`, id, number, aired.Format("2006-01-02"), fmt.Sprintf("/s/%d.mkv", id),
			now.Add(-10*time.Minute).UTC().Format("2006-01-02 15:04:05"))
	}
	seedMedia(t, `INSERT INTO medias (id, type, title, tmdb_id) VALUES (10, 'show', 'Station Borée', 77)`)
	seedMedia(t, `INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (11, 'season', 'Saison 2', 10, 2)`)
	episode(12, 1, now.AddDate(0, 0, -7))
	seedMedia(t, `INSERT INTO progressions (user_id, media_id, current_position_seconds, updated_at) VALUES (1, 12, 60, ?)`, now.UTC().Format("2006-01-02 15:04:05"))
	check := func() {
		t.Helper()
		if err := checkLibrary(now); err != nil {
			t.Fatal(err)
		}
	}
	check() // le premier tour n'annonce rien de ce qui était déjà là
	if kinds := bellKinds(t, 1); len(kinds) != 0 {
		t.Fatalf("annoncé au démarrage : %v", kinds)
	}
	episode(13, 2, now)
	episode(14, 3, now)
	episode(15, 4, now.AddDate(-5, 0, 0))
	check()
	check()
	bell, err := notices.BellOf(1, i18n.Default, time.UTC)
	if err != nil || len(bell.Items) != 1 {
		t.Fatalf("cloche : %+v, %v", bell.Items, err)
	}
	if got := bell.Items[0]; got.Title != "2 nouveaux épisodes de Station Borée" || !strings.Contains(got.Body, "saison 2, épisode 3") {
		t.Errorf("annonce : %q, %q", got.Title, got.Body)
	}
	if kinds := bellKinds(t, 2); len(kinds) != 0 {
		t.Errorf("paul ne suit pas la série : %v", kinds)
	}
}

func TestATitleOfAListIsAnnouncedWhenItFirstArrives(t *testing.T) {
	seedPushUser(t, false, true)
	now := time.Now()
	if err := checkLibrary(now); err != nil {
		t.Fatal(err)
	}
	seedMedia(t, `INSERT INTO watch_lists (id, owner_id, name, kind, created_at, updated_at) VALUES (5, 1, 'Hiver', 'custom', 1, 1)`)
	seedMedia(t, `INSERT INTO watch_list_items (list_id, media_type, tmdb_id, title, added_at) VALUES (5, 'movie', 550, 'Fight Club', 1)`)
	for id := range 2 {
		seedMedia(t, `INSERT INTO medias (type, title, tmdb_id, file_path, created_at) VALUES ('movie', 'Fight Club', 550, ?, ?)`,
			fmt.Sprintf("/f/%d.mkv", id), now.Add(-10*time.Minute).UTC().Format("2006-01-02 15:04:05"))
		if err := checkLibrary(now); err != nil {
			t.Fatal(err)
		}
		notices.MarkRead(1, nil)
	}
	bell, err := notices.BellOf(1, i18n.Default, time.UTC)
	if err != nil || len(bell.Items) != 1 || !bell.Items[0].Read {
		t.Fatalf("cloche : %+v, %v", bell.Items, err)
	}
	if got := bell.Items[0]; got.Title != "Fight Club vient d’arriver" || !strings.Contains(got.Body, "Hiver") {
		t.Errorf("annonce : %q, %q", got.Title, got.Body)
	}
}

func TestASecondDeviceIsAnnouncedButNotTheFirst(t *testing.T) {
	seedPushUser(t, false, true)
	request := httptest.NewRequest(http.MethodPost, "/api/login", nil)
	noticeLogin(request, 1, pushToken)
	if kinds := bellKinds(t, 1); len(kinds) != 0 {
		t.Fatalf("première connexion annoncée : %v", kinds)
	}
	if err := storeSession(database.DB, "autre-jeton", 1); err != nil {
		t.Fatal(err)
	}
	noticeLogin(request, 1, "autre-jeton")
	if kinds := bellKinds(t, 1); !slices.Equal(kinds, []notify.Kind{notify.NewLogin}) {
		t.Errorf("cloche : %v", kinds)
	}
}

func TestAWeeklyRendezvousHappensOnceOnItsDay(t *testing.T) {
	seedPushUser(t, false, true)
	friday := time.Date(2026, 1, 2, 18, 5, 0, 0, time.Local)
	week := rendezvous{key: "week", weekday: onDay(time.Friday), hour: 18}
	for at, want := range map[time.Time]bool{
		friday: true, friday.Add(-time.Hour): false, friday.Add(6 * time.Hour): false, friday.AddDate(0, 0, 1): false,
	} {
		if week.due(at) != want {
			t.Errorf("%s : %v", at, !want)
		}
	}
	for i, want := range []bool{true, false, true} {
		at := friday.Add(time.Duration(i) * time.Minute)
		if i == 2 {
			at = friday.AddDate(0, 0, 7)
		}
		if got, err := claimPeriod("week", at, 20*time.Hour); err != nil || got != want {
			t.Errorf("tour %d : %v, %v", i, got, err)
		}
	}
}

func TestTheScheduledNoticesReadARealDatabase(t *testing.T) {
	seedPushUser(t, true, true)
	now := time.Now()
	seedMedia(t, `INSERT INTO medias (type, title, tmdb_id, file_path, created_at) VALUES ('movie', 'Fight Club', 550, '/f/1.mkv', ?)`, historyStamp(now.Add(-time.Minute)))
	seedMedia(t, `INSERT INTO medias (type, title, file_path, created_at) VALUES ('movie', 'rip-2', '/f/2.mkv', ?)`, historyStamp(now.Add(-time.Minute)))
	seedMedia(t, `UPDATE users SET perm_manage_library = 1 WHERE id = 1`)
	for _, r := range rendezvousList {
		if r.key == "forgotten" {
			continue // demande un compagnon
		}
		if err := r.run(context.Background(), now); err != nil {
			t.Errorf("%s : %v", r.key, err)
		}
	}
	if err := noticeDisks(now); err != nil {
		t.Error(err)
	}
	kinds := bellKinds(t, 1)
	for _, want := range []notify.Kind{notify.WeeklyAdditions, notify.FilesToCheck, notify.DaySummary} {
		if !slices.Contains(kinds, want) {
			t.Errorf("%s manque : %v", want, kinds)
		}
	}
}

func TestABigDiskIsNotLowAtAFewPercent(t *testing.T) {
	const tb = 1 << 40
	for free, want := range map[uint64]bool{50 << 30: true, 800 << 30: false} {
		if got := diskIsLow(hoststats.Disk{TotalBytes: 20 * tb, FreeBytes: free}); got != want {
			t.Errorf("%d Go libres : %v", free>>30, got)
		}
	}
}
