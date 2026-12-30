package handlers

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/http"
	"slices"
	"time"

	"project-player/server/database"
	"project-player/server/mediahub"
	"project-player/server/notify"
	"project-player/server/ttlcache"
)

// La cadence du suivi des demandes (request_track.go).
//
// Une minute pour tous faisait attendre d'autant la première notification, et
// un petit film était déjà arrivé (2026-12-30). Chaque compte a donc la sienne :
// serrée tant que quelque chose bouge, lente le reste du temps.

const (
	requestTrackInterval = time.Minute
	// requestSlowInterval : acceptée, en file ou bloquée, la suite
	// peut arriver d'une minute à l'autre mais rien ne bouge à vue d'œil.
	requestSlowInterval = 20 * time.Second
	// requestLiveInterval : sorraa relit un téléchargement suivi toutes les cinq
	// secondes, et MediaHub garde sa réponse trois secondes.
	requestLiveInterval = 4 * time.Second
	// requestNearFor : après une demande ou une décision, la recherche et la
	// prise d'une version tiennent d'ordinaire là-dedans.
	requestNearFor = 5 * time.Minute
)

type requestTracker struct {
	// stirred reçoit les comptes dont une demande vient de naître ou de bouger.
	stirred chan int

	// Lus et écrits par la seule boucle de run.

	// due est l'heure du prochain relevé de chaque compte.
	due map[int]time.Time
	// near : jusqu'à quand un compte se suit de près, quoi qu'il attende.
	near map[int]time.Time
	// downloads est ce qui a été dit de chaque téléchargement, par compte et fil.
	downloads *ttlcache.Cache[saidDownload]
}

// saidDownload est ce qu'un téléchargement a déjà montré.
type saidDownload struct {
	// percent est le dernier pourcentage parti vers un téléphone.
	percent int
	// cardAt est l'heure du dernier envoi à la carte de l'iPhone.
	cardAt time.Time
	// kind est l'étape mesurée ; from et since, où et quand on l'a trouvée. De
	// quoi prévoir sa fin quand le compagnon n'en dit rien.
	kind  notify.Kind
	from  int
	since time.Time
}

func newRequestTracker() *requestTracker {
	return &requestTracker{
		stirred:   make(chan int, 32),
		due:       map[int]time.Time{},
		near:      map[int]time.Time{},
		downloads: ttlcache.New[saidDownload](time.Hour, 1000),
	}
}

var requestTrack = newRequestTracker()

// stir suit de près ce compte : il vient de demander un titre, ou MediaHub
// d'annoncer que l'une de ses demandes a bougé.
func (t *requestTracker) stir(userID int) {
	select {
	case t.stirred <- userID:
	default:
		// Le relevé est loin derrière ; il passera de toute façon dans la minute.
		log.Printf("requests: suivi en retard, compte %d relu plus tard", userID)
	}
}

func (t *requestTracker) run(ctx context.Context) {
	for {
		timer := time.NewTimer(t.check(ctx, time.Now()))
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		case userID := <-t.stirred:
			timer.Stop()
			// MediaHub écrit une ligne par saison : les laisser toutes arriver.
			select {
			case <-ctx.Done():
				return
			case <-time.After(requestSettle):
			}
			t.approach(userID, time.Now())
		}
	}
}

// approach met au prochain relevé ce compte et ceux qui attendent derrière lui.
func (t *requestTracker) approach(userID int, now time.Time) {
	for {
		t.near[userID] = now.Add(requestNearFor)
		delete(t.due, userID)
		select {
		case userID = <-t.stirred:
		default:
			return
		}
	}
}

// check relève les comptes dont c'est le tour. Rend le temps à attendre avant
// le relevé suivant.
func (t *requestTracker) check(ctx context.Context, now time.Time) time.Duration {
	if err := pushSender.CloseLive(ctx, now); err != nil {
		log.Printf("requests: %v", err)
	}
	if !mediaHubClient(mediaHubHTTPClient).Configured() {
		return requestTrackInterval
	}
	users, err := t.followed(now)
	if err != nil {
		log.Printf("requests: %v", err)
		return requestTrackInterval
	}
	wait := requestTrackInterval
	for _, userID := range users {
		if due, planned := t.due[userID]; !planned || !now.Before(due) {
			pace, err := t.follow(ctx, userID, now)
			var refused *mediahub.StatusError
			switch {
			case ctx.Err() != nil:
				return wait
			case errors.As(err, &refused) && refused.Status < http.StatusInternalServerError:
				// Un compte que le compagnon refuse n'arrête pas le suivi des autres.
				log.Printf("requests: %v", err)
				pace = 0
			case err != nil:
				// Le service en panne est annoncé à part (newRequestWatch) ; les
				// autres comptes échoueraient de la même façon.
				log.Printf("requests: %v", err)
				return requestSlowInterval
			}
			switch {
			case pace == 0:
				// Plus rien à suivre : le compte ne se regarde plus de près.
				delete(t.near, userID)
				pace = requestTrackInterval
			case now.Before(t.near[userID]):
				pace = requestLiveInterval
			}
			t.due[userID] = now.Add(pace)
		}
		wait = min(wait, t.due[userID].Sub(now))
	}
	return wait
}

// followed rend les comptes à suivre : ceux dont une demande est en route, et
// ceux qui viennent d'en faire une. Oublie les autres.
func (t *requestTracker) followed(now time.Time) ([]int, error) {
	users, err := openRequestUsers()
	if err != nil {
		return nil, err
	}
	// Ceux qui suivent les demandes des autres : une nouvelle peut naître sans que
	// rien ne les prévienne.
	followers, err := requestFollowers()
	if err != nil {
		return nil, err
	}
	users = append(users, followers...)
	for userID, until := range t.near {
		if now.Before(until) {
			users = append(users, userID)
		} else {
			delete(t.near, userID)
		}
	}
	slices.Sort(users)
	users = slices.Compact(users)
	for userID := range t.due {
		if !slices.Contains(users, userID) {
			delete(t.due, userID)
		}
	}
	return users, nil
}

// openRequestUsers rend les comptes dont une notification de demande est encore
// ouverte.
func openRequestUsers() ([]int, error) {
	rows, err := database.DB.Query(`SELECT DISTINCT user_id FROM notification_inbox
		WHERE thread LIKE 'request:%' AND kind NOT IN (?, ?)`, notify.RequestReady, notify.RequestDeclined)
	if err != nil {
		return nil, fmt.Errorf("list open requests: %w", err)
	}
	defer rows.Close()
	var users []int
	for rows.Next() {
		var userID int
		if err := rows.Scan(&userID); err != nil {
			return nil, fmt.Errorf("scan open request: %w", err)
		}
		users = append(users, userID)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list open requests: %w", err)
	}
	return users, nil
}

// requestPace dit dans combien de temps relire une demande arrivée à cette
// étape, 0 quand elle est finie.
func requestPace(kind notify.Kind) time.Duration {
	switch kind {
	case notify.RequestReady, notify.RequestDeclined:
		return 0
	case notify.RequestProgress, notify.RequestImporting:
		return requestLiveInterval
	case notify.RequestApproved, notify.RequestFound, notify.RequestStalled, notify.RequestFailed:
		return requestSlowInterval
	}
	return requestTrackInterval
}

// sooner rend la plus courte des deux attentes ; 0 veut dire aucune.
func sooner(a, b time.Duration) time.Duration {
	if a == 0 || b == 0 {
		return max(a, b)
	}
	return min(a, b)
}
