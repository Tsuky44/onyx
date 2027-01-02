package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"time"

	"project-player/server/database"
	"project-player/server/presence"

	"github.com/julienschmidt/httprouter"
)

// Qui a Onyx ouvert en ce moment, et le journal des connexions (ADR
// 2027-01-02-fytroz-qui-est-connecte-en-ce-moment).

var appsOnline = presence.New(time.Now)

// RunPresence constate les départs jusqu'à l'annulation de ctx.
func RunPresence(ctx context.Context) { appsOnline.Run(ctx) }

// noteAppOpen note que l'app derrière cette requête est ouverte.
func noteAppOpen(r *http.Request, userID int) {
	key := sessionKey(bearerToken(r))
	client, _ := sessionClientSnapshot(key)
	if client.address == "" {
		client.address = clientAddress(r)
	}
	appsOnline.Seen(presence.App{
		Key:     key,
		UserID:  userID,
		Device:  client.device,
		Client:  client.client,
		Address: client.address,
		Local:   isLocalAddress(client.address),
	})
}

// OnlineApp est une app ouverte, telle que le tableau de bord la montre.
type OnlineApp struct {
	// SessionID est celui de NowPlaying : la lecture de cet appareil s'y lit.
	SessionID  string `json:"session_id"`
	UserID     int    `json:"user_id"`
	Username   string `json:"username"`
	Avatar     string `json:"avatar"`
	DeviceName string `json:"device_name"`
	Client     string `json:"client"`
	Address    string `json:"address,omitempty"`
	IsLocal    bool   `json:"is_local"`
	// IsCurrent : l'appareil qui pose la question.
	IsCurrent bool `json:"is_current"`
	// OpenMs est le temps écoulé depuis l'ouverture, mesuré ici : l'heure d'un
	// appareil ne se compare jamais à celle du serveur.
	OpenMs int64 `json:"open_ms"`
}

// AppVisit est une connexion passée ou en cours.
type AppVisit struct {
	ID         int64  `json:"id"`
	UserID     int    `json:"user_id"`
	Username   string `json:"username"`
	Avatar     string `json:"avatar"`
	DeviceName string `json:"device_name"`
	Client     string `json:"client"`
	IsLocal    bool   `json:"is_local"`
	// NewSession : l'appareil venait de se connecter à ce compte.
	NewSession bool      `json:"new_session"`
	StartedAt  time.Time `json:"started_at"`
	LastSeenAt time.Time `json:"last_seen_at"`
	Online     bool      `json:"online"`
}

// onlineApps nomme les apps ouvertes. Un compte supprimé entre-temps n'a plus
// de nom : son app, déjà déconnectée, ne se montre pas.
func onlineApps(current [32]byte) ([]OnlineApp, error) {
	online := appsOnline.Online()
	out := make([]OnlineApp, 0, len(online))
	if len(online) == 0 {
		return out, nil
	}
	type account struct{ name, avatar string }
	accounts := map[int]account{}
	rows, err := database.DB.Query(`SELECT id, username, avatar FROM users`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id int
		var a account
		if err := rows.Scan(&id, &a.name, &a.avatar); err != nil {
			return nil, err
		}
		accounts[id] = a
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	now := time.Now()
	for _, app := range online {
		a, known := accounts[app.UserID]
		if !known {
			continue
		}
		out = append(out, OnlineApp{
			SessionID:  sessionDisplayID(app.Key),
			UserID:     app.UserID,
			Username:   a.name,
			Avatar:     a.avatar,
			DeviceName: app.Device,
			Client:     app.Client,
			Address:    app.Address,
			IsLocal:    app.Local,
			IsCurrent:  app.Key == current,
			OpenMs:     max(0, now.Sub(app.Since)).Milliseconds(),
		})
	}
	return out, nil
}

// sessionDisplayID nomme une session sans la donner : le début de l'empreinte
// de son jeton.
func sessionDisplayID(key [32]byte) string { return fmt.Sprintf("%x", key[:6]) }

// ListAppVisits rend le journal des connexions, la plus récente d'abord
// (GET /api/admin/visits?limit=&before_id=&user_id=, manage_users).
func ListAppVisits(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	beforeID, _ := strconv.ParseInt(r.URL.Query().Get("before_id"), 10, 64)
	userID, _ := strconv.Atoi(r.URL.Query().Get("user_id"))
	visits, err := presence.Visits(queryInt(r, "limit", 20, 1, 200), max(0, beforeID), max(0, userID))
	if err != nil {
		log.Printf("ListAppVisits: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	online := map[int64]bool{}
	for _, app := range appsOnline.Online() {
		online[app.VisitID] = true
	}
	out := make([]AppVisit, 0, len(visits))
	for _, v := range visits {
		out = append(out, AppVisit{
			ID: v.ID, UserID: v.UserID, Username: v.Username, Avatar: v.Avatar,
			DeviceName: v.Device, Client: v.Client, IsLocal: v.Local, NewSession: v.NewSession,
			StartedAt: v.StartedAt.UTC(), LastSeenAt: v.LastSeenAt.UTC(), Online: online[v.ID],
		})
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(out)
}
