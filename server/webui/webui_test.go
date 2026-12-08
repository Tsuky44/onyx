package webui

import (
	"compress/gzip"
	"io"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
)

// Une autre page ne doit pas pouvoir afficher l'app dans un cadre.
func TestServeFileRefusesToBeFramed(t *testing.T) {
	h := &Handler{
		files: fstest.MapFS{"index.html": {Data: []byte("<html></html>")}},
		etags: map[string]string{"index.html": `"x"`},
	}
	rec := httptest.NewRecorder()
	if !h.serveFile(rec, httptest.NewRequest("GET", "/", nil), "index.html") {
		t.Fatal("index.html not served")
	}
	if got := rec.Header().Get("X-Frame-Options"); got != "DENY" {
		t.Errorf("X-Frame-Options = %q, want DENY", got)
	}
	if got := rec.Header().Get("Content-Security-Policy"); got == "" {
		t.Error("no Content-Security-Policy")
	}
}

// skwasm exige l'isolation inter-origines pour tourner en multi-thread ; sans
// ces deux en-tetes, crossOriginIsolated reste faux. Voir ADR-0152.
func TestServeFileIsCrossOriginIsolated(t *testing.T) {
	h := &Handler{
		files: fstest.MapFS{"index.html": {Data: []byte("<html></html>")}},
		etags: map[string]string{"index.html": `"x"`},
	}
	rec := httptest.NewRecorder()
	h.serveFile(rec, httptest.NewRequest("GET", "/", nil), "index.html")
	if got := rec.Header().Get("Cross-Origin-Opener-Policy"); got != "same-origin" {
		t.Errorf("COOP = %q, want same-origin", got)
	}
	if got := rec.Header().Get("Cross-Origin-Embedder-Policy"); got != "credentialless" {
		t.Errorf("COEP = %q, want credentialless", got)
	}
}

// Le chargeur WasmGC refuse un .wasm mal type et un .mjs qui n'est pas du JS.
func TestBundleContentTypeForWasmFiles(t *testing.T) {
	cases := map[string]string{
		"canvaskit/skwasm.wasm": "application/wasm",
		"canvaskit/skwasm.js":   "text/javascript; charset=utf-8",
		"main.dart.mjs":         "text/javascript; charset=utf-8",
		"main.dart.wasm":        "application/wasm",
		"index.html":            "text/html; charset=utf-8",
		"assets/blob.bin":       "application/octet-stream",
	}
	for name, want := range cases {
		if got := bundleContentType(name); got != want {
			t.Errorf("bundleContentType(%q) = %q, want %q", name, got, want)
		}
	}
}

// Un proxy qui garde les .js des heures (Browser Cache TTL de Cloudflare) ne
// doit pas pouvoir resservir l'ancien code : index.html et le chargeur portent la
// version du bundle dans l'adresse des scripts.
func TestStampVersionBustsScriptCaches(t *testing.T) {
	bundle := fstest.MapFS{
		"index.html":           {Data: []byte(`<script src="webos_remote.js"></script><script src="flutter_bootstrap.js" async></script>`)},
		"flutter_bootstrap.js": {Data: []byte(`_flutter.buildConfig = {"builds":[{"mainWasmPath":"main.dart.wasm","jsSupportRuntimePath":"main.dart.mjs"},{"mainJsPath":"main.dart.js"}]};`)},
		"main.dart.js":         {Data: []byte("v1")},
	}
	h, err := newHandler(bundle)
	if err != nil {
		t.Fatal(err)
	}
	v := h.bundleVersion()

	body := func(name string) string {
		rec := httptest.NewRecorder()
		if !h.serveFile(rec, httptest.NewRequest("GET", "/"+name, nil), name) {
			t.Fatalf("%s not served", name)
		}
		return rec.Body.String()
	}
	index := body("index.html")
	for _, want := range []string{`src="flutter_bootstrap.js?v=` + v + `"`, `src="webos_remote.js?v=` + v + `"`} {
		if !strings.Contains(index, want) {
			t.Errorf("index.html lacks %s: %s", want, index)
		}
	}
	boot := body("flutter_bootstrap.js")
	for _, want := range []string{`"main.dart.js?v=` + v + `"`, `"main.dart.wasm?v=` + v + `"`, `"main.dart.mjs?v=` + v + `"`} {
		if !strings.Contains(boot, want) {
			t.Errorf("flutter_bootstrap.js lacks %s: %s", want, boot)
		}
	}

	// La version suit le contenu : un autre main.dart.js en donne une autre.
	bundle["main.dart.js"] = &fstest.MapFile{Data: []byte("v2")}
	h2, err := newHandler(bundle)
	if err != nil {
		t.Fatal(err)
	}
	if h2.bundleVersion() == v {
		t.Error("bundle version did not change with main.dart.js")
	}

	// La copie gzip servie est celle du fichier réécrit.
	req := httptest.NewRequest("GET", "/index.html", nil)
	req.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	h.serveFile(rec, req, "index.html")
	zr, err := gzip.NewReader(rec.Body)
	if err != nil {
		t.Fatal(err)
	}
	plain, _ := io.ReadAll(zr)
	if string(plain) != index {
		t.Errorf("gzip body differs from plain body: %s", plain)
	}
}

// Une réponse coupée en route ne doit pas passer pour complète : sans
// Content-Length, Cloudflare a gardé un main.dart.js tronqué.
func TestServeFileAnnouncesContentLength(t *testing.T) {
	h, err := newHandler(fstest.MapFS{
		"index.html":   {Data: []byte(`<script src="flutter_bootstrap.js" async></script>`)},
		"main.dart.js": {Data: []byte("console.log(1)")},
	})
	if err != nil {
		t.Fatal(err)
	}
	for _, enc := range []string{"", "gzip"} {
		for _, name := range []string{"index.html", "main.dart.js"} {
			req := httptest.NewRequest("GET", "/"+name, nil)
			if enc != "" {
				req.Header.Set("Accept-Encoding", enc)
			}
			rec := httptest.NewRecorder()
			h.serveFile(rec, req, name)
			want := strconv.Itoa(rec.Body.Len())
			if got := rec.Header().Get("Content-Length"); got != want {
				t.Errorf("%s (%q): Content-Length = %q, body is %s bytes", name, enc, got, want)
			}
		}
	}
}
