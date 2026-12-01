package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strings"
	"time"

	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/safego"

	"github.com/julienschmidt/httprouter"
)

// Le gestionnaire de stockage dans l'administration d'Onyx (ADR-0115) : la
// même liste que celle de MediaHub (ADR-0114), plus l'affiche et qui a
// demandé chaque titre, pour faire de la place depuis l'app. Le détail et la
// suppression sont les handlers de MediaHub, derrière une permission d'Onyx.

// adminStorageRequest : une demande MediaHub du titre, par compte.
type adminStorageRequest struct {
	Requester   string `json:"requester"`
	RequestedAt string `json:"requested_at,omitempty"`
	Status      string `json:"status"`
	Seasons     []int  `json:"seasons,omitempty"`
}

type adminStorageItem struct {
	mediaHubStorageItem
	PosterURL string                `json:"poster_url,omitempty"`
	Requests  []adminStorageRequest `json:"requests"`
	// PlayingBy : les comptes qui le regardent en ce moment. Non vide, il ne
	// se supprime pas.
	PlayingBy []string `json:"playing_by"`
}

// adminStorageList : RequestsAvailable dit si MediaHub a répondu. Faux,
// « aucune demande » ne veut rien dire et l'app n'affiche pas la colonne.
// TrackingChoice dit si MediaHub sait garder le suivi d'un titre supprimé :
// faux, l'app ne propose pas la case « Arrêter le suivi ». DeletionBlocked dit,
// prêt à afficher, pourquoi aucun titre connu de MediaHub (TMDBID) ne pourra
// être supprimé : l'app grise ses boutons au lieu de laisser essayer.
type adminStorageList struct {
	Items             []adminStorageItem `json:"items"`
	RequestsAvailable bool               `json:"requests_available"`
	TrackingChoice    bool               `json:"tracking_choice"`
	DeletionBlocked   string             `json:"deletion_blocked,omitempty"`
}

// adminStorageRequestsTimeout : la liste vient du disque et ne doit pas
// attendre un MediaHub lent ; sans réponse, elle part sans les demandes.
// Variable pour les tests seulement.
var adminStorageRequestsTimeout = 6 * time.Second

// AdminStorage rend films et séries avec taille, dernière lecture, affiche et
// demandeurs (GET /api/admin/storage).
func AdminStorage(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	movies, err := loadStorageMovies()
	var shows []mediaHubStorageItem
	if err == nil {
		shows, err = loadStorageShows()
	}
	var posters map[int]string
	if err == nil {
		posters, err = loadStoragePosters()
	}
	if err != nil {
		log.Printf("AdminStorage: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}

	hub := loadStorageHub(r.Context(), userID)
	items := attachStorageRequests(append(movies, shows...), posters, hub.lots)
	viewers := playbackActivity.viewersByTitle()
	for i := range items {
		if names := viewers[items[i].ID]; names != nil {
			items[i].PlayingBy = names
		}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(adminStorageList{
		Items:             items,
		RequestsAvailable: hub.available,
		TrackingChoice:    hub.removals.KeepsTracking,
		DeletionBlocked:   storageBlockText(i18n.FromRequest(r), hub.removals),
	})
}

func loadStoragePosters() (map[int]string, error) {
	rows, err := database.DB.Query(`SELECT id, COALESCE(poster_url, '') FROM medias
		WHERE type IN ('movie', 'show') AND COALESCE(poster_url, '') != ''`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	posters := map[int]string{}
	for rows.Next() {
		var id int
		var url string
		if err := rows.Scan(&id, &url); err != nil {
			return nil, err
		}
		posters[id] = url
	}
	return posters, rows.Err()
}

// storageHub : ce que MediaHub dit au gestionnaire de stockage. available dit
// si lots est sa réponse, removals ce qu'il saura faire d'une suppression.
type storageHub struct {
	lots      []mediahub.Lot
	available bool
	removals  mediahub.RemovalSupport
}

// loadStorageHub lit toutes les demandes au nom de l'administrateur. Un
// serveur sans MediaHub n'est pas une panne : il n'a simplement pas de
// demandes à montrer.
func loadStorageHub(parent context.Context, userID int) storageHub {
	account, err := mediaHubAccount(userID)
	if err != nil {
		log.Printf("AdminStorage: account %d: %v", userID, err)
		return storageHub{}
	}
	client := mediaHubClient(mediaHubHTTPClient)
	// La case du suivi a sa propre échéance : une longue liste de demandes ne
	// doit pas la faire disparaître, la suppression arrêterait alors le suivi.
	removals := make(chan mediahub.RemovalSupport, 1)
	go safego.Run("admin storage removal support", func() {
		defer close(removals)
		ctx, cancel := context.WithTimeout(parent, adminStorageRequestsTimeout)
		defer cancel()
		removals <- client.RemovalSupport(ctx, account)
	})

	ctx, cancel := context.WithTimeout(parent, adminStorageRequestsTimeout)
	defer cancel()
	// Toutes, jusqu'à la dernière : un titre dont la demande manque passerait
	// pour « jamais demandé », et c'est là-dessus qu'on choisit ce qui part.
	lots, complete, err := client.AllRequests(ctx, account)
	switch {
	case err == nil && !complete:
		log.Printf("AdminStorage: requests: %d lots read, more remain", len(lots))
	case err != nil && !errors.Is(err, mediahub.ErrNotConfigured) && !errors.Is(err, mediahub.ErrUnsupported):
		log.Printf("AdminStorage: requests: %v", err)
	}
	available := err == nil && complete
	if !available {
		lots = nil
	}
	return storageHub{lots: lots, available: available, removals: <-removals}
}

// storageRequestKey rapproche une ligne du disque d'une demande MediaHub :
// MediaHub écrit « tv » là où Onyx écrit « show ».
func storageRequestKey(mediaType string, tmdbID int) string {
	if mediaType == "tv" {
		mediaType = "show"
	}
	return mediahub.AvailabilityKey(mediaType, tmdbID)
}

// attachStorageRequests pose affiche et demandes sur chaque ligne. Un titre
// sans tmdb_id n'a pas pu être demandé : il reste sans demande.
func attachStorageRequests(rows []mediaHubStorageItem, posters map[int]string, lots []mediahub.Lot) []adminStorageItem {
	byKey := map[string][]adminStorageRequest{}
	for _, lot := range lots {
		// Une demande sans demandeur (compte supprimé) compte quand même : le
		// titre a été demandé.
		if lot.TMDBID <= 0 {
			continue
		}
		key := storageRequestKey(lot.MediaType, lot.TMDBID)
		byKey[key] = append(byKey[key], adminStorageRequest{
			Requester:   strings.TrimSpace(lot.Requester),
			RequestedAt: lot.RequestedAt,
			Status:      lot.Status,
			Seasons:     lot.Seasons,
		})
	}
	items := make([]adminStorageItem, 0, len(rows))
	for _, row := range rows {
		item := adminStorageItem{mediaHubStorageItem: row, PosterURL: posters[row.ID], Requests: []adminStorageRequest{}, PlayingBy: []string{}}
		if row.TMDBID > 0 {
			if requests := byKey[storageRequestKey(row.Type, row.TMDBID)]; requests != nil {
				item.Requests = requests
			}
		}
		items = append(items, item)
	}
	return items
}
