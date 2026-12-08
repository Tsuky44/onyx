// Package webui serves the Flutter Web bundle that ships inside the server
// binary.
//
// The bundle is produced by `flutter build web` and copied into ./dist by
// publish-image.sh before `go build` runs, so a release stays a single
// self-contained executable — no static directory to deploy alongside it, and
// no second container.
package webui

import (
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"io"
	"io/fs"
	"log"
	"mime"
	"net/http"
	"path"
	"sort"
	"strconv"
	"strings"
)

// dist holds the built bundle. The `all:` prefix is required because Flutter
// emits dotfiles the default embed patterns would skip.
//
// A checked-in .gitkeep keeps this compiling on a clean checkout where nobody
// has run `flutter build web` yet; Available() reports that case so main.go can
// skip wiring the routes.
//
//go:embed all:dist
var dist embed.FS

// cacheControl is "no-cache" for the whole bundle, which asks the browser to
// revalidate before reusing a stored response rather than to stop storing it.
//
// A longer max-age would be wrong here: Flutter puts no content hash in any of
// the names it emits — index.html, main.dart.js and everything under assets/
// keep their name from one build to the next. Anything held without
// revalidation therefore serves the previous deploy under the current name, and
// mixes an old app shell with new assets.
//
// Revalidation is cheap because New() hashes every file at startup: a client
// that is already up to date gets a 304 with no body, and keeps the bytes it
// has. Only what actually changed is downloaded again.
//
// Ce « no-cache » ne suffit pas toujours : un proxy devant (le « Browser Cache
// TTL » de Cloudflare) peut le remplacer par un max-age de plusieurs heures. Le
// navigateur reprend alors l'ancien main.dart.js sous le nouvel index.html, et
// la page reste blanche. D'où le marqueur de version de stampVersion.
const cacheControl = "no-cache"

// versionedRefs liste, fichier par fichier, les références aux scripts qui
// reçoivent « ?v=<version du bundle> ». index.html n'est pas gardé par le proxy
// (page HTML) : il porte la version, et chaque déploiement change l'adresse de
// ce qu'il charge, donc aucun cache ne peut resservir l'ancien code.
var versionedRefs = map[string][][2]string{
	"index.html": {
		{`src="flutter_bootstrap.js"`, `src="flutter_bootstrap.js?v=`},
		{`src="webos_remote.js"`, `src="webos_remote.js?v=`},
	},
	"flutter_bootstrap.js": {
		{`"mainJsPath":"main.dart.js"`, `"mainJsPath":"main.dart.js?v=`},
		{`"mainWasmPath":"main.dart.wasm"`, `"mainWasmPath":"main.dart.wasm?v=`},
		{`"jsSupportRuntimePath":"main.dart.mjs"`, `"jsSupportRuntimePath":"main.dart.mjs?v=`},
	},
}

// stamped est un fichier du bundle réécrit au démarrage, servi depuis la mémoire.
type stamped struct {
	data []byte
	gz   []byte
	etag string
}

// Handler serves the embedded bundle, falling back to index.html so client-side
// routes (/films, /media/42) survive a reload or a shared link.
type Handler struct {
	files fs.FS
	// etags maps a bundle path to the hash of its contents. Embedded files have
	// no modification time, so without this every revalidation would be a full
	// re-download of a 3.7 MB script.
	etags map[string]string
	// stamped holds the files rewritten by stampVersion, by bundle path.
	stamped map[string]stamped
}

// Available reports whether a bundle was actually embedded. False on a checkout
// where the web target has never been built.
func Available() bool {
	_, err := fs.Stat(dist, "dist/index.html")
	return err == nil
}

// New builds the handler and hashes the bundle once, at startup.
func New() (*Handler, error) {
	sub, err := fs.Sub(dist, "dist")
	if err != nil {
		return nil, err
	}

	return newHandler(sub)
}

