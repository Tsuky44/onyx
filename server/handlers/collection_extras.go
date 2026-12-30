package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/listassistant"
	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/tmdb"

	"github.com/julienschmidt/httprouter"
)

// CompleteCollection demande à l'assistant ce qui entoure une saga : séries,
// films dérivés, documentaires (POST /api/collection/:id/assistant). Seuls le
// nom de la saga et ses films sortent du serveur. La réponse est gardée pour
// tout le serveur : la page de la saga la montre ensuite à chacun, sans
// nouvelle demande.
func CompleteCollection(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	collectionID, ok := collectionIDParam(w, ps)
	if !ok {
		return
	}
	fail := func(err error) {
		log.Printf("CompleteCollection: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	}
	settings, allowed, err := listAssistantFor(userID)
	if err != nil {
		fail(err)
		return
	}
	if !allowed {
		writeJSONError(w, http.StatusForbidden, "L'assistant de liste n'est pas ouvert à ce compte")
		return
	}
	if config.TMDBAPIKey() == "" {
		writeJSONError(w, http.StatusServiceUnavailable, "Clé d’API TMDB non configurée")
		return
	}
	collection := indexer.FetchCollectionDetails(collectionTMDBClient, collectionID, languageOf(r).code)
	if collection == nil {
		writeJSONError(w, http.StatusNotFound, "Collection introuvable")
		return
	}

	usage := listAssistantUsage()
	if spent, err := usage.Spend(userID, settings.DailyLimit); err != nil {
		fail(err)
		return
	} else if !spent {
		writeJSONError(w, http.StatusTooManyRequests,
			"Limite du jour atteinte ({0} demandes à l'assistant). Elle repart demain.", settings.DailyLimit)
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), listAssistantTimeout)
	defer cancel()
	brief := sagaBrief(r, collection)
	var draft listassistant.Draft
	provider, err := askListAssistantChain(ctx, settings, func(ctx context.Context, c listassistant.Client) error {
		var err error
		draft, err = c.CompleteSaga(ctx, brief)
		return err
	})
	if err != nil {
		// Le fournisseur n'a rien donné : la demande n'est pas comptée.
		if refundErr := usage.Refund(userID); refundErr != nil {
			log.Printf("CompleteCollection: %v", refundErr)
		}
		writeListAssistantFailure(w, provider, err)
		return
	}

	resolver := listassistant.Resolver{
		Locale: languageOf(r).tmdbLocale(),
		Get: func(ctx context.Context, pathAndQuery string) (*http.Response, error) {
			return tmdb.GetContext(ctx, listAssistantTMDBClient, pathAndQuery)
		},
	}
	sections, _ := resolver.Resolve(ctx, draft)
	extras := sagaGroups(collection.Parts, sections)
	language := collectionLanguage(r)
	if len(extras) > 0 {
		err = saveCollectionExtras(collectionID, language, extras)
	} else {
		// Rien de neuf : ce qu'on avait déjà trouvé reste.
		extras, err = loadCollectionExtras(collectionID, language)
	}
	if err != nil {
		fail(err)
		return
	}
	answer := models.CollectionExtras{}
	// Fermé aux profils enfants (listAssistantFor) : rien à cacher ici.
	if answer.Extras, err = visibleGroups(parental.Limit{}, extras); err != nil {
		fail(err)
		return
	}
	if answer.Remaining, err = usage.Remaining(userID, settings.DailyLimit); err != nil {
		log.Printf("CompleteCollection: %v", err)
	}
	writeWatchListJSON(w, http.StatusOK, answer)
}

func sagaBrief(r *http.Request, collection *models.CollectionDetails) listassistant.SagaBrief {
	brief := listassistant.SagaBrief{Name: collection.Name, Language: "français"}
	if i18n.FromRequest(r) == "en" {
		brief.Language = "anglais"
	}
	for _, part := range collection.Parts {
		brief.Films = append(brief.Films, titleWithYear(part.Title, part.Year))
	}
	return brief
}

// sagaGroups range les titres vérifiés par catégorie, dans leur ordre de
// sortie, sans les films que la saga a déjà.
func sagaGroups(parts []models.CatalogItem, sections []listassistant.Section) []models.CollectionGroup {
	inSaga := make(map[int]bool, len(parts))
	for _, part := range parts {
		inSaga[part.TMDBID] = true
	}
	var groups []models.CollectionGroup
	for _, sec := range sections {
		indexer.SortByRelease(sec.Titles, func(i int) string { return sec.Titles[i].ReleaseDate })
		group := models.CollectionGroup{Name: sec.Name}
		for _, t := range sec.Titles {
			if t.MediaType == string(models.TypeMovie) && inSaga[t.TMDBID] {
				continue
			}
			item := models.CatalogItem{TMDBID: t.TMDBID, Title: t.Title, MediaType: t.MediaType}
			if t.PosterPath != "" {
				item.PosterURL = "https://image.tmdb.org/t/p/w500" + t.PosterPath
			}
			if len(t.ReleaseDate) >= 4 {
				item.Year = t.ReleaseDate[:4]
			}
			group.Titles = append(group.Titles, item)
		}
		if len(group.Titles) > 0 {
			groups = append(groups, group)
		}
	}
	return groups
}

// visibleGroups rattache les titres à la bibliothèque et ne garde que ce que
// le compte peut voir ; une catégorie vidée disparaît.
func visibleGroups(limit parental.Limit, groups []models.CollectionGroup) ([]models.CollectionGroup, error) {
	visible := make([]models.CollectionGroup, 0, len(groups))
	for _, group := range groups {
		attachLocalIDs(group.Titles)
		titles, err := onlyVisibleCatalogItems(limit, group.Titles)
		if err != nil {
			return nil, err
		}
		if len(titles) > 0 {
			visible = append(visible, models.CollectionGroup{Name: group.Name, Titles: titles})
		}
	}
	return visible, nil
}

// collectionLanguage : les catégories sont dans la langue de l'app, les titres
// dans celle des médias.
func collectionLanguage(r *http.Request) string {
	return i18n.FromRequest(r) + "/" + languageOf(r).code
}

func loadCollectionExtras(collectionID int, language string) ([]models.CollectionGroup, error) {
	var stored string
	err := database.DB.QueryRow(`SELECT extras FROM collection_extras WHERE collection_id = ? AND language = ?`,
		collectionID, language).Scan(&stored)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("load extras of collection %d: %w", collectionID, err)
	}
	var groups []models.CollectionGroup
	if err := json.Unmarshal([]byte(stored), &groups); err != nil {
		return nil, fmt.Errorf("decode extras of collection %d: %w", collectionID, err)
	}
	return groups, nil
}

func saveCollectionExtras(collectionID int, language string, groups []models.CollectionGroup) error {
	data, err := json.Marshal(groups)
	if err != nil {
		return fmt.Errorf("encode extras of collection %d: %w", collectionID, err)
	}
	if _, err := database.DB.Exec(`
		INSERT INTO collection_extras (collection_id, language, extras) VALUES (?, ?, ?)
		ON CONFLICT (collection_id, language) DO UPDATE SET extras = excluded.extras, created_at = CURRENT_TIMESTAMP`,
		collectionID, language, string(data)); err != nil {
		return fmt.Errorf("save extras of collection %d: %w", collectionID, err)
	}
	return nil
}
