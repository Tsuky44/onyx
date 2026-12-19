package releasedl

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// fakeGitHub répond comme l'API des Releases : les Releases connues par leur
// tag, plus `latest`, et les fichiers sous /files/.
type fakeGitHub struct {
	server    *httptest.Server
	releases  map[string][]string // tag -> noms des fichiers
	latest    string
	apiHits   atomic.Int32
	fileHits  atomic.Int32
	truncated bool

	// stalled fait attendre l'API jusqu'à resume : un GitHub lent ou muet.
	stalled    atomic.Bool
	unstall    chan struct{}
	resumeOnce sync.Once

	// filesHeld fait attendre les fichiers jusqu'à releaseFiles : un transfert
	// qui dure plus longtemps que la patience du client.
	filesHeld   atomic.Bool
	filesGate   chan struct{}
	releaseOnce sync.Once
}

func (f *fakeGitHub) releaseFiles() { f.releaseOnce.Do(func() { close(f.filesGate) }) }

func (f *fakeGitHub) resume() { f.resumeOnce.Do(func() { close(f.unstall) }) }

func newFakeGitHub(t *testing.T, releases map[string][]string, latest string) *fakeGitHub {
	t.Helper()
	f := &fakeGitHub{releases: releases, latest: latest, unstall: make(chan struct{}), filesGate: make(chan struct{})}
	mux := http.NewServeMux()
	mux.HandleFunc("/repos/Tsuky44/onyx/releases/", func(w http.ResponseWriter, r *http.Request) {
		f.apiHits.Add(1)
		if f.stalled.Load() {
			<-f.unstall
		}
		tag := filepath.Base(r.URL.Path)
		if tag == "latest" {
			tag = f.latest
		}
		if _, ok := f.releases[tag]; !ok {
			http.NotFound(w, r)
			return
		}
		_ = json.NewEncoder(w).Encode(f.body(tag))
	})
	// Sans barre finale : toutes les Releases, préversions comprises.
	mux.HandleFunc("/repos/Tsuky44/onyx/releases", func(w http.ResponseWriter, r *http.Request) {
		f.apiHits.Add(1)
		all := make([]releaseBody, 0, len(f.releases))
		for tag := range f.releases {
			all = append(all, f.body(tag))
		}
		_ = json.NewEncoder(w).Encode(all)
	})
	mux.HandleFunc("/files/", func(w http.ResponseWriter, r *http.Request) {
		f.fileHits.Add(1)
		if f.filesHeld.Load() {
			<-f.filesGate
		}
		name := filepath.Base(r.URL.Path)
		content := payload(name)
		if f.truncated {
			content = content[:len(content)/2]
		}
		_, _ = w.Write([]byte(content))
	})
	f.server = httptest.NewServer(mux)
	t.Cleanup(f.server.Close)
	t.Cleanup(f.resume) // avant Close, qui attend les requêtes en cours
	t.Cleanup(f.releaseFiles)
	return f
}

type assetBody struct {
	Name string `json:"name"`
	Size int64  `json:"size"`
	URL  string `json:"browser_download_url"`
}

type releaseBody struct {
	Tag    string      `json:"tag_name"`
	Assets []assetBody `json:"assets"`
}

func (f *fakeGitHub) body(tag string) releaseBody {
	body := releaseBody{Tag: tag}
	for _, n := range f.releases[tag] {
		body.Assets = append(body.Assets, assetBody{n, int64(len(payload(n))), f.server.URL + "/files/" + tag + "/" + n})
	}
	return body
}

// waitRefresh attend la fin de la lecture de fond en cours, s'il y en a une.
func waitRefresh(s *Source) {
	s.mu.Lock()
	done := s.refreshing
	s.mu.Unlock()
	if done != nil {
		<-done
	}
}

// waitDownloads attend la fin des téléchargements d'installeurs en cours.
func waitDownloads(s *Source) {
	s.mu.Lock()
	pending := make([]*job, 0, len(s.jobs))
	for _, j := range s.jobs {
		pending = append(pending, j)
	}
	s.mu.Unlock()
	for _, j := range pending {
		<-j.done
	}
}

func payload(name string) string { return "contenu-de-" + name }

func newSource(t *testing.T, f *fakeGitHub, version, cacheDir string) *Source {
	t.Helper()
	return New(Config{Version: version, APIBase: f.server.URL, CacheDir: cacheDir})
}

func names(assets []Asset) []string {
	out := make([]string, 0, len(assets))
	for _, a := range assets {
		out = append(out, a.Name)
	}
	return out
}

