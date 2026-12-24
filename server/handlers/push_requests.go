package handlers

import (
	"context"
	"fmt"
	"log"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/models"
	"project-player/server/push"
	"project-player/server/ttlcache"
)

// Ce qui s'annonce à propos des demandes.
//
// Une nouvelle demande se lit dans le flux du compagnon, celui que l'app
// relève elle-même (ADR-0077), et non dans l'évènement que MediaHub pousse :
// le flux existe aussi chez Overseerr et Jellyseerr, contient les demandes
// faites sur le site du compagnon, et numérote les demandes comme l'app les
// connaît. L'évènement ne fait qu'avancer le relevé.
//
// Le sort d'une demande, lui, vient de l'évènement : seul MediaHub le dit.

const (
	requestFeedInterval = time.Minute
	// requestSettle laisse arriver les autres saisons d'un même geste :
	// MediaHub écrit une ligne, et envoie un évènement, par saison.
	requestSettle = 3 * time.Second
	// maxPushNote borne le motif d'un refus, que le message emporte en entier.
	maxPushNote = 200
)

// newRequestWatch relève le flux des demandes pour les administrateurs abonnés.
type newRequestWatch struct {
	nudged chan struct{}

	// Lus et écrits par la seule boucle de run.
	companion string
	cursors   map[int]int
	failing   bool
}

var newRequestPush = newRequestWatch{nudged: make(chan struct{}, 1), cursors: map[int]int{}}

// nudge demande un relevé sans attendre la minute.
func (n *newRequestWatch) nudge() {
	select {
	case n.nudged <- struct{}{}:
	default:
	}
}

func (n *newRequestWatch) run(ctx context.Context) {
	ticker := time.NewTicker(requestFeedInterval)
	defer ticker.Stop()
	for {
		n.check(ctx, pushSender.Send)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		case <-n.nudged:
			select {
			case <-ctx.Done():
				return
			case <-time.After(requestSettle):
			}
		}
	}
}

// check relève le flux de chaque administrateur abonné. Le premier relevé
// d'un compte pose son curseur sans rien annoncer : ce qui a été demandé
// serveur éteint, l'app le trouve par son propre relevé.
func (n *newRequestWatch) check(ctx context.Context, send func(push.Subscription, push.Message)) {
	hub := mediaHubClient(mediaHubHTTPClient)
	// Un autre compagnon a une autre numérotation.
	if companion := string(hub.Service) + " " + hub.BaseURL; companion != n.companion {
		n.companion, n.cursors = companion, map[int]int{}
	}
	if !hub.Configured() {
		return
	}
	subscribers, err := push.Subscribers(database.DB, push.KindNewRequest)
	if err != nil {
		log.Printf("push: %v", err)
		return
	}
	devices := map[int][]push.Subscription{}
	for _, s := range subscribers {
		devices[s.UserID] = append(devices[s.UserID], s)
	}
	for userID := range n.cursors {
		if len(devices[userID]) == 0 {
			delete(n.cursors, userID)
		}
	}
	for userID, targets := range devices {
		user, err := LoadUser(userID)
		if err != nil || !user.Permissions.Has(models.PermManageSettings) {
			delete(n.cursors, userID)
			continue
		}
		var after *int
		if cursor, ok := n.cursors[userID]; ok {
			after = &cursor
		}
		feed, err := hub.Feed(ctx, mediahub.Account{ID: userID, Username: user.Username}, after)
		if err != nil {
			// Une panne dure : une ligne à son début, pas une par minute.
			if !n.failing && ctx.Err() == nil {
				log.Printf("push: flux des demandes illisible: %v", err)
			}
			n.failing = true
			continue
		}
		n.failing = false
		n.cursors[userID] = feed.Cursor
		if after == nil {
			continue
		}
		requestPosters.CompleteFeed(feed.Requests)
		for _, entry := range feed.Requests {
			for _, target := range targets {
				send(target, newRequestMessage(target.Language, entry))
			}
		}
	}
}

func newRequestMessage(lang string, entry mediahub.FeedEntry) push.Message {
	return push.Message{
		Kind:       push.KindNewRequest,
		ID:         entry.ID,
		Title:      i18n.T(lang, "Nouvelle demande de {0}", entry.Requester),
		Body:       requestedTitle(lang, entry.Title, entry.MediaType, entry.Seasons),
		MediaType:  entry.MediaType,
		TMDBID:     entry.TMDBID,
		PosterPath: entry.PosterPath,
	}
}

// requestedTitle nomme ce qui a été demandé, comme l'app
// (NewRequestAlert.body) : le titre, puis « Film » ou les saisons.
func requestedTitle(lang, title, mediaType string, seasons []int) string {
	what := i18n.T(lang, "Film")
	switch {
	case mediaType == "movie":
	case len(seasons) == 0:
		what = i18n.T(lang, "Série")
	case len(seasons) == 1:
		what = i18n.T(lang, "Saison {0}", seasons[0])
	default:
		numbers := make([]string, len(seasons))
		for i, season := range seasons {
			numbers[i] = strconv.Itoa(season)
		}
		what = i18n.T(lang, "Saisons {0}", strings.Join(numbers, ", "))
	}
	return title + " · " + what
}

