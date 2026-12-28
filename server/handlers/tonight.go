package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"math/rand/v2"
	"net/http"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/parental"
	"project-player/server/tonight"

	"github.com/julienschmidt/httprouter"
)

// « Des idées pour ce soir » (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir) : les
// cartes de l'accueil et la notification du soir. Le choix des titres est dans
// tonight.

// tonightIdea est un film ou une série proposés ce soir au compte.
type tonightIdea struct {
	Media models.Media `json:"media"`
	// Genres : numéros TMDB, que l'app nomme dans sa langue.
	Genres []int `json:"genres"`
	// Because est le titre vu qui explique l'idée ; vide quand rien de ce que
	// le compte a regardé ne lui ressemble.
	Because string `json:"because"`
}

type tonightResponse struct {
	// Idea est le premier film des idées, pour une app d'avant, qui n'en montre
	// qu'une et la lance comme un film. Nul quand il n'y en a pas.
	Idea *tonightIdea `json:"idea"`
	// Ideas : au plus tonight.Count, dans l'ordre où elles se montrent.
	Ideas []tonightIdea `json:"ideas"`
	// Off dit pourquoi il n'y en a pas quand quelqu'un les a coupées : "self",
	// "admin" ou "server" (tonight_choice.go). Vide sinon, même sans idée.
	Off string `json:"off"`
}

type tonightNextRequest struct {
	MediaID int `json:"media_id"`
	// Seen : « Déjà vu ». Le titre rejoint l'historique ; une série, tous ses
	// épisodes d'un coup, que l'app n'a pas sous la main.
	Seen bool `json:"seen"`
}

// GetTonight rend les idées du soir (GET /api/tonight).
func GetTonight(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	writeTonight(w, r, userID, time.Now())
}