func TestServerProposesTheInstallersOfItsOwnVersion(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.1.0": {"Onyx-1.1.0-android.apk"},
		"v1.2.0": {"Onyx-1.2.0-android.apk", "Onyx-1.2.0-windows.exe"},
		"v1.3.0": {"Onyx-1.3.0-android.apk"},
	}, "v1.3.0")

	// Un serveur en 1.2.0 n'est ni en retard sur 1.3.0 ni en avance sur 1.1.0 :
	// il propose les installeurs de la 1.2.0.
	got := names(newSource(t, f, "1.2.0", t.TempDir()).Assets(context.Background()))
	if len(got) != 2 || got[0] != "Onyx-1.2.0-android.apk" {
		t.Fatalf("assets of a 1.2.0 server = %v", got)
	}
}

func TestDevelopmentBuildFallsBackToTheLatestRelease(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.0": {"Onyx-1.3.0-android.apk"},
	}, "v1.3.0")

	for _, version := range []string{"dev", "main-8bd07f0d"} {
		got := names(newSource(t, f, version, t.TempDir()).Assets(context.Background()))
		if len(got) != 1 || got[0] != "Onyx-1.3.0-android.apk" {
			t.Errorf("assets of a %q build = %v, want the latest release", version, got)
		}
	}
}

func TestUnknownReleaseOffersNothing(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.3.0": {"Onyx-1.3.0-android.apk"}}, "v1.3.0")
	if got := newSource(t, f, "9.9.9", t.TempDir()).Assets(context.Background()); len(got) != 0 {
		t.Fatalf("a version with no Release must not borrow another one: %v", got)
	}
}

func TestInstallerIsDownloadedOnceThenServedFromTheCache(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	src := newSource(t, f, "1.2.0", t.TempDir())
	ctx := context.Background()

	asset, ok := src.Find(ctx, "Onyx-1.2.0-android.apk")
	if !ok {
		t.Fatal("asset not listed")
	}
	if _, cached := src.Cached(asset); cached {
		t.Fatal("cached before any download")
	}
	for i := 0; i < 2; i++ {
		path, err := src.Ensure(ctx, asset)
		if err != nil {
			t.Fatalf("Ensure: %v", err)
		}
		raw, _ := os.ReadFile(path)
		if string(raw) != payload("Onyx-1.2.0-android.apk") {
			t.Fatalf("content = %q", raw)
		}
	}
	if hits := f.fileHits.Load(); hits != 1 {
		t.Errorf("the file was fetched %d times, want 1", hits)
	}
}

func TestTruncatedDownloadNeverPassesForTheFile(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	f.truncated = true
	src := newSource(t, f, "1.2.0", t.TempDir())
	ctx := context.Background()

	asset, _ := src.Find(ctx, "Onyx-1.2.0-android.apk")
	if _, err := src.Ensure(ctx, asset); err == nil {
		t.Fatal("a download shorter than the announced size was accepted")
	}
	if _, cached := src.Cached(asset); cached {
		t.Error("the half file is served as if it were whole")
	}
}

func TestNameOutsideTheReleaseIsNotFetched(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	src := newSource(t, f, "1.2.0", t.TempDir())
	if _, ok := src.Find(context.Background(), "../../etc/passwd"); ok {
		t.Fatal("a name that is not in the Release was accepted")
	}
}

func TestListingSurvivesLosingTheNetwork(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	cache := t.TempDir()
	if got := newSource(t, f, "1.2.0", cache).Assets(context.Background()); len(got) != 1 {
		t.Fatalf("first listing = %v", got)
	}

	f.server.Close()
	// Un redémarrage hors ligne : une Source neuve, le même cache.
	offline := newSource(t, f, "1.2.0", cache)
	got := names(offline.Assets(context.Background()))
	waitRefresh(offline)
	if len(got) != 1 || got[0] != "Onyx-1.2.0-android.apk" {
		t.Fatalf("offline listing = %v, want the one kept on disk", got)
	}
}

