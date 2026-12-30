package handlers

import (
	"context"
	"database/sql"
	"fmt"
	"log"
	"net/http"
	"strings"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/otp"
	"project-player/server/push"
	"project-player/server/safego"
)

// Ce qui prévient les comptes (ADR 2026-12-25-fytroz-notifications-par-groupes).
//
// Le paquet notify tient les réglages, la rédaction et la remise ; ici se
// constatent les faits. Les demandes sont dans push_requests.go et
// request_track.go, la bibliothèque dans notices_library.go, ce qui revient
// chaque jour ou chaque semaine dans notices_daily.go.

var notices = &notify.Center{
	Store:       notify.Store{DB: func() *sql.DB { return database.DB }},
	User:        LoadUser,
	Send:        pushSender.Send,
	StartLive:   pushSender.StartLive,
	Watching:    watchingNow,
	PushEnabled: config.PushEnabled,
	Now:         time.Now,
}

// RunNotices fait tourner la cloche et les annonces du serveur.
func RunNotices(ctx context.Context) {
	go safego.Forever("handlers.RunNotices.center", func() { notices.Run(ctx) })
	go safego.Forever("handlers.RunNotices.requests", func() { requestTrack.run(ctx) })
	go safego.Forever("handlers.RunNotices.library", func() { runLibraryNotices(ctx) })
	runDailyNotices(ctx)
}

// watchingNow dit si le compte regarde quelque chose. Une pause compte encore :
// la personne est devant son écran, et va reprendre.
func watchingNow(userID int) bool {
	for _, playing := range playbackActivity.list() {
		if playing.UserID == userID && !playing.Silent {
			return true
		}
	}
	return false
}

// accountsFor rend les comptes que cette sorte concerne.
func accountsFor(kind notify.Kind) ([]models.User, error) {
	entry, ok := notify.Find(kind)
	if !ok {
		return nil, fmt.Errorf("unknown notice kind %q", kind)
	}
	users, err := allAccounts()
	if err != nil {
		return nil, err
	}
	out := users[:0]
	for _, user := range users {
		if entry.Concerns(user) {
			out = append(out, user)
		}
	}
	return out, nil
}

func allAccounts() ([]models.User, error) {
	rows, err := database.DB.Query("SELECT " + userColumns + " FROM users ORDER BY id")
	if err != nil {
		return nil, fmt.Errorf("list accounts: %w", err)
	}
	defer rows.Close()
	var users []models.User
	for rows.Next() {
		user, err := scanUser(rows)
		if err != nil {
			return nil, fmt.Errorf("scan account: %w", err)
		}
		users = append(users, user)
	}
	return users, rows.Err()
}

// postToAll annonce le même Notice à chaque compte concerné, sauf à except.
func postToAll(n notify.Notice, except int) {
	users, err := accountsFor(n.Kind)
	if err != nil {
		log.Printf("notices: %v", err)
		return
	}
	for _, user := range users {
		if user.ID != except {
			n.UserID = user.ID
			notices.Post(n)
		}
	}
}

// announce fait le tour des comptes sans faire attendre la requête en cours.
func announce(n notify.Notice, except int) {
	safego.Go("handlers.announce", func() { postToAll(n, except) })
}

// noticeLogin annonce une session ouverte à son compte. La toute première
// connexion n'apprend rien à personne.
func noticeLogin(r *http.Request, userID int, token string) {
	var others int
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM sessions WHERE user_id = ? AND token != ?`,
		userID, database.SessionTokenDigest(token)).Scan(&others); err != nil {
		log.Printf("noticeLogin: %v", err)
		return
	}
	if others == 0 {
		return
	}
	digest := database.SessionTokenDigest(token)
	n := notify.Login(digest[:12], headerLabel(r, headerDevice), headerLabel(r, headerClient), clientAddress(r), time.Now())
	n.UserID = userID
	notices.Post(n)
}

// noticeOtherDevice annonce un écran que cet appareil vient de connecter.
func noticeOtherDevice(userID int, token string, r *http.Request) {
	n := notify.Linked(database.SessionTokenDigest(token)[:12], headerLabel(r, headerDevice), time.Now())
	n.UserID = userID
	notices.Post(n)
}

// noticeRecoveryUsed annonce un code de secours consommé, et combien il en reste.
func noticeRecoveryUsed(userID int) {
	account, err := otp.Load(database.DB, userID)
	if err != nil {
		log.Printf("noticeRecoveryUsed: %v", err)
		return
	}
	n := notify.RecoveryUsed(account.RecoveryCodesLeft())
	n.UserID = userID
	notices.Post(n)
}

// failedLogin compte un échec contre le compte, et prévient les
// administrateurs quand les essais s'enchaînent au point d'être refusés.
func failedLogin(r *http.Request, account string) {
	accountLoginLimiter.allow(account)
	if !accountLoginLimiter.exhausted(account) {
		return
	}
	var username string
	// Un nom inventé ne vise personne : l'annoncer donnerait à un inconnu de
	// quoi faire sonner les administrateurs.
	if err := database.DB.QueryRow(`SELECT username FROM users WHERE LOWER(username) = ?`, account).Scan(&username); err != nil {
		if err != sql.ErrNoRows {
			log.Printf("failedLogin: %v", err)
		}
		return
	}
	n := notify.Attempts(username, clientAddress(r), time.Now())
	if once, err := claimPeriod("attempts:"+strings.ToLower(username), time.Now(), time.Hour); err != nil || !once {
		if err != nil {
			log.Printf("failedLogin: %v", err)
		}
		return
	}
	announce(n, 0)
}

// claimPeriod rend vrai une seule fois par période pour cette clé, redémarrages
// compris.
func claimPeriod(key string, now time.Time, period time.Duration) (bool, error) {
	result, err := database.DB.Exec(`INSERT INTO notification_state (key, value) VALUES (?1, ?2)
		ON CONFLICT (key) DO UPDATE SET value = ?2 WHERE value <= ?3`, key, now.Unix(), now.Add(-period).Unix())
	if err != nil {
		return false, fmt.Errorf("claim %s: %w", key, err)
	}
	n, err := result.RowsAffected()
	return n > 0, err
}

// liveState traduit l'étape d'une demande pour l'activité en direct.
func liveState(n notify.Notice, eta *time.Time) (push.LiveState, bool) {
	state := push.LiveState{Event: "update"}
	if n.Progress != nil {
		state.Progress = *n.Progress
	}
	switch n.Kind {
	case notify.RequestProgress:
		state.Step = "download"
	case notify.RequestStalled:
		state.Step = "stalled"
	case notify.RequestImporting:
		state.Step = "import"
		if n.Progress == nil {
			state.Progress = 100
		}
	case notify.RequestReady:
		state.Event, state.Step, state.Progress = "end", "ready", 100
	case notify.RequestFailed:
		state.Event, state.Step = "end", "failed"
	default:
		return state, false
	}
	if eta != nil {
		seconds := eta.Unix()
		state.ETA = &seconds
	}
	return state, true
}
