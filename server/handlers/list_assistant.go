package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/i18n"
	"project-player/server/listassistant"
	"project-player/server/models"
	"project-player/server/tmdb"
	"project-player/server/watchlists"

	"github.com/julienschmidt/httprouter"
)

// L'assistant de liste (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste) :
// une phrase devient une proposition de titres rangés par catégories. Il ne
// range rien lui-même : l'app montre la proposition, et c'est l'ajout groupé
// (watch_list_batch.go) qui écrit ce que la personne a gardé.

// listAssistantClient parle au fournisseur. Sans échéance propre : un modèle
// gratuit met parfois vingt secondes à répondre, c'est le contexte de la
// demande qui borne. Une variable pour que les tests y mettent un faux.
var listAssistantClient = httpx.Unhurried

// listAssistantTMDBClient vérifie les titres proposés.
var listAssistantTMDBClient = httpx.Catalog

const (
	// listAssistantTimeout borne une demande entière, modèle et TMDB compris.
	listAssistantTimeout = 75 * time.Second
	// listAssistantBodyLimit : douze tours, dont les propositions renvoyées en
	// contexte.
	listAssistantBodyLimit = 256 << 10
	// keylessShortWait : en dessous, l'attente demandée par un service sans
	// clé est son espacement entre deux réponses ; au-delà, sa limite du jour.
	keylessShortWait = 2 * time.Minute
)

type listAssistantRequest struct {
	Messages []listassistant.Message `json:"messages"`
}

func listAssistantUsage() *listassistant.Usage {
	return listassistant.NewUsage(database.DB)
}

// listAssistantFor dit si ce compte peut parler à l'assistant, avec les
// réglages qui servent à lui répondre.
func listAssistantFor(userID int) (config.ListAssistant, bool, error) {
	settings := config.ListAssistantSettings()
	if !settings.Ready() {
		return settings, false, nil
	}
	user, err := LoadUser(userID)
	if err != nil {
		return settings, false, err
	}
	return settings, settings.Allows(userID, user.Administers()), nil
}

