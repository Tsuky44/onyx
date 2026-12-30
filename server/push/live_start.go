package push

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"strings"
	"time"

	"project-player/server/webpush"
)

// Lancer une activité en direct app fermée (ADR
// 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app).
//
// Le titre part chiffré pour l'appareil : son extension l'ouvre au moment de
// dessiner. iOS réveille alors l'app, qui échange le code de la carte contre le
// droit de la faire suivre (ClaimLive).

// LiveCard est ce que l'iPhone dessine. Ni le relais ni Apple ne la lisent.
// Voir PushLiveStart.swift.
type LiveCard struct {
	Version      int     `json:"v"`
	Thread       string  `json:"thread"`
	Title        string  `json:"title"`
	PosterPath   *string `json:"poster_path"`
	BackdropPath *string `json:"backdrop_path,omitempty"`
	Steps        []Step  `json:"steps,omitempty"`
	// StageEnd est la fin de l'étape en cours, en secondes Unix : la barre s'y
	// remplit, là où « Prêt vers » compte aussi la suite.
	StageEnd *int64 `json:"-"`
	// Code prouve au serveur que l'adresse qu'on lui donne est celle de cette
	// carte : l'app réveillée n'a que lui, pas la session.
	Code string `json:"code"`
}

// ErrUnknownCode : la carte n'existe pas, ou son téléchargement est fini.
var ErrUnknownCode = errors.New("push: unknown live code")

// liveStart est ce que le relais lit : l'état en clair, la carte fermée.
type liveStart struct {
	LiveState
	Sealed string `json:"sealed"`
}

// StartLive lance la carte commune sur un iPhone qui n'en a pas encore, card
// étant la demande qui la fait naître. Ne fait rien pour un autre appareil, ni
// une seconde fois : balayée, une carte ne doit pas revenir au relevé suivant.
//
// Rend vrai tant que le téléphone vient de la recevoir et n'a pas encore dit où
// envoyer la suite : la carte a sonné, une notification ferait double emploi.
func (s *Sender) StartLive(ctx context.Context, to Subscription, card LiveCard, now time.Time) (bool, error) {
	if !to.LiveDownloads || to.LiveStart == nil || *to.LiveStart == "" {
		return false, nil
	}
	db := s.db()
	if _, err := db.Exec(`DELETE FROM push_live_starts WHERE started_at < ?`, now.Add(-liveLife).Unix()); err != nil {
		return false, fmt.Errorf("push: old live starts: %w", err)
	}
	items, err := s.liveItems(to.UserID)
	if err != nil {
		return false, err
	}
	card.Version, card.Code = MessageVersion, rand.Text()
	// Écrit avant l'envoi : le téléphone peut répondre avant le relais.
	result, err := db.Exec(`INSERT OR IGNORE INTO push_live_starts (session_token, user_id, thread, code_hash, started_at)
		VALUES (?, ?, ?, ?, ?)`, to.Session, to.UserID, Downloads, codeHash(card.Code), now.Unix())
	if err != nil {
		return false, fmt.Errorf("push: note live start: %w", err)
	}
	if n, err := result.RowsAffected(); err != nil {
		return false, fmt.Errorf("push: note live start: %w", err)
	} else if n == 0 {
		return liveAwaited(db, to.Session, now)
	}
	board, err := boardFor(items, to.Device.Auth, to.Language)
	if err == nil {
		err = s.sendStart(ctx, to, card, board)
	}
	if err == nil {
		return true, nil
	}
	if _, dbErr := db.Exec(`DELETE FROM push_live_starts WHERE session_token = ? AND thread = ?`,
		to.Session, Downloads); dbErr != nil {
		return false, fmt.Errorf("push: undo live start: %w", dbErr)
	}
	if ctx.Err() != nil {
		return false, nil
	}
	log.Printf("push: activité en direct non lancée: %v", err)
	var refused *webpush.StatusError
	passing := errors.As(err, &refused) &&
		(refused.Status == http.StatusTooManyRequests || refused.Status == http.StatusServiceUnavailable)
	if errors.Is(err, webpush.ErrGone) || (refused != nil && !passing) {
		// Redemander toutes les vingt secondes n'y changerait rien. L'app redonne
		// une adresse à son prochain lancement.
		if _, err := db.Exec(`UPDATE push_subscriptions SET live_start = '' WHERE session_token = ? AND live_start = ?`,
			to.Session, *to.LiveStart); err != nil {
			return false, fmt.Errorf("push: forget live start: %w", err)
		}
	}
	return false, nil
}

func (s *Sender) sendStart(ctx context.Context, to Subscription, card LiveCard, state LiveState) error {
	key, err := s.key()
	if err != nil {
		return err
	}
	// Le parcours est déjà dans l'état, demande par demande.
	card.Steps, card.Title = nil, shortTitle(card.Title)
	plain, err := json.Marshal(card)
	if err != nil {
		return fmt.Errorf("push: encode live card: %w", err)
	}
	sealed, err := webpush.Seal(to.Device, plain)
	if err != nil {
		return err
	}
	state.Event = "start"
	body, err := json.Marshal(liveStart{LiveState: state, Sealed: base64.RawURLEncoding.EncodeToString(sealed)})
	if err != nil {
		return fmt.Errorf("push: encode live start: %w", err)
	}
	// Un quart d'heure : plus tard, la carte naîtrait périmée.
	return key.SendOpen(ctx, s.client, *to.LiveStart, body, 15*time.Minute, true)
}

// liveAwaited dit si ce téléphone vient de recevoir une carte.
func liveAwaited(db *sql.DB, session string, now time.Time) (bool, error) {
	var awaited bool
	err := db.QueryRow(`SELECT EXISTS (SELECT 1 FROM push_live_starts
		WHERE session_token = ? AND thread = ? AND started_at > ?)`,
		session, Downloads, now.Add(-claimPatience).Unix()).Scan(&awaited)
	if err != nil {
		return false, fmt.Errorf("push: awaited live card: %w", err)
	}
	return awaited, nil
}

// ClaimLive retient l'adresse d'une carte lancée à distance. Le même code sert
// encore quand iOS change l'adresse, tant que le téléchargement dure. Rend le
// compte de la carte.
func ClaimLive(db *sql.DB, code, endpoint string, now time.Time) (int, error) {
	var session, thread string
	var userID int
	err := db.QueryRow(`SELECT session_token, user_id, thread FROM push_live_starts
		WHERE code_hash = ? AND started_at >= ?`, codeHash(code), now.Add(-liveLife).Unix()).
		Scan(&session, &userID, &thread)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, ErrUnknownCode
	}
	if err != nil {
		return 0, fmt.Errorf("push: claim live: %w", err)
	}
	return userID, SaveLive(db, session, userID, thread, endpoint, now)
}

func codeHash(code string) string {
	sum := sha256.Sum256([]byte(code))
	return hex.EncodeToString(sum[:])
}

// checkRelay refuse une adresse qui n'est pas celle du relais : le serveur y
// posterait.
func checkRelay(endpoint string) error {
	address, err := url.Parse(endpoint)
	if err != nil {
		return fmt.Errorf("push: live endpoint: %w", err)
	}
	if address.Scheme != "https" || !strings.EqualFold(address.Host, RelayHost) {
		return ErrForeignHost
	}
	return nil
}