// NextTonight écarte une idée affichée et rend les idées, une autre à sa place
// (POST /api/tonight/next).
func NextTonight(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body tonightNextRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.MediaID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	now := time.Now()
	if body.Seen {
		if err := markTitleSeen(userID, body.MediaID); err != nil {
			log.Printf("NextTonight: %v", err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
			return
		}
	}
	if err := tonight.Pass(database.DB, userID, body.MediaID, now); err != nil {
		log.Printf("NextTonight: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	writeTonight(w, r, userID, now)
}

func writeTonight(w http.ResponseWriter, r *http.Request, userID int, now time.Time) {
	limit, ok := childLimit(w, userID)
	if !ok {
		return
	}
	off, err := tonightOff(userID)
	ideas := []tonightIdea{}
	if err == nil && off == "" {
		ideas, err = tonightFor(userID, limit, languageOf(r), now)
	}
	if err != nil {
		log.Printf("Tonight: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	answer := tonightResponse{Ideas: ideas, Off: off}
	for i := range ideas {
		if ideas[i].Media.Type == models.TypeMovie {
			answer.Idea = &ideas[i]
			break
		}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(answer)
}

// markTitleSeen marque un film vu, ou tous les épisodes d'une série.
func markTitleSeen(userID, mediaID int) error {
	ids, err := playableIDs(mediaID)
	if err != nil {
		return err
	}
	tx, err := database.DB.Begin()
	if err != nil {
		return fmt.Errorf("mark title %d seen: %w", mediaID, err)
	}
	defer tx.Rollback()
	for _, id := range ids {
		if _, err := applyWatched(tx, userID, id, true); err != nil {
			return fmt.Errorf("mark media %d seen: %w", id, err)
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("mark title %d seen: %w", mediaID, err)
	}
	return nil
}

// playableIDs rend le film lui-même, ou les épisodes de la série.
func playableIDs(mediaID int) ([]int, error) {
	rows, err := database.DB.Query(`
		SELECT id FROM medias WHERE id = ?1 AND type = 'movie'
		UNION ALL
		SELECT e.id FROM medias e JOIN medias up ON up.id = e.parent_id
		WHERE e.type = 'episode' AND (up.id = ?1 OR (up.type = 'season' AND up.parent_id = ?1))`, mediaID)
	if err != nil {
		return nil, fmt.Errorf("list playable media of %d: %w", mediaID, err)
	}
	defer rows.Close()
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan playable media of %d: %w", mediaID, err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

// tonightFor rend les idées du soir prêtes à montrer. Jamais nil : une liste vide
// s'écrit [], pas null.
func tonightFor(userID int, limit parental.Limit, lang mediaLanguage, now time.Time) ([]tonightIdea, error) {
	chosen, err := tonight.Of(database.DB, userID, limit, now)
	if err != nil {
		return nil, err
	}
	ideas := make([]tonightIdea, 0, len(chosen))
	for _, choice := range chosen {
		media, found, err := tonightMedia(choice, limit)
		if err != nil {
			return nil, err
		}
		if !found {
			continue
		}
		genres, err := genresOf(choice.MediaID)
		if err != nil {
			return nil, err
		}
		because, err := tonightReason(choice.BecauseID, limit, lang)
		if err != nil {
			return nil, err
		}
		lang.media(&media)
		ideas = append(ideas, tonightIdea{Media: media, Genres: genres, Because: because})
	}
	return ideas, nil
}

// tonightMedia lit la fiche d'une idée. Un film vient avec tous ses fichiers :
// « Regarder » offre les mêmes versions que depuis une rangée de l'accueil.
func tonightMedia(choice tonight.Idea, limit parental.Limit) (models.Media, bool, error) {
	where := `m.id = ?`
	if choice.Type == models.TypeMovie {
		where = `m.type = 'movie' AND ` + movieCardKey("m") + ` = (SELECT ` + movieCardKey("own") + ` FROM medias own WHERE own.id = ?)`
	}
	cards, err := queryMediaList("Tonight", `
		SELECT `+mediaColumns+` FROM medias m
		WHERE `+where+limit.And("m"), choice.MediaID)
	if err == nil && choice.Type == models.TypeMovie {
		cards, err = groupMovieCards(cards)
	}
	if err != nil {
		return models.Media{}, false, fmt.Errorf("load tonight title %d: %w", choice.MediaID, err)
	}
	if len(cards) == 0 {
		return models.Media{}, false, nil
	}
	return cards[0], true, nil
}

// tonightReason nomme le titre vu qui explique l'idée. Un titre que ses parents
// ont caché depuis à un profil enfant n'est pas nommé.
func tonightReason(mediaID int, limit parental.Limit, lang mediaLanguage) (string, error) {
	if mediaID == 0 {
		return "", nil
	}
	visible, err := limit.Allows(mediaID)
	if err != nil || !visible {
		return "", err
	}
	found, err := queryMediaList("Tonight", `SELECT `+mediaColumns+` FROM medias m WHERE m.id = ?`, mediaID)
	if err != nil {
		return "", fmt.Errorf("load tonight reason %d: %w", mediaID, err)
	}
	if len(found) == 0 {
		return "", nil
	}
	lang.media(&found[0])
	return found[0].Title, nil
}

func genresOf(mediaID int) ([]int, error) {
	rows, err := database.DB.Query(`SELECT genre_id FROM media_genres WHERE media_id = ? ORDER BY rowid`, mediaID)
	if err != nil {
		return nil, fmt.Errorf("load genres of media %d: %w", mediaID, err)
	}
	defer rows.Close()
	genres := []int{}
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan genre of media %d: %w", mediaID, err)
		}
		genres = append(genres, id)
	}
	return genres, rows.Err()
}

const (
	// L'heure de la notification, dans le fuseau du serveur (TZ) : après le
	// travail, avant que la soirée soit choisie.
	tonightHour = 19
	// Passé cette heure, l'idée ne sert plus à rien : elle attend un autre soir.
	tonightLastHour = 22
	// tonightRest : elle ne s'ajoute pas à une notification qui vient de sonner.
	tonightRest = 2 * time.Hour
	// Entre deux idées, de trois à six jours, tirés à chaque fois : chaque soir
	// lassait, et un jour fixe deviendrait une habitude.
	tonightMinDays = 3
	tonightMaxDays = 6
)

// RunTonight annonce l'idée du soir, de temps en temps.
func RunTonight(ctx context.Context) {
	// Chaque minute plutôt qu'un réveil posé pour 19 h : l'horloge d'une machine
	// mise en veille, ou qui change d'heure, le ferait sonner à côté.
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	for {
		now := time.Now()
		if hour := now.Hour(); hour >= tonightHour && hour < tonightLastHour {
			if err := announceTonight(now); err != nil {
				log.Printf("RunTonight: %v", err)
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// announceTonight annonce l'idée du soir aux comptes dont c'est le tour.
// Rejouable : un compte servi ne l'est plus avant plusieurs jours, et celui qui
// n'est pas disponible le sera peut-être à la minute suivante.
func announceTonight(now time.Time) error {
	if !config.TonightEnabled() {
		return nil
	}
	users, err := accountsFor(notify.TonightIdea)
	if err != nil {
		return err
	}
	for _, user := range users {
		if user.TonightOff != "" {
			continue
		}
		if err := announceTonightTo(user.ID, now); err != nil {
			return fmt.Errorf("announce tonight to user %d: %w", user.ID, err)
		}
	}
	return nil
}

func announceTonightTo(userID int, now time.Time) error {
	turn := fmt.Sprintf("tonight:%d", userID)
	next, known, err := readState(turn)
	if err != nil || (known && int64(next) > now.Unix()) {
		return err
	}
	good, err := notices.GoodMoment(userID, notify.TonightIdea, now, tonightRest)
	if err != nil || !good {
		return err
	}
	limit, err := parental.LimitOf(userID)
	if err != nil {
		return err
	}
	// Rédigée avant d'être réservée : une erreur ici laisse la minute suivante
	// recommencer.
	var title notify.Title
	name := notify.Text{Spoken: map[string]string{}}
	because := notify.Text{Spoken: map[string]string{}}
	mediaID := 0
	for _, lang := range i18n.Languages() {
		ideas, err := tonightFor(userID, limit, mediaLanguage{code: lang}, now)
		if err != nil || len(ideas) == 0 {
			return err
		}
		// La première de l'accueil : un film, tant que le serveur en a un.
		idea := ideas[0]
		if mediaID != 0 && idea.Media.ID != mediaID {
			// Un titre vu ou retiré entre deux langues : la minute suivante relit tout.
			return fmt.Errorf("tonight idea of user %d changed while being written", userID)
		}
		mediaID = idea.Media.ID
		title = tonightTitle(idea.Media)
		name.Spoken[lang] = idea.Media.Title
		if idea.Because != "" {
			because.Spoken[lang] = idea.Because
		}
	}
	claimed, err := claimTurn(turn, now, nextTonightTurn(now))
	if err != nil || !claimed {
		return err
	}
	notice := notify.Tonight(title, name, because, now)
	notice.UserID = userID
	notices.Post(notice)
	return nil
}

// nextTonightTurn tire le soir de la prochaine idée.
func nextTonightTurn(now time.Time) time.Time {
	days := tonightMinDays + rand.IntN(tonightMaxDays-tonightMinDays+1)
	return time.Date(now.Year(), now.Month(), now.Day()+days, tonightHour, 0, 0, 0, now.Location())
}

// claimTurn réserve un tour et fixe le suivant : vrai une seule fois avant next.
func claimTurn(key string, now, next time.Time) (bool, error) {
	result, err := database.DB.Exec(`INSERT INTO notification_state (key, value) VALUES (?1, ?2)
		ON CONFLICT (key) DO UPDATE SET value = ?2 WHERE value <= ?3`, key, next.Unix(), now.Unix())
	if err != nil {
		return false, fmt.Errorf("claim %s: %w", key, err)
	}
	n, err := result.RowsAffected()
	return n > 0, err
}

func tonightTitle(media models.Media) notify.Title {
	kind := "movie"
	if media.Type == models.TypeShow {
		kind = "tv"
	}
	return notify.Title{MediaType: kind, TMDBID: media.TMDBID, PosterPath: tmdbPosterPath(media.PosterURL)}
}