// La liste précédait chaque recherche de mise à jour d'une attente de GitHub
// (jusqu'à 10 s) : au redémarrage et à chaque fin de TTL. Une liste connue se
// sert tout de suite, et se rafraîchit derrière.
func TestKnownListingIsServedWithoutWaitingForGitHub(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	cache := t.TempDir()
	newSource(t, f, "1.2.0", cache).Assets(context.Background())

	f.stalled.Store(true)
	src := newSource(t, f, "1.2.0", cache)
	result := make(chan []string, 1)
	go func() { result <- names(src.Assets(context.Background())) }()
	select {
	case got := <-result:
		if len(got) != 1 || got[0] != "Onyx-1.2.0-android.apk" {
			t.Fatalf("listing = %v, want the one kept on disk", got)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("the listing waited for GitHub although one was kept on disk")
	}

	f.resume()
	waitRefresh(src)
	if hits := f.apiHits.Load(); hits != 2 {
		t.Errorf("GitHub was asked %d times, want 2 (first start, background refresh)", hits)
	}
}

func TestWarmFetchesTheListingBeforeAnyoneAsks(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-android.apk"}}, "v1.2.0")
	src := newSource(t, f, "1.2.0", t.TempDir())

	src.Warm()
	waitRefresh(src)
	if hits := f.apiHits.Load(); hits != 1 {
		t.Fatalf("Warm asked GitHub %d times, want 1", hits)
	}
	if got := src.Assets(context.Background()); len(got) != 1 {
		t.Fatalf("listing after Warm = %v", names(got))
	}
	if hits := f.apiHits.Load(); hits != 1 {
		t.Errorf("the first request asked GitHub again (%d calls) instead of using the warm listing", hits)
	}
}

func TestUpdatingTheServerDropsThePreviousInstallers(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.1.0": {"Onyx-1.1.0-android.apk"},
		"v1.2.0": {"Onyx-1.2.0-android.apk"},
	}, "v1.2.0")
	cache := t.TempDir()
	ctx := context.Background()

	old := newSource(t, f, "1.1.0", cache)
	oldAsset, _ := old.Find(ctx, "Onyx-1.1.0-android.apk")
	if _, err := old.Ensure(ctx, oldAsset); err != nil {
		t.Fatal(err)
	}

	newSource(t, f, "1.2.0", cache).Assets(ctx)
	if _, err := os.Stat(filepath.Join(cache, "v1.1.0")); !os.IsNotExist(err) {
		t.Errorf("the 1.1.0 installers are still on disk: %v", err)
	}
}

func TestDisabledSourceOffersNothing(t *testing.T) {
	var src *Source
	if got := src.Assets(context.Background()); len(got) != 0 {
		t.Fatalf("nil source listed %v", got)
	}
	if _, err := src.Ensure(context.Background(), Asset{Name: "x.apk"}); err == nil {
		t.Fatal("nil source downloaded something")
	}
}

// Un client qui raccroche (délai de l'app, reverse proxy qui coupe une réponse
// muette) annulait le téléchargement depuis GitHub et jetait ce qui était
// reçu : chaque nouvel essai repartait de zéro et pouvait échouer pareil. Le
// téléchargement continue, et l'essai suivant le retrouve.
func TestAbandonedRequestDoesNotCancelTheDownload(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{"v1.2.0": {"Onyx-1.2.0-windows.zip"}}, "v1.2.0")
	src := newSource(t, f, "1.2.0", t.TempDir())
	asset, _ := src.Find(context.Background(), "Onyx-1.2.0-windows.zip")

	f.filesHeld.Store(true)
	impatient, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	if _, err := src.Ensure(impatient, asset); err == nil {
		t.Fatal("Ensure returned before the file arrived")
	}

	f.releaseFiles()
	path, err := src.Ensure(context.Background(), asset)
	if err != nil {
		t.Fatalf("retry: %v", err)
	}
	if raw, _ := os.ReadFile(path); string(raw) != payload("Onyx-1.2.0-windows.zip") {
		t.Fatalf("content = %q", raw)
	}
	if hits := f.fileHits.Load(); hits != 1 {
		t.Errorf("the file was fetched %d times, want 1: the retry restarted the download", hits)
	}
}

func TestUpdatePackagesArePrefetchedBeforeAnyoneAsks(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.2.0": {"Onyx-1.2.0-android.apk", "Onyx-1.2.0-windows.exe"},
	}, "v1.2.0")
	src := New(Config{
		Version:  "1.2.0",
		APIBase:  f.server.URL,
		CacheDir: t.TempDir(),
		Prefetch: func(name string) bool { return filepath.Ext(name) == ".apk" },
	})

	src.Warm()
	waitRefresh(src)
	waitDownloads(src)

	ctx := context.Background()
	apk, _ := src.Find(ctx, "Onyx-1.2.0-android.apk")
	if _, cached := src.Cached(apk); !cached {
		t.Error("the update package was not fetched ahead of the apps")
	}
	exe, _ := src.Find(ctx, "Onyx-1.2.0-windows.exe")
	if _, cached := src.Cached(exe); cached {
		t.Error("a file Prefetch does not name was fetched anyway")
	}
	if _, err := src.Ensure(ctx, apk); err != nil {
		t.Fatal(err)
	}
	if hits := f.fileHits.Load(); hits != 1 {
		t.Errorf("GitHub served %d files, want 1", hits)
	}
}
