package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/mediahub"

	"github.com/julienschmidt/httprouter"
)

// La suppression depuis l'administration d'Onyx (ADR-0115) : MediaHub
// retire d'abord le titre de sorraa ou de Radarr/Sonarr, qui en efface les
// fichiers (ADR-0128), et en supprime les demandes, puis Onyx efface ce qui
// reste et l'oublie. Dans cet ordre : un titre effacé du disque mais toujours
// suivi serait retéléchargé dans l'heure.

// adminStorageForgetTimeout : sorraa efface les fichiers avant de répondre, un
// par un, sur des disques qui se réveillent, et Sonarr relit toute sa liste de
// séries pour trouver la bonne par TMDB. Plus que ce que MediaHub leur laisse,
// moins que les 90 s de l'app. Variables pour les tests seulement.
var (
	adminStorageForgetTimeout = 80 * time.Second
	adminStorageForgetClient  = httpx.Unhurried
)

// storageTarget est ce qu'il faut à MediaHub pour retrouver le titre.
type storageTarget struct {
	mediaType string // « movie » ou « tv », comme chez MediaHub
	tmdbID    int
	season    *int
}

type adminStorageDeleteResponse struct {
	indexer.DeleteReport
	// MediaHub est nul sans MediaHub configuré, ou pour un titre sans TMDB.
	MediaHub *mediahub.Removal `json:"mediahub"`
}