func newHandler(sub fs.FS) (*Handler, error) {
	h := &Handler{files: sub, etags: map[string]string{}, stamped: map[string]stamped{}}
	err := fs.WalkDir(sub, ".", func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		f, err := sub.Open(p)
		if err != nil {
			return err
		}
		defer f.Close()

		sum := sha256.New()
		if _, err := io.Copy(sum, f); err != nil {
			return err
		}
		h.etags[p] = `"` + hex.EncodeToString(sum.Sum(nil)[:16]) + `"`
		return nil
	})
	if err != nil {
		return nil, err
	}

	version := h.stampVersion()
	log.Printf("WebUI: serving embedded Flutter bundle (%d files, version %s)", len(h.etags), version)
	return h, nil
}

// bundleVersion résume tout le bundle en une empreinte courte : elle change dès
// qu'un seul fichier change.
func (h *Handler) bundleVersion() string {
	names := make([]string, 0, len(h.etags))
	for name := range h.etags {
		names = append(names, name)
	}
	sort.Strings(names)
	sum := sha256.New()
	for _, name := range names {
		_, _ = io.WriteString(sum, name+"="+h.etags[name]+"\n")
	}
	return hex.EncodeToString(sum.Sum(nil)[:6])
}

// stampVersion réécrit en mémoire les fichiers de versionedRefs. Une référence
// introuvable (format de Flutter changé) est signalée et laissée telle quelle :
// l'app se charge encore, seulement sans la protection contre le cache.
func (h *Handler) stampVersion() string {
	version := h.bundleVersion()
	for name, refs := range versionedRefs {
		if _, ok := h.etags[name]; !ok {
			continue
		}
		data, err := fs.ReadFile(h.files, name)
		if err != nil {
			log.Printf("WebUI: cannot read %s to stamp it: %v", name, err)
			continue
		}
		for _, ref := range refs {
			if !bytes.Contains(data, []byte(ref[0])) {
				log.Printf("WebUI: %s has no %s, left unversioned", name, ref[0])
				continue
			}
			// ref[1] reprend ref[0] sans son guillemet final, puis la version.
			data = bytes.Replace(data, []byte(ref[0]), []byte(ref[1]+version+`"`), 1)
		}

		var gz bytes.Buffer
		zw, err := gzip.NewWriterLevel(&gz, gzip.BestCompression)
		if err == nil {
			_, err = zw.Write(data)
		}
		if err == nil {
			err = zw.Close()
		}
		if err != nil {
			log.Printf("WebUI: cannot compress %s: %v", name, err)
			continue
		}

		sum := sha256.Sum256(data)
		h.stamped[name] = stamped{
			data: data,
			gz:   gz.Bytes(),
			etag: `"` + hex.EncodeToString(sum[:16]) + `"`,
		}
	}
	return version
}

func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	// An unmatched /api path is a genuine 404, not a client-side route. Serving
	// the SPA shell there would hand an HTML page to a JSON caller and turn
	// every typo'd endpoint into a confusing parse error.
	if strings.HasPrefix(r.URL.Path, "/api/") || r.URL.Path == "/stream" {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusNotFound)
		_, _ = w.Write([]byte(`{"error": "not found"}`))
		return
	}

	name := strings.TrimPrefix(path.Clean(r.URL.Path), "/")
	if name == "" || name == "." {
		name = "index.html"
	}

	if !h.serveFile(w, r, name) {
		// Unknown path: hand back the app shell and let the Flutter router
		// resolve it.
		h.serveFile(w, r, "index.html")
	}
}

// bundleContentType donne le type d'un fichier du bundle. WebAssembly.compileStreaming
// refuse un .wasm qui n'est pas « application/wasm », et un module ES (.mjs)
// charge par import() exige un type JavaScript : on ne laisse pas cela a la table
// MIME du systeme (le registre Windows, par exemple, peut etre faux).
func bundleContentType(name string) string {
	switch path.Ext(name) {
	case ".wasm":
		return "application/wasm"
	case ".mjs", ".js":
		return "text/javascript; charset=utf-8"
	}
	if t := mime.TypeByExtension(path.Ext(name)); t != "" {
		return t
	}
	return "application/octet-stream"
}

