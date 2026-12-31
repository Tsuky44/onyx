package push

import (
	"cmp"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"slices"
	"time"

	"project-player/server/webpush"
)

// La carte commune de l'iPhone : une seule activité en direct par compte, qui
// montre toutes les demandes en route (ADR
// 2026-12-30-fytroz-une-seule-carte-en-direct-pour-toutes-les-demandes).
//
// iOS n'affiche qu'une activité par app dans la Dynamic Island. Une par
// demande, elles se cachaient l'une l'autre.

// Downloads est le fil de la carte commune, dans push_live_activities et
// push_live_starts. Une app d'avant y met celui de sa demande.
const Downloads = "downloads"

const (
	// maxLiveItems : ce qui tient sur l'écran verrouillé, et dans les 4 Ko
	// d'Apple.
	maxLiveItems = 4
	// liveFarewell est le temps que « Disponible » reste dans la Dynamic Island :
	// finir l'activité l'en retire aussitôt.
	liveFarewell = 25 * time.Second
	// liveInsist : une fin qui ne part pas se retente pendant ce temps.
	liveInsist = 10 * time.Minute
	// claimPatience est le temps laissé au téléphone pour dire où envoyer la
	// suite d'une carte que le serveur vient de lancer.
	claimPatience = 2 * time.Minute
)

// LiveItem est une demande de la carte, en clair : des nombres, et un code que
// seul le téléphone relie à un titre.
type LiveItem struct {
	ID       string `json:"id"`
	Progress int    `json:"progress"`
	Step     string `json:"step"`
	ETA      *int64 `json:"eta"`
	// Card est son titre, chiffré (sealTitle).
	Card string `json:"card,omitempty"`
	// done est l'heure où elle a fini.
	done *int64
	// cards est ce qu'on en écrit, par langue.
	cards map[string]LiveCard
}

// LiveNews est l'étape d'une demande, à montrer sur les cartes d'un compte.
type LiveNews struct {
	Thread string
	State  LiveState
	// Cards : la même demande dans chaque langue du serveur.
	Cards map[string]LiveCard
	// Rings : la fin fait sonner le téléphone, à la place de la notification.
	Rings bool
	// Urgent : voir SendLive.
	Urgent bool
}

func over(step string) bool { return step == "ready" || step == "failed" }

// liveID nomme une demande pour ce téléphone. Il le calcule de son côté, avec la
// clé qu'il a donnée (LiveShelf.swift) : le fil dit quel film est demandé, et ni
// le relais ni Apple n'ont à le lire.
func liveID(auth, thread string) string {
	code := hmac.New(sha256.New, []byte(auth))
	code.Write([]byte("live:" + thread))
	return base64.RawURLEncoding.EncodeToString(code.Sum(nil)[:9])
}

// boardOf réunit les demandes d'un compte. ID y est encore le fil.
func boardOf(items []LiveItem) LiveState {
	if len(items) == 0 {
		return LiveState{Event: "end", Step: "none"}
	}
	// Ce qui avance d'abord, puis ce qui vient de finir.
	slices.SortStableFunc(items, func(a, b LiveItem) int {
		if over(a.Step) != over(b.Step) {
			if over(a.Step) {
				return 1
			}
			return -1
		}
		if a.done != nil && b.done != nil {
			return cmp.Compare(*b.done, *a.done)
		}
		return 0
	})
	board := LiveState{Event: "update", Items: items, Step: items[0].Step}
	total := 0
	for _, item := range items {
		total += item.Progress
		if over(item.Step) {
			if !over(board.Step) || item.Step != "ready" {
				continue
			}
			// Tout est fini : une réussite passe avant un échec.
			board.Step = "ready"
			continue
		}
		if item.Step == "download" {
			board.Step = "download"
		}
		if item.ETA != nil && (board.ETA == nil || *item.ETA > *board.ETA) {
			board.ETA = item.ETA
		}
	}
	board.Progress = total / len(items)
	if len(items) > maxLiveItems {
		board.Items, board.More = items[:maxLiveItems], len(items)-maxLiveItems
	}
	return board
}

// boardFor écrit la carte pour un téléphone, dans sa langue.
func boardFor(items []LiveItem, auth, language string) (LiveState, error) {
	board := boardOf(slices.Clone(items))
	named := make([]LiveItem, len(board.Items))
	for i, item := range board.Items {
		if card, ok := item.cards[language]; ok {
			var err error
			if item.Card, err = sealTitle(auth, card, len(items) == 1); err != nil {
				return board, err
			}
		}
		item.ID = liveID(auth, item.ID)
		named[i] = item
	}
	board.Items = named
	return board, nil
}

