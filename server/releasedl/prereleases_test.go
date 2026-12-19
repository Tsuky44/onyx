package releasedl

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func newTestChannelSource(t *testing.T, f *fakeGitHub, version, cacheDir string) *Source {
	t.Helper()
	return New(Config{Version: version, APIBase: f.server.URL, CacheDir: cacheDir, Prereleases: true})
}

// Le serveur de test de Fytroz proposait la 1.3.0 à une app Windows en 1.3.2,
// alors que la 1.3.9 était sortie : `latest` ignore les préversions.
func TestTestServerOffersTheNewestPrerelease(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.0":  {"Onyx-1.3.0-windows-portable.zip"},
		"v1.3.9":  {"Onyx-1.3.9-windows-portable.zip"},
		"v1.3.10": {"Onyx-1.3.10-windows-portable.zip"},
	}, "v1.3.0")

	got := names(newTestChannelSource(t, f, "main-7e330eb", t.TempDir()).Assets(context.Background()))
	if !slices.Equal(got, []string{"Onyx-1.3.10-windows-portable.zip"}) {
		t.Fatalf("assets of a test server = %v, want the 1.3.10 prerelease", got)
	}
}

// Une Release lancée pour une seule plateforme reprend les autres de la dernière
// stable : la lire seule ferait reculer les apps qu'elle n'a pas reconstruites.
func TestTestServerTakesEachPlatformFromItsOwnNewestRelease(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.0": {"Onyx-1.3.0-ios.ipa", "Onyx-1.3.0-tvos.ipa", "Onyx-1.3.0-windows.exe", "Onyx-1.3.0-windows-portable.zip"},
		"v1.3.6": {"Onyx-1.3.0-ios.ipa", "Onyx-1.3.0-tvos.ipa", "Onyx-1.3.6-windows.exe", "Onyx-1.3.6-windows-portable.zip"},
		"v1.3.7": {"Onyx-1.3.7-ios.ipa", "Onyx-1.3.0-tvos.ipa", "Onyx-1.3.0-windows.exe", "Onyx-1.3.0-windows-portable.zip"},
	}, "v1.3.0")

	assets := newTestChannelSource(t, f, "main-7e330eb", t.TempDir()).Assets(context.Background())
	got := map[string]string{}
	for _, a := range assets {
		got[a.Name] = a.Tag
	}
	want := map[string]string{
		"Onyx-1.3.7-ios.ipa":              "v1.3.7",
		"Onyx-1.3.6-windows.exe":          "v1.3.6",
		"Onyx-1.3.6-windows-portable.zip": "v1.3.6",
		// Le même fichier dans trois Releases : celle d'origine, pour que son
		// dossier de cache ne change pas à chaque publication.
		"Onyx-1.3.0-tvos.ipa": "v1.3.0",
	}
	if len(got) != len(want) {
		t.Fatalf("assets = %v, want %v", got, want)
	}
	for name, tag := range want {
		if got[name] != tag {
			t.Errorf("%s comes from %q, want %q", name, got[name], tag)
		}
	}
}

// L'image de production de server.yml s'appelle aussi `main-<sha>`.
func TestProductionImageNeverOffersAPrerelease(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.0": {"Onyx-1.3.0-android.apk"},
		"v1.3.9": {"Onyx-1.3.9-android.apk"},
	}, "v1.3.0")

	got := names(newSource(t, f, "main-7e330eb", t.TempDir()).Assets(context.Background()))
	if !slices.Equal(got, []string{"Onyx-1.3.0-android.apk"}) {
		t.Fatalf("assets of a production image = %v, want the stable release", got)
	}
}

func TestAReleasedVersionKeepsItsOwnInstallersOnTheTestChannel(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.8": {"Onyx-1.3.8-android.apk"},
		"v1.3.9": {"Onyx-1.3.9-android.apk"},
	}, "v1.3.8")

	got := names(newTestChannelSource(t, f, "1.3.8", t.TempDir()).Assets(context.Background()))
	if !slices.Equal(got, []string{"Onyx-1.3.8-android.apk"}) {
		t.Fatalf("assets of a 1.3.8 server = %v, want its own release", got)
	}
}

func TestReleasesWithoutAnInstallerAreIgnored(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.9":                    {"Onyx-1.3.9-android.apk"},
		"v1.4.0":                    {"checksums.txt"},
		"nightly":                   {"Onyx-9.9.9-android.apk"},
		"v1.4.0-rc.1":               {"Onyx-1.4.0-android.apk"},
		"v99999999999999999999.0.0": {"Onyx-99999999999999999999.0.0-android.apk"},
	}, "v1.3.9")

	got := names(newTestChannelSource(t, f, "main-7e330eb", t.TempDir()).Assets(context.Background()))
	if !slices.Equal(got, []string{"Onyx-1.3.9-android.apk"}) {
		t.Fatalf("assets = %v, want the only real installer", got)
	}
}

// Les installeurs viennent de plusieurs Releases : la liste gardée doit dire
// laquelle pour chacun, sinon un redémarrage hors ligne ne les retrouve pas.
func TestOfflineTestServerStillServesItsCachedInstallers(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.8": {"Onyx-1.3.8-macos.dmg"},
		"v1.3.9": {"Onyx-1.3.9-android.apk"},
	}, "v1.3.8")
	cache, ctx := t.TempDir(), context.Background()

	src := newTestChannelSource(t, f, "main-7e330eb", cache)
	dmg, ok := src.Find(ctx, "Onyx-1.3.8-macos.dmg")
	if !ok {
		t.Fatal("the 1.3.8 DMG is not listed")
	}
	if _, err := src.Ensure(ctx, dmg); err != nil {
		t.Fatal(err)
	}

	f.server.Close()
	offline := newTestChannelSource(t, f, "main-7e330eb", cache)
	dmg, ok = offline.Find(ctx, "Onyx-1.3.8-macos.dmg")
	if !ok {
		t.Fatal("the DMG left the listing once offline")
	}
	if _, cached := offline.Cached(dmg); !cached {
		t.Error("the cached DMG is not found after an offline restart")
	}
	waitRefresh(offline)
}

// Le dossier v1.3.8 reste, pour son DMG ; l'APK remplacé par la 1.3.9, non.
func TestReplacedInstallersLeaveAFolderStillInUse(t *testing.T) {
	f := newFakeGitHub(t, map[string][]string{
		"v1.3.8": {"Onyx-1.3.8-macos.dmg", "Onyx-1.3.8-android.apk"},
	}, "v1.3.8")
	cache, ctx := t.TempDir(), context.Background()

	old := newTestChannelSource(t, f, "main-aaaaaaa", cache)
	for _, a := range old.Assets(ctx) {
		if _, err := old.Ensure(ctx, a); err != nil {
			t.Fatal(err)
		}
	}
	partial := filepath.Join(cache, "v1.3.8", partialPrefix+"1.tmp")
	if err := os.WriteFile(partial, []byte("en cours"), 0o644); err != nil {
		t.Fatal(err)
	}

	f.releases["v1.3.9"] = []string{"Onyx-1.3.9-android.apk"}
	src := newTestChannelSource(t, f, "main-bbbbbbb", cache)
	src.Warm()
	waitRefresh(src)

	for name, want := range map[string]bool{
		"Onyx-1.3.8-macos.dmg":   true,
		"Onyx-1.3.8-android.apk": false,
		filepath.Base(partial):   true,
	} {
		_, err := os.Stat(filepath.Join(cache, "v1.3.8", name))
		if got := err == nil; got != want {
			t.Errorf("%s still on disk = %v, want %v", name, got, want)
		}
	}
}
