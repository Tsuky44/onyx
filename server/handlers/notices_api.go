package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"slices"
	"strconv"
	"time"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/push"
	"project-player/server/safego"

	"github.com/julienschmidt/httprouter"
)

// Les routes des notifications : la page de réglages, la cloche et les groupes.

// maxNoticeBody : une réponse par sorte et les membres d'un groupe.
const maxNoticeBody = 64 << 10

// noticeKind est une sorte, telle que la page de réglages la montre.
type noticeKind struct {
	Kind     notify.Kind     `json:"kind"`
	Category notify.Category `json:"category"`
	Label    string          `json:"label"`
	Urgent   bool            `json:"urgent"`
	// On : elle est dans le groupe du compte.
	On bool `json:"on"`
	// Sample est l'exemple de l'aperçu, rédigé comme la vraie.
	Sample notify.View `json:"sample"`
}

// noticeDevice est un appareil du compte qui reçoit des notifications.
type noticeDevice struct {
	ID      int64  `json:"id"`
	Name    string `json:"name"`
	Client  string `json:"client"`
	Enabled bool   `json:"enabled"`
	Current bool   `json:"current"`
	// Follows est faux pour une app trop ancienne pour suivre ces réglages.
	Follows bool `json:"follows"`
}

type noticeGroupRef struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
	// CanAdjust est toujours faux. L'app 1.3.15 le lit : sans lui, elle
	// proposerait à chacun des réglages que le serveur ne garde plus.
	CanAdjust bool `json:"can_adjust"`
}

// noticeSettings est la page « Notifications » d'un compte.
type noticeSettings struct {
	Group    noticeGroupRef  `json:"group"`
	Personal notify.Personal `json:"personal"`
	Devices  []noticeDevice  `json:"devices"`
	Kinds    []noticeKind    `json:"kinds"`
	// Push : l'administrateur n'a pas coupé les envois aux téléphones.
	Push bool `json:"push"`
}

// availableKinds rend les sortes que ce serveur peut annoncer tel qu'il est
// réglé : un interrupteur sans effet serait une promesse non tenue.
func availableKinds(keep func(notify.Entry) bool) []notify.Entry {
	companion := mediaHubClient(mediaHubHTTPClient).Configured()
	return slices.DeleteFunc(notify.Catalog(), func(entry notify.Entry) bool {
		return (entry.NeedsCompanion && !companion) || !keep(entry)
	})
}

func describeKinds(entries []notify.Entry, settings notify.Settings, titles notify.SampleTitles, lang string, now time.Time) []noticeKind {
	out := make([]noticeKind, 0, len(entries))
	for _, entry := range entries {
		sample, _ := notify.Sample(entry.Kind, titles, now)
		view := sample.ViewIn(lang, settings.Personal.Zone())
		view.At = now.UTC()
		out = append(out, noticeKind{
			Kind: entry.Kind, Category: entry.Category, Label: i18n.T(lang, entry.Label),
			Urgent: entry.Urgent, On: settings.Receives(entry), Sample: view,
		})
	}
	return out
}

// GetNoticeSettings rend les réglages du compte (GET /api/me/notifications/settings).
func GetNoticeSettings(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	writeNoticeSettings(w, r, userID)
}

