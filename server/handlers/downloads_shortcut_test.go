package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

// /apk, /exe… mènent à l'installeur du moment par /api/downloads/, la seule
// adresse dont l'app sait tirer le serveur (ADR-0042).
func TestDownloadShortcutRedirectsToTheCurrentInstaller(t *testing.T) {
	stageDownloads(t,
		"Onyx-1.0.0-android.apk",
		"Onyx-1.1.0-android.apk",
		"Onyx-1.1.0-windows.exe",
		"Onyx-1.1.0-ios.ipa",
		"Onyx-1.1.0-tvos.ipa",
	)

	cases := map[string]string{
		"/apk":  "api/downloads/Onyx-1.1.0-android.apk",
		"/exe":  "api/downloads/Onyx-1.1.0-windows.exe",
		"/ipa":  "api/downloads/Onyx-1.1.0-ios.ipa",
		"/tvos": "api/downloads/Onyx-1.1.0-tvos.ipa",
	}
	for path, want := range cases {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := httptest.NewRecorder()
			ServeDownloadShortcut(rec, httptest.NewRequest(method, path, nil), nil)
			if rec.Code != http.StatusFound {
				t.Fatalf("%s %s: status = %d, want 302", method, path, rec.Code)
			}
			if got := rec.Header().Get("Location"); got != want {
				t.Errorf("%s %s: Location = %q, want %q", method, path, got, want)
			}
			if got := rec.Header().Get("Cache-Control"); got != "no-store" {
				t.Errorf("%s %s: Cache-Control = %q, want no-store", method, path, got)
			}
		}
	}
}

// Une plateforme sans installeur répond 404 plutôt que de renvoyer vers une
// autre.
func TestDownloadShortcutWithoutInstallerIsNotFound(t *testing.T) {
	stageDownloads(t, "Onyx-1.1.0-android.apk")

	rec := httptest.NewRecorder()
	ServeDownloadShortcut(rec, httptest.NewRequest(http.MethodGet, "/dmg", nil), nil)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rec.Code)
	}
}

// Chaque adresse courte désigne une plateforme que le listing connaît : une
// faute de frappe dans la table répondrait 404 pour toujours.
func TestDownloadShortcutsNameKnownPlatforms(t *testing.T) {
	known := map[string]bool{tvosArtifact.platform: true}
	for _, kind := range platformForExt {
		known[kind.platform] = true
	}
	for slug, platform := range shortcutPlatforms {
		if !known[platform] {
			t.Errorf("/%s points at unknown platform %q", slug, platform)
		}
	}
}
