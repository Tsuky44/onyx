package handlers

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"

	"project-player/server/calendar"
	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/mediahub"
	"project-player/server/notify"
)

// Le suivi d'une demande, de l'envoi à « prête ».
//
// Les évènements de MediaHub disent les décisions (push_requests.go) ; ce
// relevé dit le reste : trouvée, pourcentage, blocage, rangement. Il ne
// regarde que les demandes dont une notification est ouverte : sans demande en
// route, il n'appelle personne.

const (
	requestTrackInterval = time.Minute
	// requestLiveInterval : pendant un téléchargement, la minute ferait avancer
	// la Dynamic Island par à-coups.
	requestLiveInterval = 20 * time.Second
	// requestAdoptWindow : au-delà, une demande sans notification est plus
	// ancienne que les notifications elles-mêmes.
	requestAdoptWindow = 10 * time.Minute
	// progressStep : la cloche et le téléphone avancent par paliers.
	progressStep = 5
)

type requestTracker struct {
	// adopting reçoit les comptes qui viennent de demander quelque chose.
	adopting chan int
}

var requestTrack = &requestTracker{adopting: make(chan int, 32)}

// adopt ouvre la notification de la demande que ce compte vient de faire.
func (t *requestTracker) adopt(userID int) {
	select {
	case t.adopting <- userID:
	default:
		// Le relevé est loin derrière ; les évènements ouvriront le fil.
		log.Printf("requests: suivi en retard, demande du compte %d non suivie", userID)
	}
}

func (t *requestTracker) run(ctx context.Context) {
	for {
		interval := requestTrackInterval
		busy, err := t.check(ctx, time.Now())
		if err != nil && ctx.Err() == nil {
			log.Printf("requests: %v", err)
		}
		if busy {
			interval = requestLiveInterval
		}
		timer := time.NewTimer(interval)
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		case userID := <-t.adopting:
			timer.Stop()
			// MediaHub écrit une ligne par saison : les laisser toutes arriver.
			select {
			case <-ctx.Done():
				return
			case <-time.After(requestSettle):
			}
			if _, err := t.follow(ctx, userID, time.Now()); err != nil {
				log.Printf("requests: %v", err)
			}
		}
	}
}

// check relève les comptes qui ont une demande en route. Rend vrai quand un
// téléchargement est en cours.
func (t *requestTracker) check(ctx context.Context, now time.Time) (bool, error) {
	if !mediaHubClient(mediaHubHTTPClient).Configured() {
		return false, nil
	}
	rows, err := database.DB.Query(`SELECT DISTINCT user_id FROM notification_inbox
		WHERE thread LIKE 'request:%' AND kind NOT IN (?, ?)`, notify.RequestReady, notify.RequestDeclined)
	if err != nil {
		return false, fmt.Errorf("list open requests: %w", err)
	}
	var users []int
	for rows.Next() {
		var userID int
		if err := rows.Scan(&userID); err != nil {
			rows.Close()
			return false, fmt.Errorf("scan open request: %w", err)
		}
		users = append(users, userID)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return false, fmt.Errorf("list open requests: %w", err)
	}
	busy := false
	for _, userID := range users {
		downloading, err := t.follow(ctx, userID, now)
		var refused *mediahub.StatusError
		if errors.As(err, &refused) && refused.Status < http.StatusInternalServerError {
			// Un compte que le compagnon refuse n'arrête pas le suivi des autres.
			log.Printf("requests: %v", err)
			continue
		}
		if err != nil {
			// Le service en panne est annoncé à part (newRequestWatch) ; les
			// autres comptes échoueraient de la même façon.
			return busy, err
		}
		busy = busy || downloading
	}
	return busy, nil
}