func writeNoticeSettings(w http.ResponseWriter, r *http.Request, userID int) {
	page, err := loadNoticeSettings(r, userID)
	if err != nil {
		log.Printf("NoticeSettings: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(page)
}

func loadNoticeSettings(r *http.Request, userID int) (noticeSettings, error) {
	user, err := LoadUser(userID)
	if err != nil {
		return noticeSettings{}, err
	}
	settings, err := notices.SettingsOf(userID)
	if err != nil {
		return noticeSettings{}, err
	}
	devices, err := noticeDevices(userID, bearerToken(r))
	if err != nil {
		return noticeSettings{}, err
	}
	return noticeSettings{
		Group:    noticeGroupRef{ID: settings.Group.ID, Name: settings.Group.Name},
		Personal: settings.Personal, Devices: devices,
		Kinds: describeKinds(availableKinds(func(e notify.Entry) bool { return e.Concerns(user) }), settings, sampleTitles(userID), i18n.FromRequest(r), time.Now()),
		Push:  config.PushEnabled(),
	}, nil
}

func noticeDevices(userID int, token string) ([]noticeDevice, error) {
	rows, err := database.DB.Query(`SELECT s.rowid, s.device_name, s.client, p.paused, p.follows_account, s.token
		FROM push_subscriptions p JOIN sessions s ON s.token = p.session_token
		WHERE p.user_id = ? ORDER BY COALESCE(s.last_seen_at, s.created_at) DESC`, userID)
	if err != nil {
		return nil, fmt.Errorf("list notice devices: %w", err)
	}
	defer rows.Close()
	current := database.SessionTokenDigest(token)
	out := []noticeDevice{}
	for rows.Next() {
		var d noticeDevice
		var paused bool
		var digest string
		if err := rows.Scan(&d.ID, &d.Name, &d.Client, &paused, &d.Follows, &digest); err != nil {
			return nil, fmt.Errorf("scan notice device: %w", err)
		}
		d.Enabled, d.Current = !paused, digest == current
		out = append(out, d)
	}
	return out, rows.Err()
}

// SaveNoticeSettings enregistre les réglages du compte, en entier
// (PUT /api/me/notifications/settings).
func SaveNoticeSettings(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body notify.Personal
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxNoticeBody)).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	switch err := notices.SavePersonal(userID, body); {
	case errors.Is(err, notify.ErrInvalid):
		writeJSONError(w, http.StatusBadRequest, "Réglages de notification invalides")
	case err != nil:
		log.Printf("SaveNoticeSettings: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	default:
		writeNoticeSettings(w, r, userID)
	}
}

// SetNoticeDevice coupe ou rétablit un appareil du compte
// (PUT /api/me/notifications/devices/:id).
func SetNoticeDevice(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var body struct {
		Enabled bool `json:"enabled"`
	}
	id, err := strconv.ParseInt(ps.ByName("id"), 10, 64)
	if err != nil || json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<10)).Decode(&body) != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	var session string
	err = database.DB.QueryRow(`SELECT COALESCE((SELECT token FROM sessions WHERE rowid = ? AND user_id = ?), '')`, id, userID).Scan(&session)
	found := false
	if err == nil && session != "" {
		found, err = push.SetPaused(database.DB, userID, session, !body.Enabled)
	}
	if err != nil {
		log.Printf("SetNoticeDevice: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	if !found {
		writeJSONError(w, http.StatusNotFound, "Appareil introuvable")
		return
	}
	writeNoticeSettings(w, r, userID)
}

