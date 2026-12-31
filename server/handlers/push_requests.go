package handlers

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"

	"project-player/server/mediahub"
	"project-player/server/notify"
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

// serviceDownAfter laisse passer un redémarrage du compagnon.
const serviceDownAfter = 5 * time.Minute

// newRequestWatch relève le flux des demandes pour les administrateurs.
type newRequestWatch struct {
	nudged chan struct{}

	// Lus et écrits par la seule boucle de run.
	companion string
	cursors   map[int]int
	// failingSince est zéro tant que le compagnon répond.
	failingSince time.Time
	downSaid     bool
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
		n.check(ctx, time.Now())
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

// check relève le flux de chaque administrateur. Le premier relevé d'un compte
// pose son curseur sans rien annoncer : ce qui a été demandé serveur éteint,
// l'app le trouve par son propre relevé.
func (n *newRequestWatch) check(ctx context.Context, now time.Time) {
	hub := mediaHubClient(mediaHubHTTPClient)
	// Un autre compagnon a une autre numérotation.
	if companion := string(hub.Service) + " " + hub.BaseURL; companion != n.companion {
		n.companion, n.cursors = companion, map[int]int{}
		n.failingSince, n.downSaid = time.Time{}, false
	}
	if !hub.Configured() {
		return
	}
	admins, err := accountsFor(notify.NewRequest)
	if err != nil {
		log.Printf("push: %v", err)
		return
	}
	known := map[int]bool{}
	for _, admin := range admins {
		known[admin.ID] = true
	}
	for userID := range n.cursors {
		if !known[userID] {
			delete(n.cursors, userID)
		}
	}
	fresh := false
	defer func() {
		if fresh {
			stirRequests()
		}
	}()
	for _, admin := range admins {
		var after *int
		if cursor, ok := n.cursors[admin.ID]; ok {
			after = &cursor
		}
		feed, err := hub.Feed(ctx, mediahub.Account{ID: admin.ID, Username: admin.Username}, after)
		if err != nil {
			if ctx.Err() == nil {
				n.failed(err, now)
			}
			continue
		}
		n.recovered(now)
		n.cursors[admin.ID] = feed.Cursor
		if after == nil {
			continue
		}
		for _, entry := range feed.Requests {
			notice := notify.ForAdmin(entry.Requester, notify.Title{
				Name: entry.Title, MediaType: entry.MediaType, TMDBID: entry.TMDBID,
				PosterPath: requestPosters.Wait(entry.MediaType, entry.TMDBID, entry.PosterPath), Seasons: entry.Seasons,
			}, entry.ID, entry.RequestIDs, entry.Pending)
			notice.UserID = admin.ID
			notices.Post(notice)
			fresh = true
		}
	}
}

// failed retient le début d'une panne, et l'annonce quand elle dure. Un refus
// (compte sans droit chez le compagnon) n'est pas une panne : il répond.
func (n *newRequestWatch) failed(err error, now time.Time) {
	var refused *mediahub.StatusError
	if errors.As(err, &refused) && refused.Status < http.StatusInternalServerError {
		return
	}
	if n.failingSince.IsZero() {
		// Une ligne au début de la panne, pas une par minute.
		log.Printf("push: flux des demandes illisible: %v", err)
		n.failingSince = now
	}
	if !n.downSaid && now.Sub(n.failingSince) >= serviceDownAfter {
		n.downSaid = true
		postToAll(notify.Down(companionName(), n.failingSince), 0)
	}
}

func (n *newRequestWatch) recovered(now time.Time) {
	if n.downSaid {
		postToAll(notify.Up(companionName(), n.failingSince, now), 0)
	}
	n.failingSince, n.downSaid = time.Time{}, false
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
	// ids : les lignes du compagnon qui ont changé, une par saison.
	ids []int
}

// requestUpdateWatch annonce au demandeur le sort de sa demande.
type requestUpdateWatch struct {
	settle time.Duration

	mu      sync.Mutex
	pending map[string]*requestUpdate
	// said : une demande dont le statut retombe puis remonte (disponibilité
	// relue pendant un remplacement de fichier) n'est pas annoncée deux fois.
	// Par demande et non par titre : une nouvelle demande du même titre, elle,
	// a droit à sa réponse.
	said *ttlcache.Cache[bool]
}

func newRequestUpdateWatch(settle time.Duration) *requestUpdateWatch {
	return &requestUpdateWatch{
		settle:  settle,
		pending: map[string]*requestUpdate{},
		said:    ttlcache.New[bool](12*time.Hour, 1000),
	}
}

var requestUpdatePush = newRequestUpdateWatch(requestSettle)

// observe reçoit un changement de statut annoncé par MediaHub.
func (u *requestUpdateWatch) observe(data mediahub.RequestEventData) {
	outcome := requestOutcomeOf(data.PreviousStatus, data.Request.Status)
	if outcome == outcomeNone || data.Request.Requester == "" {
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
	update.ids = append(update.ids, data.Request.ID)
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

	users, err := accountsNamed(update.request.Requester)
	if err != nil {
		log.Printf("push: %v", err)
		return
	}
	for _, userID := range users {
		if err := update.tell(userID, "", time.Now()); err != nil {
			log.Printf("push: %v", err)
		}
	}
	followers, err := requestFollowers()
	if err != nil {
		log.Printf("push: %v", err)
	}
	for _, userID := range followers {
		if slices.Contains(users, userID) {
			continue
		}
		if err := update.tell(userID, update.request.Requester, time.Now()); err != nil {
			log.Printf("push: %v", err)
		}
	}
}

var outcomeKinds = map[requestOutcome]notify.Kind{
	outcomeApproved:  notify.RequestApproved,
	outcomeDeclined:  notify.RequestDeclined,
	outcomeAvailable: notify.RequestReady,
}

// tell écrit la suite de la notification de cette demande. requester : qui l'a
// faite, pour un administrateur qui la suit.
func (u requestUpdate) tell(userID int, requester string, now time.Time) error {
	request := u.request
	title := notify.Title{Name: request.Title, MediaType: request.MediaType, TMDBID: request.TMDBID, Seasons: u.seasons, Requester: requester}
	last, _, _, err := notices.Last(userID, title.Thread())
	if err != nil {
		return err
	}
	// L'évènement de MediaHub peut venir sans affiche : « disponible » perdrait
	// celle que les étapes d'avant montraient. Avant requestLines : l'affiche peut
	// se faire attendre.
	title.PosterPath = requestPosters.Wait(title.MediaType, title.TMDBID, request.PosterPath, last.PosterPath)
	title.BackdropPath = requestPosters.WaitBackdrop(title.MediaType, title.TMDBID, last.BackdropPath)
	return u.say(userID, title, now)
}

// say annonce l'issue, sauf si le relevé (request_track.go) l'a vue le premier.
func (u requestUpdate) say(userID int, title notify.Title, now time.Time) error {
	requestLines.Lock()
	defer requestLines.Unlock()
	kind := outcomeKinds[u.outcome]
	last, _, open, err := notices.Last(userID, title.Thread())
	if err != nil {
		return err
	}
	same := open && overlaps(last.RequestIDs, u.ids)
	if same && (last.Kind == kind || last.SearchesAgain(kind)) {
		return nil
	}
	if open && !same && title.Requester != "" && last.Requester == "" && !notify.Ended(last.Kind) {
		// Il a demandé le même titre : son fil reste celui de sa demande.
		return nil
	}
	var before []notify.Step
	// Une demande close puis refaite recommence son parcours.
	if open && (same || !notify.Ended(last.Kind)) {
		before = last.Steps
	}
	detail := notify.RequestDetail{}
	if u.outcome == outcomeDeclined && u.request.Note != nil {
		detail.Reason = notify.Raw(shortened(strings.TrimSpace(*u.request.Note), maxPushNote))
	}
	notice := notify.Request(kind, title, detail, before, now)
	notice.UserID, notice.RequestIDs, notice.WaitTold = userID, u.ids, same && last.WaitTold
	// La carte d'abord : le téléphone qui la montre n'a pas à recevoir en plus la
	// notification. Injoignable, elle ne prive personne de l'annonce.
	err = followLive(context.Background(), &notice, outlook{}, true, now)
	notices.Post(notice)
	return err
}

func shortened(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return strings.TrimSpace(string(runes[:limit])) + "…"
}

// companionName nomme le service de demandes réglé.
func companionName() string {
	switch mediaHubClient(mediaHubHTTPClient).Service {
	case mediahub.ServiceOverseerr:
		return "Overseerr"
	case mediahub.ServiceJellyseerr:
		return "Jellyseerr"
	}
	return "MediaHub"
}
