package handlers

import (
	"context"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"

	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/notify"
)

// companionOf est un compagnon dont on écrit les demandes et l'avancement du film
// 550. scopes retient ce qui lui a été demandé.
type companionOf struct {
	requests, transfers string
	scopes              []string
}

func startCompanion(t *testing.T) *companionOf {
	t.Helper()
	hub := &companionOf{}
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, r *http.Request) {
			hub.scopes = append(hub.scopes, r.URL.Query().Get("scope"))
			_, _ = fmt.Fprintf(w, `{"requests":[%s],"nextBefore":null}`, hub.requests)
		},
		"GET /progress/550": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = fmt.Fprintf(w, `{"transfers":[%s]}`, hub.transfers)
		},
	})
	return hub
}

// filmOf écrit la demande du film 550 par ce compte.
func filmOf(id int, requester string, at time.Time, state string) string {
	asked := at.UTC().Format(time.RFC3339)
	return fmt.Sprintf(`{"id":%d,"mediaType":"movie","tmdbId":550,"title":"Fight Club","posterPath":"/f.jpg","seasons":[],
		"requester":%q,"requestedAt":%q,"updatedAt":%q,%s}`, id, requester, asked, asked, state)
}

func transferring(step string, percent int) string {
	return fmt.Sprintf(`"status":"processing","transfer":{"step":%q,"state":"active","progress":%d,"count":1}`, step, percent)
}

func bellOfLea(t *testing.T) []notify.View {
	t.Helper()
	bell, err := notices.BellOf(1, i18n.Default, time.UTC)
	if err != nil {
		t.Fatal(err)
	}
	return bell.Items
}

// chooses règle, dans le groupe de léa, si elle suit les demandes des autres.
func chooses(t *testing.T, follows bool) {
	t.Helper()
	groups, err := notices.Groups([]int{1})
	if err != nil {
		t.Fatal(err)
	}
	group := groups[slices.IndexFunc(groups, func(g notify.Group) bool { return g.IsDefault })]
	group.Kinds[notify.RequestsFollowed] = follows
	if _, err := notices.SaveGroup(group); err != nil {
		t.Fatal(err)
	}
}

