package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"time"

	"project-player/server/models"
	"project-player/server/remotecast"

	"github.com/julienschmidt/httprouter"
)

// Envoyer un média sur un autre appareil du compte, et le piloter.
//
// On ne voit et on ne commande que ses propres sessions, et celles d'un enfant
// dont on est un parent (remote_children.go). La boîte elle-même (présence,
// file, expiration) vit dans le paquet remotecast ; ce fichier traduit les
// requêtes.

var remoteInbox = remotecast.New()

// RunRemoteControl purge les boîtes des appareils partis.
func RunRemoteControl(ctx context.Context) { remoteInbox.Run(ctx) }

const (
	// Au-delà, un appareil jamais revenu n'a plus sa place dans la liste.
	remoteDeviceMemory = 14 * 24 * time.Hour
	maxRemoteDevices   = 12
)

type remotePlayingView struct {
	MediaID   int    `json:"media_id"`
	Title     string `json:"title"`
	Subtitle  string `json:"subtitle"`
	ShowTitle string `json:"show_title"`
	PosterURL string `json:"poster_url"`
	Position  int    `json:"position_seconds"`
	Duration  int    `json:"duration_seconds"`
	Paused    bool   `json:"paused"`
}

type remoteDeviceView struct {
	ID     int64  `json:"id"`
	Name   string `json:"name"`
	Client string `json:"client"`
	// Reachable : l'app y est ouverte et recevrait une commande maintenant.
	Reachable bool `json:"reachable"`
	// OtherProfile : joignable, mais l'appareil affiche une autre personne
	// qui garde ce compte dans son carnet. Un envoi l'y fait passer ; ce que
	// l'autre personne regarde ne se dit pas.
	OtherProfile bool               `json:"other_profile"`
	Playing      *remotePlayingView `json:"playing,omitempty"`
	// Child : l'appareil est celui de cet enfant, dont l'appelant est un
	// parent. Absent pour les appareils du compte.
	Child *models.AccountRef `json:"child,omitempty"`
}

type remoteDevicesResponse struct {
	Devices []remoteDeviceView `json:"devices"`
}

type remoteCommandView struct {
	Seq       int64                 `json:"seq"`
	Action    string                `json:"action"`
	MediaID   int                   `json:"media_id"`
	Position  int                   `json:"position_seconds"`
	FromStart bool                  `json:"from_start"`
	Delta     int                   `json:"delta_seconds"`
	Track     string                `json:"track"`
	Setting   string                `json:"setting,omitempty"`
	Prompt    string                `json:"prompt"`
	Accept    bool                  `json:"accept"`
	From      string                `json:"from"`
	Media     *models.HomeMediaItem `json:"media,omitempty"`
}

type remoteInboxResponse struct {
	Commands []remoteCommandView `json:"commands"`
}

// remoteDevice est une session que l'appelant peut commander, avec la clé de sa
// boîte. owner est le compte de la session : le sien, ou celui d'un enfant.
type remoteDevice struct {
	view  remoteDeviceView
	key   remotecast.Session
	owner int
}

// ownRemoteDevices rend les autres appareils du compte : les joignables
// d'abord, puis ceux vus récemment, à ouvrir pour pouvoir leur envoyer.
func ownRemoteDevices(userID int, currentToken string) ([]remoteDevice, error) {
	// listDevices rend l'identifiant de ligne, pas l'empreinte du jeton :
	// on la relit pour retrouver la boîte et la lecture de chaque session.
	devices, err := listDevices(userID, currentToken)
	if err != nil {
		return nil, err
	}
	keys, err := sessionKeysByID(userID)
	if err != nil {
		return nil, err
	}
	var reachable, away []remoteDevice
	for _, d := range devices {
		key, ok := keys[d.ID]
		if !ok || d.IsCurrent {
			continue
		}
		item := remoteDevice{key: key, owner: userID, view: remoteDeviceView{
			ID: d.ID, Name: d.DeviceName, Client: d.Client,
		}}
		item.fillPresence()
		if item.view.Reachable {
			reachable = append(reachable, item)
			continue
		}
		if time.Since(d.LastSeenAt) <= remoteDeviceMemory && (d.DeviceName != "" || d.Client != "") {
			away = append(away, item)
		}
	}
	// Une reconnexion ouvre une session de plus pour le même appareil : on ne
	// le propose pas deux fois comme absent.
	known := make(map[string]bool, len(reachable))
	for _, item := range reachable {
		known[item.view.Name+"\x00"+platformOf(item.view.Client)] = true
	}
	out := reachable
	for _, item := range away {
		id := item.view.Name + "\x00" + platformOf(item.view.Client)
		if known[id] || len(out) >= maxRemoteDevices {
			continue
		}
		known[id] = true
		out = append(out, item)
	}
	return out, nil
}