func (s *Sender) liveItems(userID int) ([]LiveItem, error) {
	rows, err := s.db().Query(`SELECT thread, progress, step, eta, done_at, cards FROM push_live_items
		WHERE user_id = ? ORDER BY created_at, thread`, userID)
	if err != nil {
		return nil, fmt.Errorf("push: live items of user %d: %w", userID, err)
	}
	defer rows.Close()
	var items []LiveItem
	for rows.Next() {
		var item LiveItem
		var cards []byte
		if err := rows.Scan(&item.ID, &item.Progress, &item.Step, &item.ETA, &item.done, &cards); err != nil {
			return nil, fmt.Errorf("push: scan live item: %w", err)
		}
		if err := json.Unmarshal(cards, &item.cards); err != nil {
			return nil, fmt.Errorf("push: read live item: %w", err)
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

// FollowLive note où en est une demande et le montre sur les cartes du compte.
//
// Rend les sessions dont le téléphone vient de le recevoir : celles-là n'ont pas
// besoin d'une notification en plus.
func (s *Sender) FollowLive(ctx context.Context, userID int, news LiveNews, now time.Time) (map[string]bool, error) {
	state := news.State
	// Les cartes d'une app d'avant, une par demande.
	if err := s.SendLive(ctx, userID, news.Thread, state, news.Urgent); err != nil {
		return nil, err
	}
	cards, err := json.Marshal(news.Cards)
	if err != nil {
		return nil, fmt.Errorf("push: encode live item: %w", err)
	}
	var done *int64
	at := now.Unix()
	if over(state.Step) {
		done = &at
	}
	if _, err := s.db().Exec(`DELETE FROM push_live_items WHERE updated_at < ?`, now.Add(-liveLife).Unix()); err != nil {
		return nil, fmt.Errorf("push: old live items: %w", err)
	}
	if _, err := s.db().Exec(`INSERT INTO push_live_items
		(user_id, thread, progress, step, eta, cards, done_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT (user_id, thread) DO UPDATE SET progress = excluded.progress, step = excluded.step, eta = excluded.eta,
			cards = excluded.cards, done_at = excluded.done_at, updated_at = excluded.updated_at`,
		userID, news.Thread, state.Progress, state.Step, state.ETA, cards, done, at, at); err != nil {
		return nil, fmt.Errorf("push: note live item: %w", err)
	}
	alert := ""
	if news.Rings && over(state.Step) {
		alert = state.Step
	}
	shown, _, err := s.sendBoard(ctx, userID, "update", alert, news.Urgent)
	return shown, err
}

// CatchUpLive remet à jour les cartes d'un compte. À appeler quand un téléphone
// donne l'adresse de la sienne : l'étape a pu changer depuis qu'elle est née.
func (s *Sender) CatchUpLive(ctx context.Context, userID int) error {
	items, err := s.liveItems(userID)
	if err != nil || len(items) == 0 {
		return err
	}
	_, _, err = s.sendBoard(ctx, userID, "update", "", true)
	return err
}

// KeepLive retire de la carte ce qui ne se télécharge plus sans avoir fini : une
// demande annulée, ou qui repart de zéro.
func (s *Sender) KeepLive(ctx context.Context, userID int, downloading []string) error {
	items, err := s.liveItems(userID)
	if err != nil {
		return err
	}
	left := len(items)
	for _, item := range items {
		if over(item.Step) || slices.Contains(downloading, item.ID) {
			continue
		}
		if _, err := s.db().Exec(`DELETE FROM push_live_items WHERE user_id = ? AND thread = ?`, userID, item.ID); err != nil {
			return fmt.Errorf("push: drop live item: %w", err)
		}
		left--
	}
	if left == len(items) {
		return nil
	}
	if left == 0 {
		_, _, err = s.sendBoard(ctx, userID, "end", "", true)
		return errors.Join(err, s.forgetBoard(userID))
	}
	_, _, err = s.sendBoard(ctx, userID, "update", "", true)
	return err
}

// CloseLive range les cartes dont toutes les demandes sont finies. À appeler
// souvent : l'état est dans la base, un redémarrage ne laisse pas de carte
// allumée.
func (s *Sender) CloseLive(ctx context.Context, now time.Time) error {
	rows, err := s.db().Query(`SELECT user_id, MAX(done_at) FROM push_live_items GROUP BY user_id
		HAVING COUNT(*) = COUNT(done_at) AND MAX(done_at) <= ?`, now.Add(-liveFarewell).Unix())
	if err != nil {
		return fmt.Errorf("push: finished live cards: %w", err)
	}
	finished := map[int]int64{}
	for rows.Next() {
		var userID int
		var at int64
		if err := rows.Scan(&userID, &at); err != nil {
			rows.Close()
			return fmt.Errorf("push: scan finished live card: %w", err)
		}
		finished[userID] = at
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return fmt.Errorf("push: finished live cards: %w", err)
	}
	for userID, at := range finished {
		_, failed, err := s.sendBoard(ctx, userID, "end", "", true)
		if err != nil {
			return err
		}
		if failed && now.Unix()-at < int64(liveInsist.Seconds()) {
			continue
		}
		if err := s.forgetBoard(userID); err != nil {
			return err
		}
	}
	return nil
}

// forgetBoard : la demande suivante aura droit à sa carte.
func (s *Sender) forgetBoard(userID int) error {
	for _, table := range []string{"push_live_starts", "push_live_activities"} {
		if _, err := s.db().Exec(`DELETE FROM `+table+` WHERE user_id = ? AND thread = ?`, userID, Downloads); err != nil {
			return fmt.Errorf("push: close live card: %w", err)
		}
	}
	if _, err := s.db().Exec(`DELETE FROM push_live_items WHERE user_id = ?`, userID); err != nil {
		return fmt.Errorf("push: close live card: %w", err)
	}
	return nil
}

// CardsOnPhone rend les sessions de ce téléphone qui y ont une carte, lancée par
// le serveur ou par l'app, tant qu'elle suit quelque chose.
func CardsOnPhone(db *sql.DB, phone string) (map[string]bool, error) {
	rows, err := db.Query(`SELECT p.session_token FROM push_subscriptions p WHERE p.phone = ?1 AND (
		EXISTS (SELECT 1 FROM push_live_starts l WHERE l.session_token = p.session_token AND l.thread = ?2)
		OR EXISTS (SELECT 1 FROM push_live_activities a WHERE a.session_token = p.session_token AND a.thread = ?2))`,
		phone, Downloads)
	if err != nil {
		return nil, fmt.Errorf("push: cards of a phone: %w", err)
	}
	defer rows.Close()
	cards := map[string]bool{}
	for rows.Next() {
		var session string
		if err := rows.Scan(&session); err != nil {
			return nil, fmt.Errorf("push: scan card of a phone: %w", err)
		}
		cards[session] = true
	}
	return cards, rows.Err()
}

type liveScreen struct {
	endpoint, session, auth, language string
	paused                            bool
}

func (s *Sender) liveScreens(userID int) ([]liveScreen, error) {
	rows, err := s.db().Query(`SELECT a.endpoint, a.session_token, p.auth, p.language, p.paused FROM push_live_activities a
		JOIN push_subscriptions p ON p.session_token = a.session_token
		WHERE a.user_id = ? AND a.thread = ?`, userID, Downloads)
	if err != nil {
		return nil, fmt.Errorf("push: live cards of user %d: %w", userID, err)
	}
	defer rows.Close()
	var out []liveScreen
	for rows.Next() {
		var screen liveScreen
		if err := rows.Scan(&screen.endpoint, &screen.session, &screen.auth, &screen.language, &screen.paused); err != nil {
			return nil, fmt.Errorf("push: scan live card: %w", err)
		}
		out = append(out, screen)
	}
	return out, rows.Err()
}

// sendBoard rend les sessions servies, et dit si l'une n'a pas répondu.
func (s *Sender) sendBoard(ctx context.Context, userID int, event, alert string, urgent bool) (map[string]bool, bool, error) {
	shown := map[string]bool{}
	screens, err := s.liveScreens(userID)
	if err != nil || len(screens) == 0 {
		return shown, false, err
	}
	items, err := s.liveItems(userID)
	if err != nil {
		return shown, false, err
	}
	key, err := s.key()
	if err != nil {
		return shown, false, err
	}
	failed := false
	for _, screen := range screens {
		board, err := boardFor(items, screen.auth, screen.language)
		if err != nil {
			return shown, failed, err
		}
		board.Event = event
		if !screen.paused {
			board.Alert = alert
		}
		body, err := json.Marshal(board)
		if err != nil {
			return shown, failed, fmt.Errorf("push: encode live card: %w", err)
		}
		err = key.SendOpen(ctx, s.client, screen.endpoint, body, time.Hour, urgent)
		switch {
		case err == nil:
			shown[screen.session] = true
		case errors.Is(err, webpush.ErrGone):
			// Balayée : la suite arrivera en notifications.
			if _, err := s.db().Exec(`DELETE FROM push_live_activities WHERE endpoint = ?`, screen.endpoint); err != nil {
				return shown, failed, fmt.Errorf("push: forget live card: %w", err)
			}
		default:
			failed = true
			if ctx.Err() == nil {
				log.Printf("push: carte en direct non mise à jour: %v", err)
			}
		}
	}
	return shown, failed, nil
}
