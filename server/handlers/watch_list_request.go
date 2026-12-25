package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"

	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/models"
	"project-player/server/safego"

	"github.com/julienschmidt/httprouter"
)

// Demander d'un coup les titres d'une liste (ADR
// 2026-12-08-fytroz-demander-une-liste-d-un-coup) : tous, ou seulement ceux
// que le serveur n'a pas. Le serveur fait le tri et parle au compagnon, titre
// par titre comme le bouton « Demander », pour que l'app n'envoie qu'un appel
// et reçoive un récapitulatif.

const (
	// listRequestAll : chaque titre part, même un titre déjà là ; le
	// compagnon complète ce qui manque d'une série et dit le reste.
	listRequestAll = "all"
	// listRequestMissing : seuls partent les titres que le serveur n'a pas,
	// ceux de l'onglet « À demander ».
	listRequestMissing = "missing"
	// listRequestWorkers : chaque demande fait lire TMDB et écrire le
	// gestionnaire de téléchargement chez le compagnon ; quatre à la fois
	// tiennent une liste de cent titres en une demi-minute sans l'engorger.
	listRequestWorkers = 4
)

type watchListRequestBody struct {
	Scope string `json:"scope"`
}

// listTitleRequest est la demande d'un titre, au format du catalogue.
type listTitleRequest struct {
	TMDBID     int     `json:"tmdbId"`
	MediaType  string  `json:"mediaType"`
	Title      string  `json:"title"`
	PosterPath *string `json:"posterPath"`
}

// listTitleRequester est ce que la demande groupée prend du compagnon.
// mediahub.Client le fait ; les tests le doublent.
type listTitleRequester interface {
	AvailabilityBatch(ctx context.Context, items []mediahub.BatchItem) (map[string]mediahub.BatchStatus, error)
	CreateRequest(ctx context.Context, as mediahub.Account, body []byte) (int, []byte, error)
}

// RequestWatchListTitles demande les titres d'une liste que le compte voit
// (POST /api/lists/:id/request). La route exige request_media ; le compagnon
// juge encore chaque demande, comme celles du catalogue.
func RequestWatchListTitles(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 1<<10)
	var req watchListRequestBody
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil ||
		(req.Scope != listRequestAll && req.Scope != listRequestMissing) {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	detail, err := watchListStore().Get(userID, listID)
	if err != nil {
		writeWatchListError(w, "RequestWatchListTitles", err)
		return
	}
	hub := mediaHubClient(mediaHubHTTPClient)
	if !hub.Configured() {
		writeMediaHubFailure(w, "RequestWatchListTitles", mediahub.ErrNotConfigured)
		return
	}
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	result := requestListTitles(r.Context(), hub, account, detail.Items,
		req.Scope == listRequestMissing, i18n.FromWriter(w))
	requestTrack.adopt(userID)
	writeWatchListJSON(w, http.StatusOK, result)
}

// companionMediaType : une liste dit « show », le compagnon « tv ».
func companionMediaType(listType string) string {
	if listType == string(models.TypeShow) {
		return "tv"
	}
	return listType
}

// alreadyRequested : le compagnon a une demande en route pour ce titre.
// Une demande jamais partie chez le gestionnaire (not_sent) se renvoie.
func alreadyRequested(status mediahub.BatchStatus) bool {
	switch status.Status {
	case "pending", "approved", "processing":
		return status.RequestState != mediahub.RequestNotSent
	}
	return false
}

// requestListTitles trie les titres d'une liste, envoie ceux qui doivent
// partir et rend le récapitulatif, dans l'ordre de la liste.
func requestListTitles(ctx context.Context, hub listTitleRequester, as mediahub.Account,
	items []models.WatchListItem, onlyMissing bool, lang string) models.WatchListRequestResult {
	statuses := listAvailability(ctx, hub, items)
	outcomes := make([]models.WatchListRequestOutcome, len(items))
	var toSend []int
	for i, item := range items {
		outcomes[i] = models.WatchListRequestOutcome{
			ItemID: item.ID, MediaType: item.MediaType, TMDBID: item.TMDBID, Title: item.Title,
		}
		status := statuses[mediahub.AvailabilityKey(companionMediaType(item.MediaType), item.TMDBID)]
		switch {
		case item.TMDBID <= 0 && item.MediaID > 0:
			outcomes[i].Outcome = models.ListRequestAvailable
		case item.TMDBID <= 0:
			outcomes[i].Outcome = models.ListRequestFailed
			outcomes[i].Error = i18n.T(lang, "Ce titre n'a pas d'identifiant TMDB : il ne se demande pas")
		case onlyMissing && (item.MediaID > 0 || status.Status == "available"):
			outcomes[i].Outcome = models.ListRequestAvailable
		case alreadyRequested(status):
			outcomes[i].Outcome = models.ListRequestAlready
		default:
			toSend = append(toSend, i)
		}
	}

	// stop : le compagnon ne répond plus, ou refuse le compte. Les titres
	// suivants échoueraient de même : ils ne partent pas.
	var stop atomic.Pointer[string]
	jobs := make(chan int)
	var wg sync.WaitGroup
	for n := 0; n < listRequestWorkers && n < len(toSend); n++ {
		wg.Add(1)
		go safego.Run("requestListTitles", func() {
			defer wg.Done()
			for i := range jobs {
				if reason := stop.Load(); reason != nil {
					outcomes[i].Outcome, outcomes[i].Error = models.ListRequestFailed, *reason
					continue
				}
				item := items[i]
				status := statuses[mediahub.AvailabilityKey(companionMediaType(item.MediaType), item.TMDBID)]
				outcome, message, halt := sendListTitle(ctx, hub, as, item, status, lang)
				outcomes[i].Outcome, outcomes[i].Error = outcome, message
				if halt {
					stop.CompareAndSwap(nil, &message)
				}
			}
		})
	}
	for _, i := range toSend {
		jobs <- i
	}
	close(jobs)
	wg.Wait()

	result := models.WatchListRequestResult{Items: outcomes}
	for _, o := range outcomes {
		switch o.Outcome {
		case models.ListRequestRequested:
			result.Requested++
		case models.ListRequestAlready:
			result.AlreadyRequested++
		case models.ListRequestAvailable:
			result.Available++
		default:
			result.Failed++
		}
	}
	return result
}

