package handlers

import (
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"strings"

	"project-player/server/database"
	"project-player/server/indexer"
	"project-player/server/libraries"
	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/safego"

	"github.com/julienschmidt/httprouter"
)

// Les bibliothèques du serveur (ADR-0058) : un dossier, un nom libre, un type.

// libraryRequest is the body of POST and PUT /api/libraries. Kind is only read
// at creation.
type libraryRequest struct {
	Name string         `json:"name"`
	Kind libraries.Kind `json:"kind"`
	Path string         `json:"path"`
}

const libraryBodyLimit = 4 << 10

// Ce qu'un changement de bibliothèque lance en tâche de fond. Ce sont des
// variables pour que les tests des handlers les remplacent : une vraie analyse
// survit à la requête, donc au test, et ouvre des connexions sur la base du
// test suivant pendant qu'il la crée (« database is locked » au passage en
// WAL, vu en CI de façon intermittente).
var (
	scanLibraries       = func() { indexer.ScanMedia(libraries.Current()) }
	forgetLibraryFolder = forgetLibraryFolderAsync
)

// ListLibraries returns the libraries in the order they were created
// (GET /api/libraries). Their folder is the server's disk layout: it is only
// sent to an account that could change it.
func ListLibraries(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	libs, err := libraries.List()
	if err != nil {
		log.Printf("ListLibraries: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	child, ok := childLimit(w, userID)
	if !ok {
		return
	}
	if libs, err = librariesWithVisibleTitles(child, libs); err != nil {
		log.Printf("ListLibraries: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	user, err := LoadUser(userID)
	if err != nil || !user.Permissions.Has(models.PermManageSettings) {
		for i := range libs {
			libs[i].Path = ""
		}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(libs)
}

// librariesWithVisibleTitles retire les bibliothèques où un profil enfant n'a
// rien à voir : son onglet serait vide, et son nom en dirait déjà trop.
func librariesWithVisibleTitles(child parental.Limit, libs []libraries.Library) ([]libraries.Library, error) {
	if !child.Restricted() {
		return libs, nil
	}
	visible := []libraries.Library{}
	for _, lib := range libs {
		lower, upper := libraries.PathRange(lib.Path)
		query := `m.type = 'movie' AND m.file_path >= ? AND m.file_path < ?`
		if lib.Kind == libraries.KindShows {
			query = `m.type = 'show'` + showsWithinLibrary
		}
		var found bool
		err := database.DB.QueryRow(`SELECT EXISTS (SELECT 1 FROM medias m WHERE `+query+child.And("m")+`)`,
			lower, upper).Scan(&found)
		if err != nil {
			return nil, fmt.Errorf("look for visible titles in library %d: %w", lib.ID, err)
		}
		if found {
			visible = append(visible, lib)
		}
	}
	return visible, nil
}

// libraryFoldersResponse est la réponse de GET /api/libraries/folders.
type libraryFoldersResponse struct {
	// Root est le dossier parcouru, celui où le docker-compose monte les médias.
	Root    string             `json:"root"`
	Folders []libraries.Folder `json:"folders"`
}

// ListLibraryFolders propose les dossiers du conteneur qu'aucune bibliothèque
// ne couvre encore (GET /api/libraries/folders), pour que l'app préremplisse
// la création d'une bibliothèque (ADR-0155).
func ListLibraryFolders(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	libs, err := libraries.List()
	if err != nil {
		log.Printf("ListLibraryFolders: list: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	root := libraries.MediaRoot()
	folders, err := libraries.SuggestFolders(root, libs)
	if err != nil {
		// Un dossier illisible (droits, partage tombé) n'empêche pas de
		// créer une bibliothèque : le formulaire reste à remplir à la main.
		log.Printf("ListLibraryFolders: %v", err)
		folders = []libraries.Folder{}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(libraryFoldersResponse{Root: root, Folders: folders})
}

// CreateLibrary declares a library and starts indexing it (POST /api/libraries).
func CreateLibrary(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	req, ok := decodeLibraryRequest(w, r)
	if !ok {
		return
	}
	lib, err := libraries.Create(req.Name, req.Kind, req.Path)
	if err != nil {
		writeLibraryError(w, "CreateLibrary", err)
		return
	}
	// Une analyse déjà en cours ne la verra pas : le moniteur relit la liste
	// chaque minute et parcourt alors le nouveau dossier.
	scanLibraries()

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	json.NewEncoder(w).Encode(lib)
}

// UpdateLibrary renames a library or points it at another folder
// (PUT /api/libraries/:id). A folder that changes takes its catalog with it:
// what was indexed under the old one is forgotten, the new one is scanned.
func UpdateLibrary(w http.ResponseWriter, r *http.Request, ps httprouter.Params, _ int) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de bibliothèque invalide")
		return
	}
	req, ok := decodeLibraryRequest(w, r)
	if !ok {
		return
	}
	previous, updated, err := libraries.Update(id, req.Name, req.Path)
	if err != nil {
		writeLibraryError(w, "UpdateLibrary", err)
		return
	}
	if updated.Path != previous.Path {
		forgetLibraryFolder(previous.Path)
		scanLibraries()
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(updated)
}

// DeleteLibrary removes a library and its catalog (DELETE /api/libraries/:id).
// The files on disk are never touched.
func DeleteLibrary(w http.ResponseWriter, r *http.Request, ps httprouter.Params, _ int) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de bibliothèque invalide")
		return
	}
	lib, err := libraries.Delete(id)
	if err != nil {
		writeLibraryError(w, "DeleteLibrary", err)
		return
	}
	forgetLibraryFolder(lib.Path)
	w.WriteHeader(http.StatusNoContent)
}

// forgetLibraryFolderAsync retire du catalogue ce qui était indexé sous un
// dossier qui n'est plus celui d'une bibliothèque. En tâche de fond : il attend
// la fin d'une analyse en cours, qui peut durer.
func forgetLibraryFolderAsync(path string) {
	go safego.Run("handlers.forgetLibraryFolder", func() {
		if _, err := indexer.ForgetMediaUnder(path, libraries.Current()); err != nil {
			log.Printf("forgetLibraryFolder: %v", err)
		}
	})
}

func decodeLibraryRequest(w http.ResponseWriter, r *http.Request) (libraryRequest, bool) {
	var req libraryRequest
	r.Body = http.MaxBytesReader(w, r.Body, libraryBodyLimit)
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return libraryRequest{}, false
	}
	return req, true
}

// writeLibraryError répond l'erreur d'une écriture. Les messages sont ceux que
// l'app affiche tels quels sous le formulaire.
func writeLibraryError(w http.ResponseWriter, context string, err error) {
	switch {
	case errors.Is(err, libraries.ErrNotFound):
		writeJSONError(w, http.StatusNotFound, "Bibliothèque introuvable")
	case errors.Is(err, libraries.ErrInvalidName):
		writeJSONError(w, http.StatusBadRequest,
			"Donnez un nom à la bibliothèque ({0} caractères au plus)", libraries.MaxNameLength)
	case errors.Is(err, libraries.ErrInvalidKind):
		writeJSONError(w, http.StatusBadRequest, "Type de bibliothèque inconnu")
	case errors.Is(err, libraries.ErrInvalidPath):
		writeJSONError(w, http.StatusBadRequest, "Indiquez le chemin complet du dossier, tel que le serveur le voit")
	case errors.Is(err, libraries.ErrPathNotFound):
		writeJSONError(w, http.StatusBadRequest, "Ce dossier n'existe pas sur le serveur")
	case errors.Is(err, libraries.ErrPathTaken):
		writeJSONError(w, http.StatusConflict, "Ce dossier est déjà celui d'une autre bibliothèque")
	default:
		log.Printf("%s: %v", context, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	}
}

// libraryFilter lit le paramètre `library` d'une liste du catalogue. Absent,
// la liste couvre tout le serveur — ce que lisent la recherche et les apps
// d'avant les bibliothèques. ok est faux quand la réponse est déjà écrite.
func libraryFilter(w http.ResponseWriter, r *http.Request) (lib *libraries.Library, ok bool) {
	raw := strings.TrimSpace(r.URL.Query().Get("library"))
	if raw == "" {
		return nil, true
	}
	id, err := strconv.Atoi(raw)
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de bibliothèque invalide")
		return nil, false
	}
	found, err := libraries.Get(id)
	if err != nil {
		writeLibraryError(w, "libraryFilter", err)
		return nil, false
	}
	return &found, true
}