// GetListAssistantAccess dit au compte s'il peut parler à l'assistant, et ce
// qu'il lui reste de demandes aujourd'hui (GET /api/list-assistant). L'app y
// lit s'il faut montrer le bouton.
func GetListAssistantAccess(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, userID int) {
	settings, allowed, err := listAssistantFor(userID)
	if err != nil {
		log.Printf("GetListAssistantAccess: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	access := models.ListAssistantAccess{Available: allowed, DailyLimit: settings.DailyLimit}
	if allowed {
		if access.Remaining, err = listAssistantUsage().Remaining(userID, settings.DailyLimit); err != nil {
			log.Printf("GetListAssistantAccess: %v", err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
			return
		}
	}
	writeWatchListJSON(w, http.StatusOK, access)
}

// AskListAssistant demande une proposition pour une liste que le compte peut
// remplir (POST /api/lists/:id/assistant). Seuls sortent du serveur la
// conversation, le nom de la liste, ses catégories et ses titres.
func AskListAssistant(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	listID, ok := listIDParam(w, ps, "id")
	if !ok {
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, listAssistantBodyLimit)
	var req listAssistantRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	history, ok := listassistant.CleanHistory(req.Messages)
	if !ok {
		writeJSONError(w, http.StatusBadRequest, "Demande vide ou trop longue ({0} caractères au plus)",
			listassistant.MaxUserRunes)
		return
	}

	settings, allowed, err := listAssistantFor(userID)
	if err != nil {
		log.Printf("AskListAssistant: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if !allowed {
		writeJSONError(w, http.StatusForbidden, "L'assistant de liste n'est pas ouvert à ce compte")
		return
	}
	if config.TMDBAPIKey() == "" {
		// Sans TMDB aucun titre ne se vérifie : rien ne serait proposé.
		writeJSONError(w, http.StatusServiceUnavailable, "Clé d’API TMDB non configurée")
		return
	}

	detail, err := watchListStore().Get(userID, listID)
	if err != nil {
		writeWatchListError(w, "AskListAssistant", err)
		return
	}
	if !detail.CanEdit {
		writeWatchListError(w, "AskListAssistant", watchlists.ErrNotOwner)
		return
	}

	usage := listAssistantUsage()
	if spent, err := usage.Spend(userID, settings.DailyLimit); err != nil {
		log.Printf("AskListAssistant: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	} else if !spent {
		writeJSONError(w, http.StatusTooManyRequests,
			"Limite du jour atteinte ({0} demandes à l'assistant). Elle repart demain.", settings.DailyLimit)
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), listAssistantTimeout)
	defer cancel()
	brief := listAssistantBrief(r, detail)
	var draft listassistant.Draft
	provider, err := askListAssistantChain(ctx, settings, func(ctx context.Context, c listassistant.Client) error {
		var err error
		draft, err = c.Propose(ctx, brief, history)
		return err
	})
	if err != nil {
		// Le fournisseur n'a rien donné : la demande n'est pas comptée.
		if refundErr := usage.Refund(userID); refundErr != nil {
			log.Printf("AskListAssistant: %v", refundErr)
		}
		writeListAssistantFailure(w, provider, err)
		return
	}

	lang := languageOf(r)
	resolver := listassistant.Resolver{
		Locale: lang.tmdbLocale(),
		HasSeason: func(tmdbID, season int) bool {
			for _, known := range FetchTMDBShowSeasons(tmdbID, lang) {
				if known.Number == season {
					return true
				}
			}
			return false
		},
		Get: func(ctx context.Context, pathAndQuery string) (*http.Response, error) {
			return tmdb.GetContext(ctx, listAssistantTMDBClient, pathAndQuery)
		},
	}
	sections, unresolved := resolver.Resolve(ctx, draft)
	answer, err := listAssistantAnswer(detail, draft, sections, unresolved)
	if err != nil {
		log.Printf("AskListAssistant: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if answer.Remaining, err = usage.Remaining(userID, settings.DailyLimit); err != nil {
		log.Printf("AskListAssistant: %v", err)
	}
	writeWatchListJSON(w, http.StatusOK, answer)
}

// listAssistantBrief décrit la liste au modèle : son nom, ses catégories et
// ses titres. Rien du compte, ni de ce qu'il a vu.
func listAssistantBrief(r *http.Request, detail models.WatchListDetail) listassistant.Brief {
	brief := listassistant.Brief{ListName: detail.Name, Language: "français"}
	if i18n.FromRequest(r) == "en" {
		brief.Language = "anglais"
	}
	for _, sec := range detail.Sections {
		brief.Sections = append(brief.Sections, sec.Name)
	}
	for _, item := range detail.Items {
		title := item.Title
		if len(item.ReleaseDate) >= 4 {
			title = fmt.Sprintf("%s (%s)", title, item.ReleaseDate[:4])
		}
		if item.SeasonNumber > 0 {
			title = fmt.Sprintf("%s, saison %d", title, item.SeasonNumber)
		}
		brief.Existing = append(brief.Existing, title)
	}
	return brief
}

// listAssistantAnswer rattache chaque titre vérifié à ce que le serveur en
// sait : sa fiche s'il l'a, et s'il est déjà dans la liste.
func listAssistantAnswer(detail models.WatchListDetail, draft listassistant.Draft,
	sections []listassistant.Section, unresolved int) (models.ListAssistantAnswer, error) {
	answer := models.ListAssistantAnswer{
		Reply:      draft.Reply,
		Sections:   []models.ListAssistantSection{},
		Context:    draft.Context(),
		Unresolved: unresolved,
	}
	index, err := loadLibraryTMDBIndex()
	if err != nil {
		return answer, fmt.Errorf("load library index: %w", err)
	}
	// Une série et chacune de ses saisons sont des éléments distincts : la
	// saison fait partie de la clé.
	key := func(mediaType string, tmdbID, season int) string {
		return fmt.Sprintf("%s:%d:%d", mediaType, tmdbID, season)
	}
	inList := map[string]bool{}
	for _, item := range detail.Items {
		if item.TMDBID > 0 {
			inList[key(item.MediaType, item.TMDBID, item.SeasonNumber)] = true
		}
	}
	// Les saisons que le serveur a, lues une fois par série proposée.
	heldSeasons := map[int]map[int]int{}
	for _, sec := range sections {
		out := models.ListAssistantSection{Name: sec.Name, Titles: make([]models.ListAssistantTitle, 0, len(sec.Titles))}
		for _, t := range sec.Titles {
			id := strconv.Itoa(t.TMDBID)
			held := index.Movies
			if t.MediaType == string(models.TypeShow) {
				held = index.Shows
			}
			mediaID := held[id]
			if t.Season > 0 && mediaID > 0 {
				seasons, known := heldSeasons[mediaID]
				if !known {
					if seasons, err = heldSeasonEpisodes(mediaID); err != nil {
						return answer, err
					}
					heldSeasons[mediaID] = seasons
				}
				if seasons[t.Season] == 0 {
					// La série est là, pas cette saison : elle reste à demander.
					mediaID = 0
				}
			}
			out.Titles = append(out.Titles, models.ListAssistantTitle{
				TMDBID:         t.TMDBID,
				MediaType:      t.MediaType,
				SeasonNumber:   t.Season,
				Title:          t.Title,
				ReleaseDate:    t.ReleaseDate,
				PosterPath:     t.PosterPath,
				MediaID:        mediaID,
				InList:         inList[key(t.MediaType, t.TMDBID, t.Season)],
				ReplacesSeries: t.Season > 0 && inList[key(t.MediaType, t.TMDBID, 0)],
			})
		}
		answer.Sections = append(answer.Sections, out)
	}
	return answer, nil
}

// writeListAssistantFailure dit pourquoi le fournisseur n'a rien donné. 424 :
// la panne est chez lui, et la phrase doit arriver jusqu'à l'app
// (json_errors.go). Le détail part dans le journal, sans la clé.
func writeListAssistantFailure(w http.ResponseWriter, provider listassistant.Provider, err error) {
	var quota listassistant.QuotaError
	switch {
	case errors.Is(err, listassistant.ErrNeedsKey):
		writeJSONError(w, statusDependencyFailed,
			"Le service sans clé refuse la demande : un administrateur doit régler un service avec clé.")
	case provider.Keyless() && errors.As(err, &quota) && quota.RetryAfter <= keylessShortWait:
		// Le service espace ses réponses pour tout le serveur : dire combien
		// attendre vaut mieux qu'un « réessayez », et le dire en nombre pour
		// que l'app décompte puis renvoie seule la demande.
		writeAssistantWait(w, quota.RetryAfter)
	case provider.Keyless() && errors.Is(err, listassistant.ErrQuota):
		writeJSONError(w, statusDependencyFailed,
			"Le service sans clé a atteint sa limite pour ce serveur. Réessayez plus tard, ou demandez à un administrateur de régler un service avec clé.")
	case errors.Is(err, listassistant.ErrInvalidKey), errors.Is(err, listassistant.ErrNoKey):
		writeJSONError(w, statusDependencyFailed,
			"Le fournisseur de l'assistant refuse la clé du serveur : un administrateur doit la vérifier.")
	case errors.Is(err, listassistant.ErrQuota):
		writeJSONError(w, statusDependencyFailed,
			"Le quota du fournisseur de l'assistant est atteint. Réessayez dans quelques minutes.")
	case errors.Is(err, listassistant.ErrModel):
		writeJSONError(w, statusDependencyFailed,
			"Le modèle de l'assistant n'est plus disponible : un administrateur doit en choisir un autre.")
	case errors.Is(err, listassistant.ErrBadAnswer):
		// L'erreur porte le début de la réponse : sans lui, rien ne dit ce
		// que le modèle a écrit.
		log.Printf("assistant: %v", err)
		writeJSONError(w, statusDependencyFailed,
			"L'assistant n'a pas su répondre à cette demande. Reformulez-la.")
	default:
		log.Printf("AskListAssistant: %v", err)
		writeJSONError(w, statusDependencyFailed,
			"Le serveur ne joint pas le fournisseur de l'assistant. Réessayez dans un instant.")
	}
}

// writeAssistantWait répond l'espacement d'un service sans clé : la phrase,
// et le délai en secondes dans retry_after (et Retry-After). Avec ce nombre,
// l'app garde la demande en attente et l'envoie seule au bout du décompte
// (ADR 2026-12-08-fytroz-l-assistant-attend-son-tour) ; une app plus ancienne
// lit la phrase, comme avant.
func writeAssistantWait(w http.ResponseWriter, wait time.Duration) {
	seconds := int((wait + time.Second - 1) / time.Second)
	if seconds < 1 {
		seconds = 1
	}
	text := i18n.Respond(w, "Le service sans clé espace ses réponses pour tout le serveur. Réessayez dans {0} secondes.", seconds)
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Retry-After", strconv.Itoa(seconds))
	w.WriteHeader(statusDependencyFailed)
	_ = json.NewEncoder(w).Encode(assistantWaitResponse{Error: text, RetryAfter: seconds})
}