// AdminDeleteStorage supprime le film, la série ou la saison :id partout
// (DELETE /api/admin/storage/:id). Avec ?stop_tracking=false, le gestionnaire
// garde le titre (la case « Arrêter le suivi » de MediaHub, décochée) : seuls
// les fichiers et les demandes partent, et c'est à Onyx de les effacer.
func AdminDeleteStorage(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || id <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return
	}
	target, err := loadStorageTarget(id)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusNotFound, "Média introuvable dans Onyx")
		return
	}
	if err != nil {
		log.Printf("AdminDeleteStorage: load %d: %v", id, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if !storageDeletions.begin(id) {
		// Incertain : la première suppression n'a pas fini, une suppression
		// groupée ne doit pas passer au titre suivant.
		writeStorageFailure(w, http.StatusConflict, true, i18n.Key("Ce titre est déjà en cours de suppression : actualisez dans un instant."))
		return
	}
	defer storageDeletions.end(id)
	keepTracking := r.URL.Query().Get("stop_tracking") == "false"
	if !storageDeletionAllowed(w, id, keepTracking) {
		return
	}

	var removal *mediahub.Removal
	if target.tmdbID > 0 {
		// Détaché de la requête : une app fermée ou un proxy qui raccroche
		// n'arrête pas MediaHub, et le titre resterait au catalogue d'Onyx sans
		// ses fichiers. Ce qui a été confirmé va à son terme.
		got, err := forgetInMediaHub(context.WithoutCancel(r.Context()), userID, target, keepTracking)
		switch {
		case errors.Is(err, mediahub.ErrNotConfigured) && strings.TrimSpace(config.MediaHubURL()) == "":
			// Pas de MediaHub : ni gestionnaire ni demandes à prévenir. Une
			// adresse sans clé, elle, veut dire qu'un gestionnaire suit peut-être
			// le titre : rien ne s'efface.
		case err != nil:
			writeForgetFailure(w, err, keepTracking)
			return
		default:
			removal = &got
		}
	}

	report, err := indexer.DeleteMedia(id)
	switch {
	case err == nil:
	case removal != nil && removal.ManagerRemoved && errors.Is(err, indexer.ErrMediaNotFound):
		// Le gestionnaire vient d'en effacer les fichiers, et le moniteur a
		// oublié le titre avant nous : c'est une suppression réussie. Sans
		// retrait, un titre introuvable ne prouve rien : le disque a pu se
		// démonter.
		report = indexer.DeleteReport{}
	case removal != nil:
		writeStorageEraseFailure(w, err, *removal)
		return
	default:
		writeStorageDeleteError(w, "AdminDeleteStorage", err)
		return
	}
	if target.tmdbID > 0 {
		invalidateMediaHubStatus(target.tmdbID)
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(adminStorageDeleteResponse{DeleteReport: report, MediaHub: removal})
}

// storageDeletionAllowed vérifie, avant de toucher à quoi que ce soit, que
// personne ne regarde le titre et qu'Onyx a le droit de le supprimer. Suivi
// gardé, le gestionnaire n'effacera rien : il faut en plus qu'Onyx puisse
// écrire sur le disque (ADR-0128). Faux : la réponse est écrite.
func storageDeletionAllowed(w http.ResponseWriter, id int, keepTracking bool) bool {
	family, err := storageFamily(id)
	if err != nil {
		log.Printf("AdminDeleteStorage: family %d: %v", id, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return false
	}
	if viewers := playbackActivity.viewersOf(family); len(viewers) > 0 {
		writeJSONError(w, http.StatusConflict, "{0} regarde ce contenu en ce moment : rien n'a été supprimé.", strings.Join(viewers, ", "))
		return false
	}
	check := indexer.CheckDeletable
	if keepTracking {
		check = indexer.CheckErasable
	}
	if err := check(id); err != nil {
		writeStorageDeleteError(w, "AdminDeleteStorage", err)
		return false
	}
	return true
}

// deletionsUnderWay retient les titres dont la suppression n'est pas finie. Une
// app qui a cessé d'attendre (90 s) et qu'on presse de nouveau ne doit pas faire
// partir un second retrait pendant le premier.
type deletionsUnderWay struct {
	mu  sync.Mutex
	ids map[int]bool
}

var storageDeletions = &deletionsUnderWay{ids: map[int]bool{}}

// begin réserve le titre ; faux s'il est déjà en cours de suppression.
func (d *deletionsUnderWay) begin(id int) bool {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.ids[id] {
		return false
	}
	d.ids[id] = true
	return true
}

func (d *deletionsUnderWay) end(id int) {
	d.mu.Lock()
	defer d.mu.Unlock()
	delete(d.ids, id)
}

// loadStorageTarget lit le type et le TMDB du média ; une saison prend ceux
// de sa série et son numéro. Un épisode seul n'est pas proposé ici.
func loadStorageTarget(id int) (storageTarget, error) {
	var mediaType, title string
	var tmdbID, seasonNumber, parentTMDB int
	err := database.DB.QueryRow(`SELECT m.type, COALESCE(m.title, ''), COALESCE(m.tmdb_id, 0), COALESCE(m.season_number, 0), COALESCE(p.tmdb_id, 0)
		FROM medias m LEFT JOIN medias p ON p.id = m.parent_id
		WHERE m.id = ? AND m.type IN ('movie', 'show', 'season')`, id).
		Scan(&mediaType, &title, &tmdbID, &seasonNumber, &parentTMDB)
	if err != nil {
		return storageTarget{}, err
	}
	switch mediaType {
	case "movie":
		return storageTarget{mediaType: "movie", tmdbID: tmdbID}, nil
	case "show":
		return storageTarget{mediaType: "tv", tmdbID: tmdbID}, nil
	default:
		// Une vieille ligne a pu garder 0 pour « Saison 4 » : sorraa effacerait
		// les épisodes spéciaux, et la saison 4 reviendrait.
		if seasonNumber == 0 {
			seasonNumber = indexer.SeasonNumberFromTitle(title)
		}
		return storageTarget{mediaType: "tv", tmdbID: parentTMDB, season: &seasonNumber}, nil
	}
}

func forgetInMediaHub(parent context.Context, userID int, target storageTarget, keepTracking bool) (mediahub.Removal, error) {
	account, err := mediaHubAccount(userID)
	if err != nil {
		return mediahub.Removal{}, err
	}
	ctx, cancel := context.WithTimeout(parent, adminStorageForgetTimeout)
	defer cancel()
	client := mediaHubClient(adminStorageForgetClient)
	if keepTracking {
		return client.ForgetRequests(ctx, account, target.tmdbID, target.mediaType, target.season)
	}
	return client.ForgetMedia(ctx, account, target.tmdbID, target.mediaType, target.season)
}
