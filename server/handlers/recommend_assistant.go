package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strconv"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/listassistant"
	"project-player/server/models"
	"project-player/server/tmdb"

	"github.com/julienschmidt/httprouter"
)

// L'assistant recommande quoi regarder (ADR
// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder) : le même service
// que l'assistant de liste, ouvert aux mêmes comptes et compté sur la même
// limite du jour. Il ne fait que proposer : ouvrir un titre ou le demander
// reste un geste de la personne, par les routes habituelles.

type recommendRequest struct {
	Messages []listassistant.Message `json:"messages"`
	// ServerOnly : s'en tenir à ce que le serveur a.
	ServerOnly bool `json:"server_only"`
	// UseHistory : tenir compte de ce que le compte a regardé. Faux, rien de
	// lui ne sort du serveur.
	UseHistory bool `json:"use_history"`
}

// AskRecommendations propose des films et des séries à regarder
// (POST /api/assistant/recommendations). Sortent du serveur : la
// conversation, des titres de la bibliothèque et, si le compte le veut, les
// derniers titres qu'il a regardés. Jamais son nom.
func AskRecommendations(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	r.Body = http.MaxBytesReader(w, r.Body, listAssistantBodyLimit)
	var req recommendRequest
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
	fail := func(err error) {
		log.Printf("AskRecommendations: %v", err)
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

	brief := listassistant.RecommendBrief{Language: "français", ServerOnly: req.ServerOnly}
	if i18n.FromRequest(r) == "en" {
		brief.Language = "anglais"
	}
	if req.UseHistory {
		if brief.Watched, err = recentlyWatchedTitles(userID); err != nil {
			fail(err)
			return
		}
	}
	if brief.Library, brief.LibraryComplete, err = libraryTitles(); err != nil {
		fail(err)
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
	var draft listassistant.Draft
	provider, err := askListAssistantChain(ctx, settings, func(ctx context.Context, c listassistant.Client) error {
		var err error
		draft, err = c.Recommend(ctx, brief, history)
		return err
	})
	if err != nil {
		// Le fournisseur n'a rien donné : la demande n'est pas comptée.
		if refundErr := usage.Refund(userID); refundErr != nil {
			log.Printf("AskRecommendations: %v", refundErr)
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
	sections, unresolved := resolver.Resolve(ctx, draft)
	index, err := loadLibraryTMDBIndex()
	if err != nil {
		fail(fmt.Errorf("load library index: %w", err))
		return
	}
	seen, err := watchedMediaIDs(userID)
	if err != nil {
		fail(err)
		return
	}
	answer := models.RecommendationAnswer{
		Reply:      draft.Reply,
		Titles:     []models.ListAssistantTitle{},
		Context:    draft.RecommendContext(),
		ServerOnly: req.ServerOnly || draft.ServerOnly(),
		Unresolved: unresolved,
	}
	for _, sec := range sections {
		for _, t := range sec.Titles {
			held := index.Movies
			if t.MediaType == string(models.TypeShow) {
				held = index.Shows
			}
			mediaID := held[strconv.Itoa(t.TMDBID)]
			if answer.ServerOnly && mediaID == 0 {
				// Le modèle ne connaît pas toute la bibliothèque : c'est ici
				// que « sur le serveur » est tenu.
				answer.NotOnServer++
				continue
			}
			if mediaID != 0 && seen[mediaID] {
				// La consigne le demande déjà au modèle, qui ne voit qu'une
				// partie de l'historique et passe outre : c'est ici que « pas
				// ce qu'elle a déjà vu » est tenu.
				answer.AlreadySeen++
				continue
			}
			answer.Titles = append(answer.Titles, models.ListAssistantTitle{
				TMDBID: t.TMDBID, MediaType: t.MediaType, Title: t.Title,
				ReleaseDate: t.ReleaseDate, PosterPath: t.PosterPath, MediaID: mediaID,
			})
		}
	}
	if answer.Remaining, err = usage.Remaining(userID, settings.DailyLimit); err != nil {
		log.Printf("AskRecommendations: %v", err)
	}
	writeWatchListJSON(w, http.StatusOK, answer)
}

// titleWithYear écrit « Titre (année) », comme la consigne cite un titre.
func titleWithYear(title, releaseDate string) string {
	if len(releaseDate) >= 4 {
		return fmt.Sprintf("%s (%s)", title, releaseDate[:4])
	}
	return title
}

// recentlyWatchedTitles rend les derniers films que le compte a terminés et
// les dernières séries dont il a terminé un épisode, du plus récent au plus
// ancien. Des titres seuls : ni dates, ni positions.
func recentlyWatchedTitles(userID int) ([]string, error) {
	rows, err := database.DB.Query(`
		SELECT title, release_date FROM (
			SELECT m.id AS id, m.title AS title, COALESCE(m.release_date, '') AS release_date, p.updated_at AS seen
			FROM progressions p
			JOIN medias m ON m.id = p.media_id AND m.type = 'movie'
			WHERE p.user_id = ? AND p.is_finished = 1
			UNION ALL
			SELECT sh.id, sh.title, COALESCE(sh.release_date, ''), p.updated_at
			FROM progressions p
			JOIN medias e ON e.id = p.media_id AND e.type = 'episode'
			JOIN medias sn ON sn.id = e.parent_id AND sn.type = 'season'
			JOIN medias sh ON sh.id = sn.parent_id AND sh.type = 'show'
			WHERE p.user_id = ? AND p.is_finished = 1
		)
		GROUP BY id
		ORDER BY MAX(seen) DESC, id DESC
		LIMIT ?`, userID, userID, listassistant.MaxWatched)
	if err != nil {
		return nil, fmt.Errorf("load recently watched: %w", err)
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var title, date string
		if err := rows.Scan(&title, &date); err != nil {
			return nil, fmt.Errorf("scan recently watched: %w", err)
		}
		out = append(out, titleWithYear(title, date))
	}
	return out, rows.Err()
}

// watchedMediaIDs rend les films que le compte a terminés et les séries dont
// il a terminé au moins un épisode : des titres à ne plus lui recommander.
// L'historique entier, pas seulement les MaxWatched derniers cités au modèle.
func watchedMediaIDs(userID int) (map[int]bool, error) {
	rows, err := database.DB.Query(`
		SELECT m.id
		FROM progressions p
		JOIN medias m ON m.id = p.media_id AND m.type = 'movie'
		WHERE p.user_id = ? AND p.is_finished = 1
		UNION
		SELECT sn.parent_id
		FROM progressions p
		JOIN medias e ON e.id = p.media_id AND e.type = 'episode'
		JOIN medias sn ON sn.id = e.parent_id AND sn.type = 'season'
		WHERE p.user_id = ? AND p.is_finished = 1 AND sn.parent_id IS NOT NULL`, userID, userID)
	if err != nil {
		return nil, fmt.Errorf("load watched medias: %w", err)
	}
	defer rows.Close()
	seen := map[int]bool{}
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan watched medias: %w", err)
		}
		seen[id] = true
	}
	return seen, rows.Err()
}

// libraryTitles rend les films et séries du serveur que la consigne peut
// citer, les derniers arrivés d'abord, et dit s'ils y sont tous.
func libraryTitles() (titles []string, complete bool, err error) {
	rows, err := database.DB.Query(`
		SELECT title, COALESCE(release_date, '') FROM medias
		WHERE type IN ('movie', 'show')
		GROUP BY type, title, COALESCE(release_date, '')
		ORDER BY MAX(created_at) DESC, MAX(id) DESC
		LIMIT ?`, listassistant.MaxLibrary+1)
	if err != nil {
		return nil, false, fmt.Errorf("load library titles: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var title, date string
		if err := rows.Scan(&title, &date); err != nil {
			return nil, false, fmt.Errorf("scan library titles: %w", err)
		}
		titles = append(titles, titleWithYear(title, date))
	}
	if err := rows.Err(); err != nil {
		return nil, false, fmt.Errorf("load library titles: %w", err)
	}
	if len(titles) > listassistant.MaxLibrary {
		return titles[:listassistant.MaxLibrary], false, nil
	}
	return titles, true, nil
}