// fillPresence dit si l'appareil est joignable, s'il affiche le compte de sa
// session, et ce qu'il y lit. La lecture d'une autre personne ne se montre pas.
func (d *remoteDevice) fillPresence() {
	reachable, shown := remoteInbox.Presence(d.key, d.owner)
	d.view.Reachable = reachable
	d.view.OtherProfile = reachable && !shown
	d.view.Playing = nil
	if reachable && shown {
		d.view.Playing = remotePlayingOf(d.key, d.owner)
	}
}

func remotePlayingOf(key remotecast.Session, userID int) *remotePlayingView {
	p, ok := playbackActivity.playbackOf(key, userID)
	if !ok {
		return nil
	}
	return &remotePlayingView{
		MediaID: p.MediaID, Title: p.Title, Subtitle: p.Subtitle, ShowTitle: p.ShowTitle,
		PosterURL: p.PosterURL, Position: p.Position, Duration: p.Duration, Paused: p.Paused,
	}
}

// remoteDeviceByID retrouve un appareil du compte, ou d'un de ses enfants, par
// l'identifiant de la liste. sql.ErrNoRows pour un appareil inconnu ou d'un
// autre compte.
func remoteDeviceByID(userID int, currentToken, raw string) (remoteDevice, error) {
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || id <= 0 {
		return remoteDevice{}, sql.ErrNoRows
	}
	key, owner, err := sessionByID(id)
	if err != nil {
		return remoteDevice{}, err
	}
	if key == sessionKey(currentToken) {
		return remoteDevice{}, sql.ErrNoRows
	}
	var child *models.AccountRef
	if owner != userID {
		if child, err = childOwning(userID, owner); err != nil {
			return remoteDevice{}, err
		}
	}
	client, _ := sessionClientSnapshot(key)
	item := remoteDevice{key: key, owner: owner, view: remoteDeviceView{
		ID: id, Name: client.device, Client: client.client, Child: child,
	}}
	item.fillPresence()
	return item, nil
}

