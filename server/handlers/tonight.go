package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/push"
	"project-player/server/tonight"

	"github.com/julienschmidt/httprouter"
)

// « Une idée pour ce soir » (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir) : la
// carte de l'accueil et la notification du soir. Le choix du film est dans
// tonight.

// tonightIdea est le film proposé ce soir au compte.
type tonightIdea struct {
	Media models.Media `json:"media"`
	// Genres : numéros TMDB, que l'app nomme dans sa langue.
	Genres []int `json:"genres"`
	// Because est le titre vu qui explique l'idée ; vide quand rien de ce que
	// le compte a regardé ne lui ressemble.
	Because string `json:"because"`
}

type tonightResponse struct {
	// Idea est nul quand le serveur n'a plus rien à proposer.
	Idea *tonightIdea `json:"idea"`
}

type tonightNextRequest struct {
	MediaID int `json:"media_id"`
}

// GetTonight rend l'idée du soir (GET /api/tonight).
func GetTonight(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	writeTonight(w, r, userID, time.Now())
}

// NextTonight écarte l'idée affichée et en rend une autre
// (POST /api/tonight/next).
func NextTonight(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body tonightNextRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.MediaID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	now := time.Now()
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
	idea, err := tonightFor(userID, limit, languageOf(r), now)
	if err != nil {
		log.Printf("Tonight: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(tonightResponse{Idea: idea})
}

// tonightFor rend l'idée du soir prête à montrer, ou nil quand il n'y en a pas.
func tonightFor(userID int, limit parental.Limit, lang mediaLanguage, now time.Time) (*tonightIdea, error) {
	chosen, ok, err := tonight.Of(database.DB, userID, limit, now)
	if err != nil || !ok {
		return nil, err
	}
	// Tous les fichiers du film : « Regarder » offre les mêmes versions que
	// depuis une rangée de l'accueil.
	files, err := queryMediaList("Tonight", `
		SELECT `+mediaColumns+` FROM medias m
		WHERE m.type = 'movie' AND `+movieCardKey("m")+` = (SELECT `+movieCardKey("own")+` FROM medias own WHERE own.id = ?)`+limit.And("m"),
		chosen.MediaID)
	if err != nil {
		return nil, fmt.Errorf("load tonight film %d: %w", chosen.MediaID, err)
	}
	cards, err := groupMovieCards(files)
	if err != nil {
		return nil, fmt.Errorf("group tonight film %d: %w", chosen.MediaID, err)
	}
	if len(cards) == 0 {
		return nil, nil
	}
	genres, err := genresOf(chosen.MediaID)
	if err != nil {
		return nil, err
	}
	because, err := tonightReason(chosen.BecauseID, limit, lang)
	if err != nil {
		return nil, err
	}
	lang.media(&cards[0])
	return &tonightIdea{Media: cards[0], Genres: genres, Because: because}, nil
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
	// Un serveur redémarré dans la soirée l'envoie encore jusque-là ; après,
	// l'idée ne sert plus à rien.
	tonightLastHour = 22
)

// RunTonight annonce l'idée du soir aux appareils qui l'ont demandée.
func RunTonight(ctx context.Context) {
	if !config.PushEnabled() {
		return
	}
	// Chaque minute plutôt qu'un réveil posé pour 19 h : l'horloge d'une machine
	// mise en veille, ou qui change d'heure, le ferait sonner à côté.
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	done := ""
	for {
		now := time.Now()
		if hour := now.Hour(); hour >= tonightHour && hour < tonightLastHour && done != tonight.Day(now) {
			if err := announceTonight(now, pushSender.Send); err != nil {
				log.Printf("RunTonight: %v", err)
			} else {
				done = tonight.Day(now)
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// announceTonight envoie une notification par appareil abonné, une seule fois
// par compte et par soir. Rejouable après une erreur : un compte déjà servi ne
// l'est pas deux fois.
func announceTonight(now time.Time, send func(push.Subscription, push.Message)) error {
	devices, err := push.Subscribers(database.DB, push.KindTonightIdea)
	if err != nil {
		return err
	}
	byUser := map[int][]push.Subscription{}
	for _, device := range devices {
		byUser[device.UserID] = append(byUser[device.UserID], device)
	}
	for userID, phones := range byUser {
		if err := announceTonightTo(userID, phones, now, send); err != nil {
			return fmt.Errorf("announce tonight to user %d: %w", userID, err)
		}
	}
	return nil
}

func announceTonightTo(userID int, phones []push.Subscription, now time.Time, send func(push.Subscription, push.Message)) error {
	limit, err := parental.LimitOf(userID)
	if err != nil {
		return err
	}
	// Rédigés avant d'être réservés : une erreur ici laisse la minute suivante
	// recommencer.
	messages := make([]push.Message, len(phones))
	mediaID := 0
	for i, phone := range phones {
		idea, err := tonightFor(userID, limit, mediaLanguage{code: phone.Language}, now)
		if err != nil || idea == nil {
			return err
		}
		mediaID = idea.Media.ID
		messages[i] = tonightMessage(phone.Language, idea)
	}
	claimed, err := tonight.ClaimAnnouncement(database.DB, userID, now)
	if err != nil || !claimed {
		return err
	}
	log.Printf("RunTonight: film %d annoncé au compte %d", mediaID, userID)
	for i, phone := range phones {
		send(phone, messages[i])
	}
	return nil
}

func tonightMessage(language string, idea *tonightIdea) push.Message {
	body := idea.Media.Title
	if idea.Because != "" {
		body = i18n.T(language, "{0}, parce que vous avez regardé {1}", idea.Media.Title, idea.Because)
	}
	return push.Message{
		Kind:       push.KindTonightIdea,
		Title:      i18n.T(language, "Une idée pour ce soir"),
		Body:       body,
		MediaType:  "movie",
		TMDBID:     idea.Media.TMDBID,
		PosterPath: tmdbPosterPath(idea.Media.PosterURL),
	}
}