func TestAnAdministratorFollowsTheRequestsOfOthers(t *testing.T) {
	seedPushUser(t, true, true)
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	hub.requests = filmOf(7, "paul", now, transferring("download", 40))
	hub.transfers = `{"id":1,"step":"download","state":"active","progress":40,
		"download":{"size":1000,"sizeLeft":600,"speed":10,"etaSeconds":60}}`
	tracker := newRequestTracker()
	if _, err := tracker.follow(context.Background(), 1, now); err != nil {
		t.Fatal(err)
	}
	items := bellOfLea(t)
	if len(items) != 1 || items[0].Kind != notify.RequestProgress || items[0].Progress == nil || *items[0].Progress != 40 {
		t.Fatalf("cloche : %+v", items)
	}
	if facts := fmt.Sprint(items[0].Facts); !strings.Contains(facts, "paul") {
		t.Errorf("rien ne dit qui a demandé : %s", facts)
	}
	if got := sent.told(); !slices.Equal(got, []string{"request_progress 40"}) {
		t.Errorf("partis %q", got)
	}

	hub.requests = filmOf(7, "paul", now, `"status":"available"`)
	if _, err := tracker.follow(context.Background(), 1, now.Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	if items := bellOfLea(t); len(items) != 1 || items[0].Title != "Demande disponible" {
		t.Errorf("à la fin : %+v", items)
	}
}

// « Nouvelle demande » l'a déjà dit : l'envoi et l'acceptation n'ajoutent rien.
func TestANewRequestIsNotToldTwiceToTheAdministrator(t *testing.T) {
	seedPushUser(t, true, true)
	receiveEverything(t)
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	tracker := newRequestTracker()
	for i, state := range []string{`"status":"pending"`, `"status":"processing"`} {
		hub.requests = filmOf(7, "paul", now, state)
		if _, err := tracker.follow(context.Background(), 1, now.Add(time.Duration(i)*time.Minute)); err != nil {
			t.Fatal(err)
		}
	}
	if items := bellOfLea(t); len(items) != 0 || len(sent.messages) != 0 {
		t.Errorf("cloche : %+v, partis %q", items, sent.told())
	}
}

func TestAnAdministratorMayStopFollowingOthers(t *testing.T) {
	seedPushUser(t, true, true)
	hub, now := startCompanion(t), time.Now()
	hub.requests = filmOf(7, "paul", now, transferring("download", 40))
	tracker := newRequestTracker()
	if _, err := tracker.follow(context.Background(), 1, now); err != nil {
		t.Fatal(err)
	}
	chooses(t, false)
	hub.requests = ""
	if _, err := tracker.follow(context.Background(), 1, now.Add(time.Minute)); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(hub.scopes, []string{"all", "mine"}) {
		t.Errorf("demandes lues : %q", hub.scopes)
	}
	if items := bellOfLea(t); len(items) != 0 {
		t.Errorf("la demande de paul reste : %+v", items)
	}
}

// Un compte sans les réglages du serveur ne voit que ses demandes.
func TestOnlyAdministratorsFollowOthers(t *testing.T) {
	seedPushUser(t, false, true)
	hub := startCompanion(t)
	if _, err := newRequestTracker().follow(context.Background(), 1, time.Now()); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(hub.scopes, []string{"mine"}) {
		t.Errorf("demandes lues : %q", hub.scopes)
	}
}

// Au premier relevé, des mois de demandes sans suite rempliraient la cloche.
func TestAnOldRequestOfAnotherAccountStaysQuiet(t *testing.T) {
	seedPushUser(t, true, true)
	hub, now := startCompanion(t), time.Now()
	hub.requests = filmOf(7, "paul", now.AddDate(0, 0, -3), `"status":"processing"`)
	if _, err := newRequestTracker().follow(context.Background(), 1, now); err != nil {
		t.Fatal(err)
	}
	if items := bellOfLea(t); len(items) != 0 {
		t.Errorf("cloche : %+v", items)
	}
}

// Deux comptes ont demandé le même film : une seule notification, la sienne.
func TestTheSameTitleIsFollowedOnce(t *testing.T) {
	seedPushUser(t, true, true)
	hub, sent, now := startCompanion(t), captureNotices(t), time.Now()
	subscribeAndroid(t)
	hub.requests = filmOf(8, "paul", now, transferring("download", 40)) + "," + filmOf(7, "lea", now, transferring("download", 40))
	tracker := newRequestTracker()
	for i := range 3 {
		if _, err := tracker.follow(context.Background(), 1, now.Add(time.Duration(i)*time.Minute)); err != nil {
			t.Fatal(err)
		}
	}
	items := bellOfLea(t)
	if len(items) != 1 || strings.Contains(fmt.Sprint(items[0].Facts), "paul") {
		t.Errorf("cloche : %+v", items)
	}
	if got := sent.told(); !slices.Equal(got, []string{"request_progress 40"}) {
		t.Errorf("partis %q", got)
	}
}

// Le rangement restait à « 100 % » pendant un quart d'heure (2026-12-30).
func TestTheImportHasItsOwnPercentAndEnd(t *testing.T) {
	seedPushUser(t, false, true)
	receiveEverything(t)
	hub, now := startCompanion(t), time.Now()
	hub.requests = filmOf(7, "lea", now, transferring("import", 52))
	hub.transfers = `{"id":1,"step":"import","state":"active","progress":52,"download":{"size":57000,"sizeLeft":0},
		"import":{"state":"running","step":"copying","progress":52,"bytes":57000,"bytesDone":30000,"speed":60,"etaSeconds":480}}`
	tracker := newRequestTracker()
	pace, err := tracker.follow(context.Background(), 1, now)
	if err != nil || pace != requestLiveInterval {
		t.Fatalf("relu dans %v, %v", pace, err)
	}
	items := bellOfLea(t)
	if len(items) != 1 || items[0].Kind != notify.RequestImporting || items[0].Progress == nil || *items[0].Progress != 52 {
		t.Fatalf("cloche : %+v", items)
	}
	if want := "Prêt vers " + now.Add(480*time.Second).UTC().Format("15:04"); !strings.Contains(items[0].Body, want) {
		t.Errorf("%q ne dit pas %q", items[0].Body, want)
	}
	if rate := importRate(); rate != 60 {
		t.Errorf("vitesse retenue : %d", rate)
	}
}

func TestTheEndCountsWhatIsLeftToDo(t *testing.T) {
	now := time.Now()
	number := func(n int) *int { return &n }
	speed := int64(50)
	grabbed := now.Add(-time.Minute).Format(time.RFC3339Nano)
	download := func(d mediahub.TransferDownload) []mediahub.Transfer {
		return []mediahub.Transfer{{Step: "download", Download: d}}
	}
	for name, c := range map[string]struct {
		kind         notify.Kind
		transfers    []mediahub.Transfer
		rate         int64
		stage, ready time.Duration
	}{
		"téléchargement puis rangement": {notify.RequestProgress,
			download(mediahub.TransferDownload{Size: 1000, SizeLeft: 500, Speed: 10, ETASeconds: number(60)}), 100, 60 * time.Second, 70 * time.Second},
		"aucun rangement connu": {notify.RequestProgress,
			download(mediahub.TransferDownload{Size: 1000, SizeLeft: 500, ETASeconds: number(60)}), 0, 60 * time.Second, 60 * time.Second},
		"à la vitesse du moment": {notify.RequestProgress,
			download(mediahub.TransferDownload{Size: 1000, SizeLeft: 500, Speed: 10}), 0, 50 * time.Second, 50 * time.Second},
		"à l'arrêt, à l'allure moyenne": {notify.RequestProgress,
			download(mediahub.TransferDownload{Size: 1000, SizeLeft: 500, GrabbedAt: &grabbed}), 0, 60 * time.Second, 60 * time.Second},
		"rangement chiffré par le compagnon": {notify.RequestImporting,
			[]mediahub.Transfer{{Step: "import", Import: &mediahub.TransferImport{ETASeconds: number(90)}}}, 100, 90 * time.Second, 90 * time.Second},
		"rangement à sa vitesse": {notify.RequestImporting,
			[]mediahub.Transfer{{Step: "import", Import: &mediahub.TransferImport{Bytes: 1000, BytesDone: 500, Speed: &speed}}}, 100, 10 * time.Second, 10 * time.Second},
	} {
		got := outlookOf(c.kind, c.transfers, c.rate, now)
		if got.stage == nil || got.ready == nil {
			t.Errorf("%s : aucune heure", name)
			continue
		}
		if stage, ready := got.stage.Sub(now).Round(time.Second), got.ready.Sub(now).Round(time.Second); stage != c.stage || ready != c.ready {
			t.Errorf("%s : %v puis %v, attendu %v puis %v", name, stage, ready, c.stage, c.ready)
		}
	}
	if got := outlookOf(notify.RequestProgress, nil, 100, now); got.ready != nil {
		t.Error("une heure inventée")
	}
}

// Sans heure du compagnon, celle qu'on déduit de l'allure observée suit le temps.
func TestTheEndIsForeseenFromThePace(t *testing.T) {
	seedPushUser(t, false, true)
	hub, now := startCompanion(t), time.Now()
	tracker := newRequestTracker()
	for i, percent := range []int{10, 20, 30} {
		hub.requests = filmOf(7, "lea", now, transferring("download", percent))
		if _, err := tracker.follow(context.Background(), 1, now.Add(time.Duration(i)*time.Minute)); err != nil {
			t.Fatal(err)
		}
	}
	want := "Prêt vers " + now.Add(9*time.Minute).UTC().Format("15:04") // dix points par minute
	if items := bellOfLea(t); len(items) != 1 || !strings.Contains(items[0].Body, want) {
		t.Errorf("cloche : %+v, attendu %q", items, want)
	}
}