// serveFile writes one bundle file, preferring a pre-compressed sibling when the
// client accepts it. Returns false if the file is not in the bundle.
func (h *Handler) serveFile(w http.ResponseWriter, r *http.Request, name string) bool {
	etag, ok := h.etags[name]
	if !ok {
		return false
	}

	contentType := bundleContentType(name)
	st, isStamped := h.stamped[name]
	if isStamped {
		etag = st.etag
	}

	// publish-image.sh pre-compresses the large text assets. Serving those saves
	// ~70% of the transfer without spending CPU per request, and works even when
	// the reverse proxy in front has no gzip configured.
	served := name
	_, gzOK := h.etags[name+".gz"]
	if isStamped {
		gzOK = true
	}
	if gzOK && strings.Contains(r.Header.Get("Accept-Encoding"), "gzip") {
		served = name + ".gz"
		w.Header().Set("Content-Encoding", "gzip")
		w.Header().Set("Vary", "Accept-Encoding")
	}

	w.Header().Set("Content-Type", contentType)
	// Le type annoncé fait foi : un navigateur ne doit pas deviner qu'un
	// fichier du bundle est un script. Et l'adresse d'une page — qui peut
	// porter un identifiant de média — ne part pas vers les sites tiers
	// (affiches TMDB, polices).
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	// Aucune page d'un autre site ne peut afficher l'app dans un cadre et y
	// faire cliquer à l'aveugle (le lanceur LG la charge en pleine page). La
	// politique s'arrête là : borner les scripts casserait CanvasKit, que
	// Flutter charge et compile à l'exécution.
	w.Header().Set("Content-Security-Policy", "frame-ancestors 'none'; base-uri 'self'; object-src 'none'")
	w.Header().Set("X-Frame-Options", "DENY")
	// Isolation inter-origines : sans elle, skwasm (rendu WebAssembly de Flutter)
	// ne peut pas utiliser SharedArrayBuffer et retombe sur un seul thread.
	// « credentialless » plutot que « require-corp » : les affiches TMDB et les
	// flux d'un autre serveur Onyx se chargent sans en-tete CORP, mais sans
	// cookies. Voir ADR-0152.
	w.Header().Set("Cross-Origin-Opener-Policy", "same-origin")
	w.Header().Set("Cross-Origin-Embedder-Policy", "credentialless")
	w.Header().Set("ETag", etag)
	w.Header().Set("Cache-Control", cacheControl)

	// Revalidation hit: the browser already holds this exact content.
	if match := r.Header.Get("If-None-Match"); match != "" && match == etag {
		w.WriteHeader(http.StatusNotModified)
		return true
	}

	var body io.Reader
	var size int64
	switch {
	case isStamped && served == name:
		body, size = bytes.NewReader(st.data), int64(len(st.data))
	case isStamped:
		body, size = bytes.NewReader(st.gz), int64(len(st.gz))
	default:
		f, err := h.files.Open(served)
		if err != nil {
			return false
		}
		defer f.Close()
		info, err := f.Stat()
		if err != nil {
			return false
		}
		body, size = f, info.Size()
	}
	// Sans longueur annoncée, la réponse part en morceaux (chunked) et une
	// coupure en route (redémarrage du conteneur) ressemble à une fin normale :
	// Cloudflare a ainsi gardé un main.dart.js tronqué sous le bon ETag, et
	// l'app restait blanche. Avec Content-Length, un corps incomplet est rejeté.
	w.Header().Set("Content-Length", strconv.FormatInt(size, 10))

	if r.Method == http.MethodHead {
		w.WriteHeader(http.StatusOK)
		return true
	}
	if _, err := io.Copy(w, body); err != nil {
		log.Printf("WebUI: failed to write %s: %v", served, err)
	}
	return true
}
