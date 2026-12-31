package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"strconv"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/notify"

	"github.com/julienschmidt/httprouter"
)

var mediaHubHTTPClient = httpx.Long

// Le compagnon de demandes : MediaHub par son API v1, OnyxHub tant qu'il n'est
// pas retiré, ou Overseerr et Jellyseerr (ADR-0136), réglé par request_service,
// mediahub_url et mediahub_api_key. Le dialecte se choisit dans le package
// mediahub (ADR-0089) ; les handlers ne voient que le client. Les formats
// échangés sont épinglés par contract/mediahub/, contract/seerr/ et, pour
// OnyxHub, contract/onyxhub/ (ADR-0075).

// mediaHubAvailability et mediaHubWaiting gardent les noms que lisent les
// écrans du catalogue.
type (
	mediaHubAvailability = mediahub.Availability
	mediaHubWaiting      = mediahub.Waiting
)

// mediaHubClient rend le client réglé, avec l'échéance choisie.
func mediaHubClient(client *http.Client) mediahub.Client {
	return mediahub.Client{
		BaseURL:  config.MediaHubURL(),
		APIKey:   config.MediaHubAPIKey(),
		HTTP:     client,
		Service:  config.RequestService(),
		Language: config.TMDBLanguage(),
	}
}

// companionLabel est le nom du compagnon réglé, pour les messages.
func companionLabel() string { return config.RequestService().Label() }

// mediaHubInboundKey est la clé que MediaHub présente quand il appelle Onyx
// (évènements, annuaire, stockage, rachat d'un code). Avec Overseerr ou
// Jellyseerr la clé réglée est la leur : ils n'appellent jamais Onyx, et elle
// n'ouvre rien ici (ADR-0136). Vide, toute vérification échoue.
func mediaHubInboundKey() string {
	if config.RequestService().Seerr() {
		return ""
	}
	return config.MediaHubAPIKey()
}

// mediaHubAccount rend le compte Onyx au nom duquel parler. MediaHub retrouve
// son compte par l'id, puis par le nom en repli (ADR-0090).
func mediaHubAccount(userID int) (mediahub.Account, error) {
	username, err := playerUsername(userID)
	if err != nil {
		return mediahub.Account{}, err
	}
	return mediahub.Account{ID: userID, Username: username}, nil
}

// MediaHubRequest relaie une demande (POST /api/requests).
func MediaHubRequest(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	body, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	if err != nil || !json.Valid(body) {
		writeMediaHubError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}

	// Drop the cached availability for this title: the request we are about to
	// forward changes it, and a stale "unknown" would re-offer a season the
	// user just asked for.
	var payload struct {
		TMDBID int `json:"tmdbId"`
	}
	if json.Unmarshal(body, &payload) == nil {
		invalidateMediaHubStatus(payload.TMDBID)
	}
	// Les saisons choisies sont celles que la fiche a affichées.
	body = withEpisodeGroup(body)

	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	status, answer, err := mediaHubClient(mediaHubHTTPClient).CreateRequest(r.Context(), account, body)
	if err != nil {
		writeMediaHubFailure(w, "MediaHubRequest", err)
		return
	}
	if status < 200 || status > 299 {
		writeMediaHubFailure(w, "MediaHubRequest", &mediahub.StatusError{Status: status, Body: answer})
		return
	}
	newRequestPush.nudge()
	stirRequests(userID)
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_, _ = w.Write(answer)
}

// myRequestsResponse est la liste de « Mes demandes » et de « Toutes les
// demandes », au format d'Onyx (contract/requests_mine.json).
type myRequestsResponse struct {
	Requests []mediahub.Lot `json:"requests"`
}

// MediaHubMyRequests rend les demandes du compte en lots
// (GET /api/requests/mine, ADR-0073 et 0087).
func MediaHubMyRequests(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	serveMediaHubLots(w, r, userID, mediahub.ScopeMine)
}

func serveMediaHubLots(w http.ResponseWriter, r *http.Request, userID int, scope mediahub.Scope) {
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	lots, err := mediaHubClient(mediaHubHTTPClient).Requests(r.Context(), account, scope)
	if err != nil {
		writeMediaHubFailure(w, "MediaHubRequests", err)
		return
	}
	if lots == nil {
		lots = []mediahub.Lot{}
	}
	requestPosters.Complete(lots)
	explainLotsWaiting(r, lots)
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(myRequestsResponse{Requests: lots})
}

