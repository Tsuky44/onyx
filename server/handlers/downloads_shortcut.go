package handlers

// Les adresses courtes des installeurs : `https://mon-serveur/apk` télécharge
// l'APK du moment sans connaître son nom versionné ni passer par l'app. C'est
// l'adresse qu'on dicte ou qu'on tape sur une TV. Voir
// docs/adr/2026-12-03-fytroz-adresses-courtes-des-installeurs.md.

import (
	"net/http"
	"net/url"
	"path"

	"github.com/julienschmidt/httprouter"
)

// shortcutPlatforms relie chaque adresse courte à la plateforme de
// platformForExt qu'elle désigne. Le nom est celui de l'extension, sauf pour
// l'Apple TV, dont l'IPA ne se distingue de celle de l'iPhone que par son nom.
var shortcutPlatforms = map[string]string{
	"apk":  "android",
	"exe":  "windows",
	"zip":  "windows-portable",
	"dmg":  "macos",
	"ipa":  "ios",
	"tvos": "tvos",
}

// DownloadShortcuts sont les adresses courtes à enregistrer à la racine.
func DownloadShortcuts() []string {
	paths := make([]string, 0, len(shortcutPlatforms))
	for slug := range shortcutPlatforms {
		paths = append(paths, "/"+slug)
	}
	return paths
}

// ServeDownloadShortcut redirige vers /api/downloads/<fichier> plutôt que de
// servir les octets : l'APK, l'IPA et l'EXE retiennent l'adresse d'où ils
// viennent (ADR-0042), et l'app n'en tire le serveur que si elle passe par
// /api/downloads/. Le navigateur enregistre aussi le fichier sous son vrai nom,
// version comprise.
//
// Sans authentification, comme ListDownloads : c'est ainsi qu'un nouvel
// utilisateur obtient l'app avant d'avoir un compte.
func ServeDownloadShortcut(w http.ResponseWriter, r *http.Request, _ httprouter.Params) {
	platform, ok := shortcutPlatforms[path.Base(r.URL.Path)]
	if !ok {
		http.Error(w, "download not found", http.StatusNotFound)
		return
	}
	for _, a := range listArtifacts(r.Context()) {
		if a.Platform != platform {
			continue
		}
		// Adresse relative, sans / de tête : derrière un reverse proxy monté sur
		// un sous-chemin (/onyx/apk), le navigateur la résout en
		// /onyx/api/downloads/…, ce que http.Redirect, qui la rendrait absolue
		// depuis la racine vue par le serveur, perdrait.
		w.Header().Set("Location", "api/downloads/"+url.PathEscape(a.File))
		// L'installeur change à chaque version : une redirection gardée en
		// cache enverrait vers un fichier qui n'existe plus.
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusFound)
		return
	}
	http.Error(w, "download not found", http.StatusNotFound)
}