// listAvailability lit l'état des titres chez le compagnon, par lots de
// MaxBatch. Une panne n'empêche pas de demander : le tri retombe sur ce que
// le serveur a (MediaID), et le compagnon dira le reste à chaque demande.
func listAvailability(ctx context.Context, hub listTitleRequester, items []models.WatchListItem) map[string]mediahub.BatchStatus {
	var batch []mediahub.BatchItem
	for _, item := range items {
		if item.TMDBID > 0 {
			batch = append(batch, mediahub.BatchItem{TMDBID: item.TMDBID, MediaType: companionMediaType(item.MediaType)})
		}
	}
	statuses := map[string]mediahub.BatchStatus{}
	for start := 0; start < len(batch); start += mediahub.MaxBatch {
		end := min(start+mediahub.MaxBatch, len(batch))
		chunk, err := hub.AvailabilityBatch(ctx, batch[start:end])
		if err != nil {
			if !errors.Is(err, mediahub.ErrUnsupported) && !mediahub.IsUnreachable(err) {
				log.Printf("requestListTitles: availability: %v", err)
			}
			return statuses
		}
		for key, status := range chunk {
			statuses[key] = status
		}
	}
	return statuses
}

// sendListTitle envoie un titre au compagnon, comme le bouton « Demander » :
// une série part entière, le compagnon choisit ses saisons. halt dit que les
// titres suivants échoueraient pareil.
func sendListTitle(ctx context.Context, hub listTitleRequester, as mediahub.Account,
	item models.WatchListItem, status mediahub.BatchStatus, lang string) (outcome, message string, halt bool) {
	// Le corps de contract/mediahub/request_create.json, sans saisons. Une
	// struct de chaînes et d'entiers s'encode toujours : l'erreur ne peut venir.
	body, _ := json.Marshal(listTitleRequest{
		TMDBID:     item.TMDBID,
		MediaType:  companionMediaType(item.MediaType),
		Title:      item.Title,
		PosterPath: tmdbPosterPath(item.PosterURL),
	})
	code, answer, err := hub.CreateRequest(ctx, as, body)
	if err != nil {
		if !mediahub.IsUnreachable(err) {
			log.Printf("requestListTitles: %s %d: %v", item.MediaType, item.TMDBID, err)
		}
		return models.ListRequestFailed, i18n.T(lang, "{0} ne répond pas", companionLabel()), true
	}
	invalidateMediaHubStatus(item.TMDBID)
	already := models.ListRequestAlready
	if status.Status == "available" {
		already = models.ListRequestAvailable
	}
	switch {
	case code >= 200 && code <= 299:
		var created struct {
			Created *bool `json:"created"`
		}
		// MediaHub dit created:false quand rien de neuf n'est parti (tout est
		// déjà demandé) ; OnyxHub ne le dit pas, et sa réussite est une demande.
		if json.Unmarshal(answer, &created) == nil && created.Created != nil && !*created.Created {
			return already, "", false
		}
		return models.ListRequestRequested, "", false
	case code == http.StatusConflict:
		return already, "", false
	case code == http.StatusForbidden:
		if reason := companionError(answer); reason != "" {
			return models.ListRequestFailed, reason, true
		}
		return models.ListRequestFailed, i18n.T(lang, "{0} refuse les demandes de ce compte", companionLabel()), true
	}
	if reason := companionError(answer); reason != "" {
		return models.ListRequestFailed, reason, false
	}
	return models.ListRequestFailed, i18n.T(lang, "{0} a refusé la demande (HTTP {1})", companionLabel(), code), false
}

// companionError lit le message d'un refus du compagnon ({ "error": … }).
func companionError(body []byte) string {
	var answer errorResponse
	if json.Unmarshal(body, &answer) != nil {
		return ""
	}
	return strings.TrimSpace(answer.Error)
}

// tmdbPosterPath rend le chemin TMDB d'une affiche rangée en adresse complète
// (« /abc.jpg »), ou nil pour une affiche d'ailleurs : le compagnon prend
// alors celle de TMDB.
func tmdbPosterPath(url string) *string {
	const base = "https://image.tmdb.org/t/p/"
	if !strings.HasPrefix(url, base) {
		return nil
	}
	rest := strings.TrimPrefix(url, base)
	slash := strings.IndexByte(rest, '/')
	if slash < 0 {
		return nil
	}
	path := rest[slash:]
	return &path
}