// follow met à jour les notifications des demandes d'un compte.
func (t *requestTracker) follow(ctx context.Context, userID int, now time.Time) (bool, error) {
	account, err := mediaHubAccount(userID)
	if err != nil {
		return false, err
	}
	hub := mediaHubClient(mediaHubHTTPClient)
	if !hub.Configured() {
		return false, nil
	}
	lots, err := hub.Requests(ctx, account, mediahub.ScopeMine)
	if err != nil {
		return false, fmt.Errorf("requests of user %d: %w", userID, err)
	}
	downloading := false
	for _, lot := range lots {
		title := titleOfLot(lot)
		last, _, open, err := notices.Last(userID, title.Thread())
		if err != nil {
			return downloading, err
		}
		renewed := open && notify.Ended(last.Kind) && !overlaps(last.RequestIDs, lot.RequestIDs)
		if (!open || renewed) && lot.InFlight() && justRequested(lot, now) {
			title.PosterPath = requestPosters.Wait(title.MediaType, title.TMDBID, title.PosterPath)
			last = notify.Request(notify.RequestSent, title, notify.RequestDetail{}, nil, now)
			last.UserID, last.RequestIDs = userID, lot.RequestIDs
			notices.Post(last)
			open, renewed = true, false
		}
		if !open || renewed || notify.Ended(last.Kind) {
			continue
		}
		busy, err := t.advance(ctx, hub, account, lot, last, now)
		if err != nil {
			return downloading, err
		}
		downloading = downloading || busy
	}
	return downloading, nil
}

// advance compare le lot à sa dernière notification, et en écrit une autre
// quand il a avancé.
func (t *requestTracker) advance(ctx context.Context, hub mediahub.Client, account mediahub.Account, lot mediahub.Lot, last notify.Notice, now time.Time) (bool, error) {
	kind, ok := stageOf(lot)
	if !ok {
		return false, nil
	}
	// Un téléchargement dont personne n'a encore vu la version : elle s'annonce
	// d'abord, le pourcentage au relevé suivant.
	if kind == notify.RequestProgress && !last.Found() {
		kind = notify.RequestFound
	}
	detail := notify.RequestDetail{}
	moving := kind == notify.RequestProgress || kind == notify.RequestStalled || kind == notify.RequestFailed || kind == notify.RequestFound
	if moving {
		progress, err := hub.Progress(ctx, account, lot.TMDBID, lot.MediaType)
		if err != nil && !errors.Is(err, mediahub.ErrUnsupported) {
			return false, fmt.Errorf("progress of %s %d: %w", lot.MediaType, lot.TMDBID, err)
		}
		detail = progressDetail(lot, progress, now)
	}
	if kind == last.Kind && kind != notify.RequestProgress {
		return moving, nil
	}
	switch kind {
	case notify.RequestDeclined:
		if lot.Note != nil {
			detail.Reason = notify.Raw(shortened(strings.TrimSpace(*lot.Note), maxPushNote))
		}
	case notify.RequestWaiting, notify.RequestNotFound:
		detail = waitingDetail(lot, now)
	}
	title := titleOfLot(lot)
	title.PosterPath = requestPosters.Wait(title.MediaType, title.TMDBID, title.PosterPath, last.PosterPath)
	n := notify.Request(kind, title, detail, last.Steps, now)
	n.UserID, n.RequestIDs = account.ID, lot.RequestIDs
	samePace := kind == notify.RequestProgress && last.Kind == kind && last.Progress != nil && n.Progress != nil &&
		*n.Progress-*last.Progress < progressStep && *n.Progress >= *last.Progress
	if state, ok := liveState(n, detail.ETA); ok && config.PushEnabled() {
		if err := pushSender.SendLive(ctx, account.ID, n.Thread, state, !samePace); err != nil {
			return moving, err
		}
		if kind == notify.RequestProgress {
			if err := notices.StartCards(ctx, n, state); err != nil {
				return moving, err
			}
		}
	}
	if kind == notify.RequestProgress {
		if samePace {
			return true, nil
		}
		// La première annonce sonne ; la suite, comme la reprise après un
		// blocage, met à jour sans bruit.
		n.Quiet = last.Kind == kind || last.Kind == notify.RequestStalled
	}
	notices.Post(n)
	return moving, nil
}