// requestOutcome est ce qu'un changement de statut apprend au demandeur.
type requestOutcome string

const (
	outcomeNone      requestOutcome = ""
	outcomeApproved  requestOutcome = "approved"
	outcomeDeclined  requestOutcome = "declined"
	outcomeAvailable requestOutcome = "available"
)

// requestOutcomeOf : une demande n'est « acceptée » que si quelqu'un l'a examinée.
// Une demande approuvée d'office n'a jamais attendu, et le passage en
// téléchargement d'une demande déjà acceptée n'est pas une nouvelle.
func requestOutcomeOf(previous, status string) requestOutcome {
	switch {
	case status == previous:
		return outcomeNone
	case status == "available":
		return outcomeAvailable
	case status == "declined":
		return outcomeDeclined
	case previous == "pending" && (status == "approved" || status == "processing"):
		return outcomeApproved
	}
	return outcomeNone
}

// requestUpdate réunit les saisons d'une même demande qui changent ensemble.
type requestUpdate struct {
	outcome requestOutcome
	request mediahub.Request
	seasons []int
}

// requestUpdateWatch annonce au demandeur le sort de sa demande.
type requestUpdateWatch struct {
	settle time.Duration
	send   func(push.Subscription, push.Message)

	mu      sync.Mutex
	pending map[string]*requestUpdate
	// said : une demande dont le statut retombe puis remonte (disponibilité
	// relue pendant un remplacement de fichier) n'est pas annoncée deux fois.
	// Par demande et non par titre : une nouvelle demande du même titre, elle,
	// a droit à sa réponse.
	said *ttlcache.Cache[bool]
}

func newRequestUpdateWatch(settle time.Duration, send func(push.Subscription, push.Message)) *requestUpdateWatch {
	return &requestUpdateWatch{
		settle:  settle,
		send:    send,
		pending: map[string]*requestUpdate{},
		said:    ttlcache.New[bool](12*time.Hour, 1000),
	}
}

var requestUpdatePush = newRequestUpdateWatch(requestSettle, pushSender.Send)

// observe reçoit un changement de statut annoncé par MediaHub.
func (u *requestUpdateWatch) observe(data mediahub.RequestEventData) {
	outcome := requestOutcomeOf(data.PreviousStatus, data.Request.Status)
	if outcome == outcomeNone || data.Request.Requester == "" || !config.PushEnabled() {
		return
	}
	key := fmt.Sprintf("%s|%s|%d|%s", strings.ToLower(data.Request.Requester),
		data.Request.MediaType, data.Request.TMDBID, outcome)
	u.mu.Lock()
	defer u.mu.Unlock()
	once := fmt.Sprintf("%d|%s", data.Request.ID, outcome)
	if _, said := u.said.Get(once); said {
		return
	}
	u.said.Put(once, true)
	update, ok := u.pending[key]
	if !ok {
		update = &requestUpdate{outcome: outcome, request: data.Request}
		u.pending[key] = update
		time.AfterFunc(u.settle, func() { u.flush(key) })
	}
	update.seasons = append(update.seasons, data.Request.Seasons...)
}

func (u *requestUpdateWatch) flush(key string) {
	u.mu.Lock()
	update := u.pending[key]
	delete(u.pending, key)
	u.mu.Unlock()
	if update == nil {
		return
	}
	slices.Sort(update.seasons)
	update.seasons = slices.Compact(update.seasons)

	subscribers, err := push.Subscribers(database.DB, push.KindRequestUpdate)
	if err != nil {
		log.Printf("push: %v", err)
		return
	}
	for _, target := range subscribers {
		// Par le nom, comme le flux : requesterId est le numéro du compte chez
		// MediaHub, pas ici.
		user, err := LoadUser(target.UserID)
		if err != nil || !strings.EqualFold(user.Username, update.request.Requester) ||
			!user.Permissions.Has(models.PermRequestMedia) {
			continue
		}
		u.send(target, requestUpdateMessage(target.Language, *update))
	}
}

func requestUpdateMessage(lang string, update requestUpdate) push.Message {
	request := update.request
	body := requestedTitle(lang, request.Title, request.MediaType, update.seasons)
	var title string
	switch update.outcome {
	case outcomeAvailable:
		title = i18n.T(lang, "Votre demande est disponible")
	case outcomeDeclined:
		title = i18n.T(lang, "Votre demande est refusée")
		if request.Note != nil && strings.TrimSpace(*request.Note) != "" {
			body += "\n" + shortened(strings.TrimSpace(*request.Note), maxPushNote)
		}
	default:
		title = i18n.T(lang, "Votre demande est acceptée")
	}
	return push.Message{
		Kind:       push.KindRequestUpdate,
		Title:      title,
		Body:       body,
		MediaType:  request.MediaType,
		TMDBID:     request.TMDBID,
		PosterPath: request.PosterPath,
	}
}

func shortened(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return strings.TrimSpace(string(runes[:limit])) + "…"
}