// MediaHubRequestFeed rend les nouvelles demandes de tous les comptes
// (GET /api/requests/feed?after=), que l'app d'un administrateur relève en
// tâche de fond pour notifier (ADR-0077). Le curseur est un entier rendu par
// le compagnon : on ne transmet que lui, pas la requête brute de l'app.
//
// L'app annonce tout ce que ce flux rend : il suit donc le groupe du compte. 403
// est la réponse que toutes ses versions lisent comme « pas de flux ici ».
func MediaHubRequestFeed(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var after *int
	if raw := r.URL.Query().Get("after"); raw != "" {
		value, err := strconv.Atoi(raw)
		if err != nil || value < 0 {
			writeMediaHubError(w, http.StatusBadRequest, "Curseur invalide")
			return
		}
		after = &value
	}
	receives, err := notices.Receives(userID, notify.NewRequest)
	if err != nil {
		log.Printf("MediaHubRequestFeed: %v", err)
		writeMediaHubError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if !receives {
		writeMediaHubError(w, http.StatusForbidden, "Votre groupe ne reçoit pas les nouvelles demandes")
		return
	}
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	feed, err := mediaHubClient(mediaHubHTTPClient).Feed(r.Context(), account, after)
	if err != nil {
		writeMediaHubFailure(w, "MediaHubRequestFeed", err)
		return
	}
	requestPosters.CompleteFeed(feed.Requests)
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(feed)
}

// fetchMediaHubAvailability rend la disponibilité d'un titre, ou nil quand le
// compagnon n'est pas réglé ou que l'appel échoue. L'ordre d'épisodes qu'elle
// annonce est retenu au passage : l'appelant qui construit ensuite les saisons
// les lit déjà dans cet ordre.
//
// client selects the timeout budget: pass tmdbFastClient on screens that used
// to be a local read, mediaHubHTTPClient when the caller can afford to wait.
func fetchMediaHubAvailability(tmdbID int, mediaType string, client *http.Client) *mediaHubAvailability {
	hub := mediaHubClient(client)
	if !hub.Configured() {
		return nil
	}
	availability, err := hub.Availability(contextBackground(), tmdbID, mediaType)
	if err != nil {
		// Un MediaHub muet se dirait vingt fois par page du catalogue : seule
		// une réponse inattendue mérite le journal.
		if !mediahub.IsUnreachable(err) {
			log.Printf("fetchMediaHubAvailability: %s %d: %v", mediaType, tmdbID, err)
		}
		return nil
	}
	applyMediaHubEpisodeOrder(tmdbID, mediaType, availability)
	return availability
}

// titleAvailability : fetchMediaHubAvailability, et si un compagnon réglé
// n'a pas répondu. Sans cette nuance, la fiche lisait « inconnu » à chaque
// MediaHub lent (« Client.Timeout exceeded ») : l'app perdait le statut d'un
// titre demandé et retirait sa carte de suivi.
func titleAvailability(tmdbID int, mediaType string, client *http.Client) (availability *mediaHubAvailability, unreachable bool) {
	availability = fetchMediaHubAvailability(tmdbID, mediaType, client)
	return availability, availability == nil && mediaHubClient(client).Configured()
}

func mediaHubAccountOrFail(w http.ResponseWriter, userID int) (mediahub.Account, bool) {
	account, err := mediaHubAccount(userID)
	if err != nil {
		writeMediaHubError(w, http.StatusUnauthorized, "Utilisateur introuvable")
		return mediahub.Account{}, false
	}
	return account, true
}

// writeMediaHubFailure traduit une erreur du client pour l'app : la réponse
// du compagnon passe telle quelle (MediaHub y met { error, code }), le reste
// devient un message court. L'app lit 503 comme « pas de compagnon » : lui seul
// le dit, par son code et non par son corps. Tout autre échec du compagnon est
// une panne passagère (ADR-0077).
func writeMediaHubFailure(w http.ResponseWriter, where string, err error) {
	var status *mediahub.StatusError
	switch {
	case errors.As(err, &status):
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(relayedStatus(status.Status))
		if json.Valid(status.Body) {
			_, _ = w.Write(status.Body)
		} else {
			_ = json.NewEncoder(w).Encode(errorResponse{Error: i18n.Respond(w, "Réponse illisible de {0}", companionLabel())})
		}
	case errors.Is(err, mediahub.ErrNotConfigured):
		writeMediaHubError(w, http.StatusServiceUnavailable, "{0} n'est pas configuré sur ce serveur", companionLabel())
	case errors.Is(err, mediahub.ErrUnsupported):
		writeMediaHubError(w, http.StatusNotImplemented, "Le compagnon de demandes de ce serveur ne le permet pas")
	default:
		// L'app a lâché la requête (fiche quittée, sondage remplacé) : rien
		// n'est en panne, et personne ne lira la réponse.
		if !errors.Is(err, context.Canceled) {
			log.Printf("%s: %v", where, err)
		}
		writeMediaHubError(w, statusDependencyFailed, "{0} ne répond pas", companionLabel())
	}
}

// relayedStatus est le code sous lequel l'app reçoit la réponse du compagnon.
// Une panne (5xx) perdrait son explication en route (statusDependencyFailed),
// et son 503 se lirait « pas de compagnon » ; son 401, une clé refusée, se
// lirait comme une session expirée. Seul 501 (« ne sait pas faire ») garde son
// sens pour l'app.
func relayedStatus(status int) int {
	switch {
	case status == http.StatusNotImplemented:
		return status
	case status >= http.StatusInternalServerError, status == http.StatusUnauthorized:
		return statusDependencyFailed
	default:
		return status
	}
}

func playerUsername(userID int) (string, error) {
	var username string
	err := database.DB.QueryRow("SELECT username FROM users WHERE id = ?", userID).Scan(&username)
	if err == sql.ErrNoRows {
		return "", err
	}
	return username, err
}

// writeMediaHubError : même contrat que writeJSONError, pour les routes
// MediaHub (phrase française, {0} pour les valeurs, ADR-0138).
func writeMediaHubError(w http.ResponseWriter, status int, message string, args ...any) {
	text := i18n.Respond(w, message, args...)
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(errorResponse{Error: text})
}