// stageOf traduit l'état d'un lot. Rend faux quand il n'apprend rien : une
// demande qui attend une décision a déjà été annoncée « envoyée ».
func stageOf(lot mediahub.Lot) (notify.Kind, bool) {
	switch lot.Status {
	case "available":
		return notify.RequestReady, true
	case "declined":
		return notify.RequestDeclined, true
	case "pending":
		return "", false
	}
	if transfer := lot.Transfer; transfer != nil {
		switch {
		case transfer.State == "failed":
			return notify.RequestFailed, true
		case transfer.State == "stuck":
			return notify.RequestStalled, true
		case transfer.Step == "import":
			return notify.RequestImporting, true
		case transfer.State == "waiting":
			return notify.RequestFound, true
		}
		return notify.RequestProgress, true
	}
	switch {
	case lot.Progress != nil:
		return notify.RequestProgress, true
	case lot.Status == "partial":
		return notify.RequestPartial, true
	case lot.Waiting != nil && lot.AwaitingRelease:
		return notify.RequestWaiting, true
	case lot.Waiting != nil && lot.Waiting.NextAttemptAt != "":
		return notify.RequestNotFound, true
	}
	return notify.RequestApproved, true
}

func progressDetail(lot mediahub.Lot, progress mediahub.Progress, now time.Time) notify.RequestDetail {
	detail := notify.RequestDetail{}
	if lot.Transfer != nil {
		detail.Progress = int(lot.Transfer.Progress)
	} else if lot.Progress != nil {
		detail.Progress = int(*lot.Progress)
	}
	longest := 0
	for _, transfer := range progress.Transfers {
		detail.Size += transfer.Download.Size
		detail.SizeLeft += transfer.Download.SizeLeft
		detail.Speed += transfer.Download.Speed
		if detail.Release == "" {
			detail.Release = transfer.ReleaseName
		}
		if transfer.Download.ETASeconds != nil {
			longest = max(longest, *transfer.Download.ETASeconds)
		}
		if transfer.Message != nil && (transfer.State == "failed" || transfer.State == "stuck") {
			detail.Reason = notify.Raw(shortened(strings.TrimSpace(*transfer.Message), maxPushNote))
		}
	}
	if longest > 0 {
		eta := now.Add(time.Duration(longest) * time.Second)
		detail.ETA = &eta
	}
	return detail
}

// waitingDetail reprend la raison que « Mes demandes » affiche, dans chaque
// langue de l'app.
func waitingDetail(lot mediahub.Lot, now time.Time) notify.RequestDetail {
	detail := notify.RequestDetail{}
	if lot.Waiting == nil {
		return detail
	}
	if next, err := time.Parse(time.RFC3339, lot.Waiting.NextAttemptAt); err == nil {
		detail.NextTry = &next
	}
	interests := []calendar.Interest{waitingInterest(lot.MediaType, lot.TMDBID)}
	spoken := map[string]string{}
	for _, lang := range i18n.Languages() {
		shows, movies := calendarSchedules(interests, mediaLanguage{code: lang}, now, waitingFactsBudget)
		cause, _ := waitingCause(lang, lot.MediaType, lot.TMDBID, lot.Seasons, lot.Waiting.ReleaseDate, shows, movies, now)
		if cause == "" && lang == i18n.Default {
			// MediaHub écrit en français : sa phrase ne vaut que pour cette langue.
			cause = lot.Waiting.Message
		}
		if cause != "" {
			spoken[lang] = cause
		}
	}
	detail.Reason = notify.Text{Spoken: spoken}
	return detail
}

func titleOfLot(lot mediahub.Lot) notify.Title {
	return notify.Title{Name: lot.Title, MediaType: lot.MediaType, TMDBID: lot.TMDBID, PosterPath: lot.PosterPath, Seasons: lot.Seasons}
}

func justRequested(lot mediahub.Lot, now time.Time) bool {
	at, err := time.Parse(time.RFC3339, lot.RequestedAt)
	return err == nil && now.Sub(at) < requestAdoptWindow
}

func overlaps(a, b []int) bool {
	return slices.ContainsFunc(a, func(id int) bool { return slices.Contains(b, id) })
}

// accountsNamed rend les comptes de ce nom. Par le nom, comme le flux :
// requesterId est le numéro du compte chez MediaHub, pas ici.
func accountsNamed(username string) ([]int, error) {
	rows, err := database.DB.Query(`SELECT id FROM users WHERE LOWER(username) = LOWER(?)`, username)
	if err != nil {
		return nil, fmt.Errorf("find account %s: %w", strconv.Quote(username), err)
	}
	defer rows.Close()
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan account: %w", err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}