func writeRemoteDeviceError(w http.ResponseWriter, step string, err error) {
	switch {
	case errors.Is(err, sql.ErrNoRows):
		writeJSONError(w, http.StatusNotFound, "Appareil introuvable")
	case errors.Is(err, remotecast.ErrOffline):
		writeJSONError(w, http.StatusConflict, "Onyx n’est plus ouvert sur cet appareil")
	case errors.Is(err, remotecast.ErrFlooded):
		writeJSONError(w, http.StatusTooManyRequests, "Cet appareil ne répond plus aux commandes")
	default:
		log.Printf("%s: %v", step, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
	}
}

func writeRemoteJSON(w http.ResponseWriter, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(body)
}

// ListRemoteDevices liste les autres appareils du compte, et ceux de ses enfants
// si l'app les demande (GET /api/me/remote/devices?children=1). Une app plus
// ancienne ne les demande pas : elle ne saurait pas dire à qui ils sont.
func ListRemoteDevices(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	devices, err := ownRemoteDevices(userID, bearerToken(r))
	if err != nil {
		writeRemoteDeviceError(w, "ListRemoteDevices", err)
		return
	}
	if r.URL.Query().Get("children") == "1" {
		children, err := childRemoteDevices(userID, bearerToken(r))
		if err != nil {
			writeRemoteDeviceError(w, "ListRemoteDevices: children", err)
			return
		}
		devices = append(devices, children...)
	}
	out := remoteDevicesResponse{Devices: make([]remoteDeviceView, 0, len(devices))}
	for _, d := range devices {
		out.Devices = append(out.Devices, d.view)
	}
	writeRemoteJSON(w, out)
}

// GetRemoteDevice dit où en est un appareil, pour la télécommande
// (GET /api/me/remote/devices/:id).
func GetRemoteDevice(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	device, err := remoteDeviceByID(userID, bearerToken(r), ps.ByName("id"))
	if err != nil {
		writeRemoteDeviceError(w, "GetRemoteDevice", err)
		return
	}
	writeRemoteJSON(w, device.view)
}

// SendRemoteCommand dépose un ordre pour un appareil du compte ou d'un enfant
// (POST /api/me/remote/devices/:id/commands). 403 : l'enfant ne peut pas voir
// ce titre, et l'app propose de le lui ajouter. 423 : son temps d'écran est
// écoulé, et l'appareil refuserait de lire.
func SendRemoteCommand(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var body struct {
		Action    string `json:"action"`
		MediaID   int    `json:"media_id"`
		Position  int    `json:"position_seconds"`
		FromStart bool   `json:"from_start"`
		Delta     int    `json:"delta_seconds"`
		Track     string `json:"track"`
		Setting   string `json:"setting"`
		Prompt    string `json:"prompt"`
		Accept    bool   `json:"accept"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&body) != nil {
		writeJSONError(w, http.StatusBadRequest, "Commande invalide")
		return
	}
	cmd, err := remotecast.Validate(remotecast.Command{
		Action: body.Action, MediaID: body.MediaID, Position: body.Position, FromStart: body.FromStart,
		Delta: body.Delta, Track: body.Track, Setting: body.Setting, Prompt: body.Prompt, Accept: body.Accept,
	})
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Commande invalide")
		return
	}
	if cmd.Action == remotecast.ActionPlay {
		// Le média doit être lisible par ce compte : sinon l'appareil
		// recevrait un ordre qu'il ne peut pas suivre.
		if _, err := loadWatchPartyMedia(userID, cmd.MediaID); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				writeJSONError(w, http.StatusNotFound, "Média introuvable")
				return
			}
			writeRemoteDeviceError(w, "SendRemoteCommand: media", err)
			return
		}
	}
	device, err := remoteDeviceByID(userID, bearerToken(r), ps.ByName("id"))
	if err != nil {
		writeRemoteDeviceError(w, "SendRemoteCommand", err)
		return
	}
	if cmd.Action == remotecast.ActionPlay && device.owner != userID {
		if _, err := loadWatchPartyMedia(device.owner, cmd.MediaID); errors.Is(err, sql.ErrNoRows) {
			writeJSONError(w, http.StatusForbidden, "Ce titre est caché à ce profil enfant")
			return
		} else if err != nil {
			writeRemoteDeviceError(w, "SendRemoteCommand: child media", err)
			return
		}
	}
	if cmd.Action == remotecast.ActionPlay && !screenTimeLeft(w, device.owner) {
		return
	}
	sender, _ := sessionClientSnapshot(sessionKey(bearerToken(r)))
	cmd.From = sender.device
	if _, err := remoteInbox.Send(device.key, device.owner, cmd); err != nil {
		writeRemoteDeviceError(w, "SendRemoteCommand", err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// PollRemoteInbox attend les ordres destinés à cet appareil, et le rend
// joignable pendant ce temps (GET /api/me/remote/inbox?since=N&shown=0|1).
// shown=0 : l'appareil garde ce compte dans son carnet mais affiche une autre
// personne. Absent, comme dans une app plus ancienne : il l'affiche.
func PollRemoteInbox(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	query := r.URL.Query()
	since, _ := strconv.ParseInt(query.Get("since"), 10, 64)
	shown := query.Get("shown") != "0"
	commands := remoteInbox.Wait(r.Context(), sessionKey(bearerToken(r)), userID, since, shown)
	if r.Context().Err() != nil {
		return
	}
	writeRemoteJSON(w, remoteInboxResponse{Commands: remoteCommandViews(userID, commands)})
}

// remoteCommandViews joint à un ordre de lecture le média tel que le compte le
// voit : l'appareil ouvre son lecteur sans autre aller-retour. Un média disparu
// entre-temps part sans fiche, et l'app l'ignore.
func remoteCommandViews(userID int, commands []remotecast.Command) []remoteCommandView {
	out := make([]remoteCommandView, 0, len(commands))
	for _, c := range commands {
		view := remoteCommandView{
			Seq: c.Seq, Action: c.Action, MediaID: c.MediaID, Position: c.Position, FromStart: c.FromStart,
			Delta: c.Delta, Track: c.Track, Setting: c.Setting, Prompt: c.Prompt, Accept: c.Accept, From: c.From,
		}
		if c.Action == remotecast.ActionPlay {
			media, err := loadWatchPartyMedia(userID, c.MediaID)
			if err != nil {
				log.Printf("remoteCommandViews: media %d: %v", c.MediaID, err)
			} else {
				view.Media = media
			}
		}
		out = append(out, view)
	}
	return out
}
