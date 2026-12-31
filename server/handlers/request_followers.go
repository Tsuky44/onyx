package handlers

import (
	"context"
	"errors"
	"log"
	"net/http"
	"slices"
	"strings"
	"time"

	"project-player/server/mediahub"
	"project-player/server/notify"
)

// Les administrateurs qui suivent les demandes des autres comme les leurs (ADR
// 2026-12-30-fytroz-un-administrateur-suit-les-demandes-des-autres). Leur groupe le
// décide, par notify.RequestsFollowed ; les étapes annoncées sont celles qu'il
// reçoit pour ses propres demandes.

// requestFollowers rend les comptes qui suivent les demandes de tous.
func requestFollowers() ([]int, error) {
	users, err := accountsFor(notify.RequestsFollowed)
	if err != nil {
		return nil, err
	}
	var out []int
	for _, user := range users {
		follows, err := notices.Receives(user.ID, notify.RequestsFollowed)
		if err != nil {
			return nil, err
		}
		if follows {
			out = append(out, user.ID)
		}
	}
	return out, nil
}

func followsRequests(userID int) (bool, error) {
	followers, err := requestFollowers()
	return slices.Contains(followers, userID), err
}

// stirRequests relève sans attendre les demandes de ce compte, et ceux qui les
// suivent.
func stirRequests(users ...int) {
	followers, err := requestFollowers()
	if err != nil {
		log.Printf("requests: %v", err)
	}
	users = append(slices.Clone(users), followers...)
	slices.Sort(users)
	for _, userID := range slices.Compact(users) {
		requestTrack.stir(userID)
	}
}

// lotsToFollow lit les demandes que ce compte suit : les siennes, ou celles de
// tous. Un seul lot par titre, qui n'a qu'une notification.
func lotsToFollow(ctx context.Context, hub mediahub.Client, account mediahub.Account) ([]mediahub.Lot, error) {
	everyone, err := followsRequests(account.ID)
	if err != nil {
		return nil, err
	}
	if !everyone {
		if err := notices.DropFollowed(account.ID); err != nil {
			return nil, err
		}
		return ownLots(ctx, hub, account)
	}
	lots, err := hub.Requests(ctx, account, mediahub.ScopeAll)
	var refused *mediahub.StatusError
	if errors.Is(err, mediahub.ErrUnsupported) ||
		(errors.As(err, &refused) && refused.Status < http.StatusInternalServerError && refused.Status != http.StatusTooManyRequests) {
		// Un compagnon qui ne montre pas tout à ce compte lui montre au moins les siennes.
		return hub.Requests(ctx, account, mediahub.ScopeMine)
	}
	if err != nil {
		return nil, err
	}
	return onePerTitle(lots, account)
}

// ownLots lit les demandes de ce compte. Un compagnon où il est administrateur
// peut y mêler celles des autres : un lot au nom d'un autre compte d'ici n'est pas
// le sien. Un nom que personne ne porte est le sien, sous son nom de là-bas.
func ownLots(ctx context.Context, hub mediahub.Client, account mediahub.Account) ([]mediahub.Lot, error) {
	lots, err := hub.Requests(ctx, account, mediahub.ScopeMine)
	if err != nil {
		return nil, err
	}
	var own []mediahub.Lot
	for _, lot := range lots {
		if byAnother(lot, account) {
			others, err := accountsNamed(lot.Requester)
			if err != nil {
				return nil, err
			}
			if len(others) > 0 {
				continue
			}
			lot.Requester = account.Username
		}
		own = append(own, lot)
	}
	return own, nil
}

// onePerTitle garde un lot par titre : à deux comptes qui demandent le même, la
// notification sauterait de l'un à l'autre à chaque relevé.
func onePerTitle(lots []mediahub.Lot, account mediahub.Account) ([]mediahub.Lot, error) {
	kept := map[string]int{}
	rank := map[string]int{}
	var out []mediahub.Lot
	for _, lot := range lots {
		thread := titleOfLot(lot).Thread()
		last, _, open, err := notices.Last(account.ID, thread)
		if err != nil {
			return nil, err
		}
		score := 0
		if lot.InFlight() {
			score++
		}
		if !byAnother(lot, account) {
			score += 2
		}
		if open && !notify.Ended(last.Kind) && overlaps(last.RequestIDs, lot.RequestIDs) {
			score += 4
		}
		at, seen := kept[thread]
		switch {
		case !seen:
			kept[thread], rank[thread] = len(out), score
			out = append(out, lot)
		case score > rank[thread]:
			out[at], rank[thread] = lot, score
		}
	}
	return out, nil
}

// byAnother dit si la demande est celle d'un autre compte.
func byAnother(lot mediahub.Lot, account mediahub.Account) bool {
	return lot.Requester != "" && !strings.EqualFold(lot.Requester, account.Username)
}

// adopt ouvre, sans rien annoncer, le fil d'une demande d'un autre compte :
// « Nouvelle demande » l'a déjà dite. Rend faux pour une demande ancienne que
// rien ne fait avancer.
func adopt(userID int, lot mediahub.Lot, title notify.Title, now time.Time) (notify.Notice, bool) {
	kind, ok := stageOf(lot)
	if !lot.InFlight() || (!justRequested(lot, now) && (!ok || !downloads(kind))) {
		return notify.Notice{}, false
	}
	at := now
	if asked, err := time.Parse(time.RFC3339, lot.RequestedAt); err == nil {
		at = asked
	}
	first := notify.Request(notify.RequestSent, title, notify.RequestDetail{}, nil, at)
	first.UserID, first.RequestIDs, first.Unsaid = userID, lot.RequestIDs, true
	notices.Post(first)
	return first, true
}
