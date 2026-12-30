package handlers

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"sync"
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
// route, il n'appelle personne. Sa cadence est dans request_pace.go.

const (
	// requestAdoptWindow : au-delà, une demande sans notification est plus
	// ancienne que les notifications elles-mêmes.
	requestAdoptWindow = 10 * time.Minute
	// progressStep et progressStepEvery : la cloche, l'iPhone et un téléphone en
	// veille avancent par paliers. Entre deux, seul un Android allumé suit
	// (notify.Center.Tick).
	progressStep      = 5
	progressStepEvery = 20 * time.Second
)

// requestLines : le relevé et les évènements de MediaHub (push_requests.go)
// écrivent la même notification. Sans lui, un relevé lu juste avant
// « disponible » ramènerait « en cours » juste après, et la barre resterait là.
var requestLines sync.Mutex

// follow met à jour les notifications des demandes d'un compte. Rend dans
// combien de temps les relire, 0 quand plus rien n'est en route.
func (t *requestTracker) follow(ctx context.Context, userID int, now time.Time) (time.Duration, error) {
	account, err := mediaHubAccount(userID)
	if err != nil {
		return 0, err
	}
	hub := mediaHubClient(mediaHubHTTPClient)
	if !hub.Configured() {
		return 0, nil
	}
	lots, err := hub.Requests(ctx, account, mediahub.ScopeMine)
	if err != nil {
		return 0, fmt.Errorf("requests of user %d: %w", userID, err)
	}
	var next time.Duration
	for _, lot := range lots {
		title := titleOfLot(lot)
		last, saidAt, open, err := notices.Last(userID, title.Thread())
		if err != nil {
			return next, err
		}
		renewed := open && notify.Ended(last.Kind) && !overlaps(last.RequestIDs, lot.RequestIDs)
		if (!open || renewed) && lot.InFlight() && justRequested(lot, now) {
			title.PosterPath = requestPosters.Wait(title.MediaType, title.TMDBID, title.PosterPath)
			last = notify.Request(notify.RequestSent, title, notify.RequestDetail{}, nil, now)
			last.UserID, last.RequestIDs = userID, lot.RequestIDs
			notices.Post(last)
			open, renewed, saidAt = true, false, now
		}
		if !open || renewed || notify.Ended(last.Kind) {
			continue
		}
		pace, err := t.advance(ctx, hub, account, lot, last, saidAt, now)
		if err != nil {
			return next, err
		}
		next = sooner(next, pace)
	}
	return next, nil
}

// advance compare le lot à sa dernière notification, écrite à saidAt, et en
// écrit une autre quand il a avancé. Rend dans combien de temps le relire.
func (t *requestTracker) advance(ctx context.Context, hub mediahub.Client, account mediahub.Account, lot mediahub.Lot, last notify.Notice, saidAt, now time.Time) (time.Duration, error) {
	kind, ok := stageOf(lot)
	if !ok {
		return requestTrackInterval, nil
	}
	pace := requestPace(kind)
	if kind == notify.RequestProgress && !last.Found() {
		// La version s'annonce d'abord, le pourcentage au relevé suivant. Un
		// groupe qui ne reçoit pas « trouvée » n'a pas à attendre pour elle.
		told, err := notices.Receives(account.ID, notify.RequestFound)
		if err != nil {
			return pace, err
		}
		if told {
			kind = notify.RequestFound
		}
	}
	if kind == last.Kind && kind != notify.RequestProgress {
		return pace, nil
	}
	detail := notify.RequestDetail{}
	switch kind {
	case notify.RequestProgress, notify.RequestStalled, notify.RequestFailed, notify.RequestFound:
		progress, err := hub.Progress(ctx, account, lot.TMDBID, lot.MediaType)
		if err != nil && !errors.Is(err, mediahub.ErrUnsupported) {
			return pace, fmt.Errorf("progress of %s %d: %w", lot.MediaType, lot.TMDBID, err)
		}
		detail = progressDetail(lot, progress, now)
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
	// Lire le compagnon a pris du temps : un évènement a pu passer devant.
	if stale, err := movedOn(last, n); err != nil || stale {
		return pace, err
	}
	if kind == notify.RequestProgress {
		return pace, t.sayProgress(ctx, n, last, detail.ETA, saidAt, now)
	}
	if state, ok := liveState(n, detail.ETA); ok && config.PushEnabled() {
		if err := pushSender.SendLive(ctx, account.ID, n.Thread, state, true); err != nil {
			return pace, err
		}
	}
	return pace, sayNext(last, n, notices.Post)
}

// sayProgress dit un pourcentage : un palier à tout le monde, et entre deux
// paliers à qui sait le suivre.
func (t *requestTracker) sayProgress(ctx context.Context, n, last notify.Notice, eta *time.Time, saidAt, now time.Time) error {
	key := strconv.Itoa(n.UserID) + "|" + n.Thread
	said, _ := t.downloads.Get(key)
	step := true
	if last.Kind == n.Kind && last.Progress != nil {
		gained := *n.Progress - *last.Progress
		step = (gained >= progressStep || gained < 0) && now.Sub(saidAt) >= progressStepEvery
	}
	if state, ok := liveState(n, eta); ok && config.PushEnabled() && (step || now.Sub(said.cardAt) >= progressStepEvery) {
		// L'iPhone fait glisser sa barre seul d'ici là, et Apple freine qui le
		// presse.
		said.cardAt = now
		if err := pushSender.SendLive(ctx, n.UserID, n.Thread, state, step); err != nil {
			return err
		}
		if err := notices.StartCards(ctx, n, state); err != nil {
			return err
		}
	}
	moved := step || said.percent != *n.Progress
	said.percent = *n.Progress
	t.downloads.Put(key, said)
	if !moved {
		return nil
	}
	if !step {
		return sayNext(last, n, notices.Tick)
	}
	// La première annonce sonne ; la suite, comme la reprise après un blocage,
	// met à jour sans bruit.
	n.Quiet = last.Kind == n.Kind || last.Kind == notify.RequestStalled
	return sayNext(last, n, notices.Post)
}

// sayNext annonce n, la suite de last, si personne n'a fait avancer la demande
// entre-temps.
func sayNext(last, n notify.Notice, say func(notify.Notice)) error {
	requestLines.Lock()
	defer requestLines.Unlock()
	if stale, err := movedOn(last, n); err != nil || stale {
		return err
	}
	say(n)
	return nil
}

// movedOn dit si la notification que n doit remplacer n'est plus last.
func movedOn(last, n notify.Notice) (bool, error) {
	current, _, open, err := notices.Last(n.UserID, n.Thread)
	if err != nil {
		return false, err
	}
	return !open || current.Kind != last.Kind || !slices.Equal(current.RequestIDs, last.RequestIDs), nil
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