// SendNoticeSample envoie l'exemple d'une sorte à l'appareil qui le demande
// (POST /api/me/notifications/sample).
func SendNoticeSample(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	if refusePushWhenOff(w) {
		return
	}
	var body struct {
		Kind notify.Kind `json:"kind"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<10)).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	sample, ok := notify.Sample(body.Kind, sampleTitles(userID), time.Now())
	if !ok {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	device, ok, err := push.Of(database.DB, database.SessionTokenDigest(bearerToken(r)))
	if err == nil && !ok {
		writeJSONError(w, http.StatusConflict, "Cet appareil ne reçoit pas encore les notifications")
		return
	}
	var settings notify.Settings
	if err == nil {
		settings, err = notices.SettingsOf(userID)
	}
	if err != nil {
		log.Printf("SendNoticeSample: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	notices.SendTo(device, sample, settings)
	w.WriteHeader(http.StatusNoContent)
}

// noticeBellWait : plus court que les coupures habituelles des proxys.
const noticeBellWait = 25 * time.Second

// GetNoticeBell rend la cloche du compte (GET /api/me/notifications). Avec
// after=<revision>, attend d'abord qu'elle change.
func GetNoticeBell(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	settings, err := notices.SettingsOf(userID)
	if err != nil {
		log.Printf("GetNoticeBell: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	lang, zone := i18n.FromRequest(r), settings.Personal.Zone()
	var bell notify.Bell
	if after, parseErr := strconv.ParseInt(r.URL.Query().Get("after"), 10, 64); parseErr == nil {
		bell, err = notices.WaitBell(r.Context(), userID, after, noticeBellWait, lang, zone)
		if r.Context().Err() != nil {
			return
		}
	} else {
		bell, err = notices.BellOf(userID, lang, zone)
	}
	if err != nil {
		log.Printf("GetNoticeBell: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(bell)
}

// MarkNoticesRead marque lues des lignes de la cloche, ou toutes sans ids
// (POST /api/me/notifications/read).
func MarkNoticesRead(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var body struct {
		IDs []int `json:"ids"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxNoticeBody)).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if err := notices.MarkRead(userID, body.IDs); err != nil {
		log.Printf("MarkNoticesRead: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// SaveLiveActivity confie au serveur l'adresse d'une activité en direct de
// l'iPhone (PUT /api/me/push/live).
func SaveLiveActivity(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	if refusePushWhenOff(w) {
		return
	}
	var body struct {
		Endpoint string `json:"endpoint"`
		Thread   string `json:"thread"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxPushSubscription)).Decode(&body); err != nil ||
		body.Thread == "" || len(body.Thread) > 100 {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	err := push.SaveLive(database.DB, database.SessionTokenDigest(bearerToken(r)), userID, body.Thread, body.Endpoint, time.Now())
	switch {
	case errors.Is(err, push.ErrForeignHost):
		writeJSONError(w, http.StatusBadRequest, "Ce service de notifications n'est pas accepté par le serveur")
	case err != nil:
		log.Printf("SaveLiveActivity: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	default:
		catchUpLive(userID)
		w.WriteHeader(http.StatusNoContent)
	}
}

// catchUpLive montre sans attendre l'étape du moment sur la carte dont on vient
// de recevoir l'adresse.
func catchUpLive(userID int) {
	safego.Go("live card catch-up", func() {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		if err := pushSender.CatchUpLive(ctx, userID); err != nil {
			log.Printf("catchUpLive: %v", err)
		}
	})
}

// ClaimLiveActivity confie au serveur l'adresse d'une activité qu'il a lancée
// lui-même (POST /api/push/live). Sans session : iOS réveille l'app sans son
// moteur Flutter, et le code reçu, chiffré, ne vaut que pour cette carte.
func ClaimLiveActivity(w http.ResponseWriter, r *http.Request, _ httprouter.Params) {
	if refusePushWhenOff(w) {
		return
	}
	var body struct {
		Endpoint string `json:"endpoint"`
		Code     string `json:"code"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxPushSubscription)).Decode(&body); err != nil || body.Code == "" {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	userID, err := push.ClaimLive(database.DB, body.Code, body.Endpoint, time.Now())
	switch {
	case errors.Is(err, push.ErrUnknownCode):
		writeJSONError(w, http.StatusNotFound, "Ce téléchargement n'est plus suivi")
	case errors.Is(err, push.ErrForeignHost):
		writeJSONError(w, http.StatusBadRequest, "Ce service de notifications n'est pas accepté par le serveur")
	case err != nil:
		log.Printf("ClaimLiveActivity: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	default:
		catchUpLive(userID)
		w.WriteHeader(http.StatusNoContent)
	}
}

// noticeGroups est l'écran « Groupes de notifications » de l'administration.
type noticeGroups struct {
	Groups []notify.Group      `json:"groups"`
	People []models.AccountRef `json:"people"`
	// Kinds : toutes les sortes, On étant ce que dit un groupe qui n'a rien choisi.
	Kinds []noticeKind `json:"kinds"`
}

// ListNoticeGroups : GET /api/notification-groups.
func ListNoticeGroups(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	writeNoticeGroups(w, r, userID)
}

func writeNoticeGroups(w http.ResponseWriter, r *http.Request, userID int) {
	users, err := allAccounts()
	var groups []notify.Group
	if err == nil {
		ids := make([]int, len(users))
		for i, user := range users {
			ids[i] = user.ID
		}
		groups, err = notices.Groups(ids)
	}
	if err != nil {
		log.Printf("NoticeGroups: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
		return
	}
	people := make([]models.AccountRef, len(users))
	for i, user := range users {
		people[i] = models.AccountRef{ID: user.ID, Username: user.Username}
	}
	all := availableKinds(func(notify.Entry) bool { return true })
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(noticeGroups{Groups: groups, People: people,
		Kinds: describeKinds(all, notify.Settings{}, sampleTitles(userID), i18n.FromRequest(r), time.Now())})
}

// SaveNoticeGroup crée (POST /api/notification-groups) ou modifie
// (PUT /api/notification-groups/:id) un groupe, et rend l'écran à jour.
func SaveNoticeGroup(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var body notify.Group
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxNoticeBody)).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	body.ID = 0
	if raw := ps.ByName("id"); raw != "" {
		id, err := strconv.Atoi(raw)
		if err != nil || id <= 0 {
			writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
			return
		}
		body.ID = id
	}
	if _, err := notices.SaveGroup(body); err != nil {
		writeNoticeGroupError(w, "SaveNoticeGroup", err)
		return
	}
	writeNoticeGroups(w, r, userID)
}

// DeleteNoticeGroup : DELETE /api/notification-groups/:id. Ses membres reviennent
// au groupe par défaut.
func DeleteNoticeGroup(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	id, err := strconv.Atoi(ps.ByName("id"))
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if err := notices.DeleteGroup(id); err != nil {
		writeNoticeGroupError(w, "DeleteNoticeGroup", err)
		return
	}
	writeNoticeGroups(w, r, userID)
}

func writeNoticeGroupError(w http.ResponseWriter, where string, err error) {
	switch {
	case errors.Is(err, notify.ErrInvalid):
		writeJSONError(w, http.StatusBadRequest, "Donnez un nom au groupe (40 caractères au plus)")
	case errors.Is(err, notify.ErrNotFound):
		writeJSONError(w, http.StatusNotFound, "Ce groupe n'existe plus")
	case errors.Is(err, notify.ErrDefaultGroup):
		writeJSONError(w, http.StatusConflict, "Le groupe par défaut ne se supprime pas : choisissez-en un autre d'abord")
	default:
		log.Printf("%s: %v", where, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne de la base de données")
	}
}
