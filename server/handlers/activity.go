package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"sort"
	"strconv"
	"sync"
	"time"

	"project-player/server/database"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// Activité de lecture : qui regarde quoi en ce moment, et ce qui a été regardé.
//
// La progression (progress.go) ne suffit pas à le dire : elle ne garde qu'une
// position par compte et par média, écrasée à chaque battement, et elle ne sait
// ni sur quel appareil ni combien de temps on a réellement regardé. Le lecteur
// envoie donc en plus un signal de lecture (POST /api/playing) — au démarrage,
// à chaque pause, reprise, saut ou changement de vitesse, à chaque battement
// (cinq secondes en lecture, quinze en pause) et à l'arrêt. Ce qu'un écran en
// direct en fait est dans activity_live.go.
//
// Les lectures en cours vivent en mémoire, une par session (donc par appareil).
// Chacune tient une ligne de playback_history à jour : un redémarrage du
// serveur ne perd que les dernières secondes, et une lecture reprise dans les
// minutes qui suivent continue la même ligne au lieu d'en ouvrir une seconde.

const (
	// A device that has not reported for this long has stopped playing — its
	// app was killed, the network dropped, the television was switched off.
	playbackStaleAfter = 60 * time.Second
	// Time between two reports counts as watched only if the gap is plausible
	// for a 15 s heartbeat. A longer gap is a suspended app, not a film.
	playbackMaxCountedGap = 45 * time.Second
	// La ligne d'historique d'une lecture qui se déroule se réécrit à ce
	// rythme, pas à chaque signal : ils arrivent toutes les cinq secondes pour
	// le direct, et la base n'a pas à en écrire trois fois plus. Un peu sous
	// quinze secondes, pour qu'un battement à l'heure ne soit jamais sauté.
	playbackHistoryEvery = 14 * time.Second
	// A play reopened on the same device within this window continues its row.
	playbackResumeWindow = 5 * time.Minute
	// Plays shorter than this are an accidental open, not a viewing: they are
	// dropped from the history once they end.
	playbackMinSeconds = 30
	// Le temps qu'un signal du lecteur remplacé peut encore être en route. Au
	// delà, qu'il parle encore veut dire qu'il lit vraiment (deux onglets d'un
	// même navigateur), et il reprend la place.
	playbackReplacedWindow = time.Minute
)

// PlaybackReport is what the player sends (POST /api/playing).
type PlaybackReport struct {
	MediaID  int  `json:"media_id"`
	Position int  `json:"position_seconds"`
	Duration int  `json:"duration_seconds"`
	Paused   bool `json:"paused"`
	// PlayMethod is "direct", "direct_stream", "transcode" or "local".
	PlayMethod string `json:"play_method"`
	Quality    string `json:"quality"`
	// Event is "start", "progress" (default) or "stop".
	Event string `json:"event"`
	// PositionMs et Rate disent comment la position avance : à quel rythme, et
	// d'où, à la milliseconde (la seconde entière sautait d'un affichage à
	// l'autre). Absents d'une app plus ancienne. Voir [LivePosition].
	PositionMs *int64   `json:"position_ms"`
	Rate       *float64 `json:"rate"`
	// BeatMs est le délai au bout duquel ce lecteur redonnera signe de vie
	// quoi qu'il arrive : passé ce délai, il est muet.
	BeatMs int64 `json:"beat_ms"`
	// PlayID nomme le lecteur qui parle. Un appareil qui enchaîne en a deux un
	// instant, et les derniers signaux du premier peuvent arriver après ceux du
	// second : voir [activePlayback.replaced].
	PlayID string `json:"play_id"`
}

// NowPlaying is one live playback, as shown on the dashboard.
type NowPlaying struct {
	SessionID  string    `json:"session_id"`
	UserID     int       `json:"user_id"`
	Username   string    `json:"username"`
	DeviceName string    `json:"device_name"`
	Client     string    `json:"client"`
	Address    string    `json:"address,omitempty"`
	IsLocal    bool      `json:"is_local"`
	MediaID    int       `json:"media_id"`
	MediaType  string    `json:"media_type"`
	Title      string    `json:"title"`
	Subtitle   string    `json:"subtitle,omitempty"`
	ShowTitle  string    `json:"show_title,omitempty"`
	PosterURL  string    `json:"poster_url,omitempty"`
	Position   int       `json:"position_seconds"`
	Duration   int       `json:"duration_seconds"`
	Paused     bool      `json:"paused"`
	PlayMethod string    `json:"play_method"`
	Quality    string    `json:"quality,omitempty"`
	StartedAt  time.Time `json:"started_at"`
	UpdatedAt  time.Time `json:"updated_at"`
	Watched    int       `json:"watched_seconds"`
	// AgeMs est l'âge du dernier signal, mesuré par l'horloge du serveur :
	// l'heure d'un appareil ne se compare jamais à la sienne. Silent dit que
	// le lecteur aurait dû se manifester depuis.
	AgeMs  int64 `json:"age_ms"`
	Silent bool  `json:"silent"`
	// Live est absent quand le lecteur n'annonce pas son avancée.
	Live *LivePosition `json:"live,omitempty"`
}

type activePlayback struct {
	NowPlaying
	showID    sql.NullInt64
	historyID int64
	// writtenAt date la dernière écriture de la ligne d'historique.
	writtenAt time.Time
	// watchedPart est le temps regardé qui ne fait pas encore une seconde.
	watchedPart time.Duration
	// L'avancée annoncée par le dernier signal, le numéro de son dernier saut
	// arrière, et ce qui a déjà été dit du silence. Voir activity_live.go.
	pace       pace
	jump       uint64
	toldSilent bool
	// playID est le lecteur qui tient cette séance ; replaced, celui dont il a
	// pris la place, dont un signal resté en route ne doit plus rien changer
	// jusqu'à replacedUntil.
	playID        string
	replaced      string
	replacedUntil time.Time
	// handedOffTo names the device another start of the same title moved the
	// play to (see playback_handoff.go); handedOffBy is that device's session.
	handedOffTo string
	handedOffBy [32]byte
	// pausedSince date le début de la pause en cours, zéro en lecture. Voir
	// remotePauseForgottenAfter (playback_handoff.go).
	pausedSince time.Time
}

type playbackTracker struct {
	mu    sync.Mutex
	now   func() time.Time
	byKey map[[32]byte]*activePlayback

	// Ce qu'attendent les tableaux de bord ouverts. Voir activity_live.go.
	revision uint64
	jumps    uint64
	changed  chan struct{}
}

var playbackActivity = &playbackTracker{now: time.Now, byKey: make(map[[32]byte]*activePlayback)}

// mediaSnapshot is what the history keeps of a media, frozen at play time.
type mediaSnapshot struct {
	mediaType string
	title     string
	subtitle  string
	showID    sql.NullInt64
	showTitle string
	posterURL string
}

// mediaSnapshotQuery lit ce qu'il faut pour nommer un média : la série d'un
// épisode vient de son saison-parent. Suivi d'une clause WHERE sur m.
const mediaSnapshotQuery = `
		SELECT m.id, m.type, m.title, COALESCE(m.season_number, 0), COALESCE(m.episode_number, 0),
		       show.id, COALESCE(show.title, ''),
		       COALESCE(NULLIF(show.poster_url, ''), NULLIF(m.poster_url, ''), '')
		FROM medias m
		LEFT JOIN medias season ON season.id = m.parent_id AND m.type = 'episode'
		LEFT JOIN medias show ON show.id = season.parent_id
		`

func scanMediaSnapshot(row interface{ Scan(dest ...any) error }) (int, mediaSnapshot, error) {
	var snap mediaSnapshot
	var id, season, episode int
	var poster sql.NullString
	err := row.Scan(&id, &snap.mediaType, &snap.title, &season, &episode, &snap.showID, &snap.showTitle, &poster)
	if err != nil {
		return 0, snap, err
	}
	snap.posterURL = poster.String
	if snap.mediaType == string(models.TypeEpisode) && (season > 0 || episode > 0) {
		snap.subtitle = fmt.Sprintf("S%02dE%02d", season, episode)
	}
	return id, snap, nil
}

func loadMediaSnapshot(mediaID int) (mediaSnapshot, error) {
	_, snap, err := scanMediaSnapshot(database.DB.QueryRow(mediaSnapshotQuery+`WHERE m.id = ?`, mediaID))
	return snap, err
}

// loadMediaSnapshots est loadMediaSnapshot pour plusieurs médias, en une
// requête.
func loadMediaSnapshots(mediaIDs []int) (map[int]mediaSnapshot, error) {
	out := make(map[int]mediaSnapshot, len(mediaIDs))
	if len(mediaIDs) == 0 {
		return out, nil
	}
	args := make([]any, len(mediaIDs))
	for i, id := range mediaIDs {
		args[i] = id
	}
	rows, err := database.DB.Query(
		fmt.Sprintf(mediaSnapshotQuery+`WHERE m.id IN (%s)`, sqlPlaceholders(len(mediaIDs))), args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		id, snap, err := scanMediaSnapshot(rows)
		if err != nil {
			return nil, err
		}
		out[id] = snap
	}
	return out, rows.Err()
}

func historyStamp(t time.Time) string { return t.UTC().Format(sqliteTimeLayout) }

func normalizePlayMethod(raw string) string {
	switch raw {
	case "direct", "direct_stream", "transcode", "local":
		return raw
	}
	return "direct"
}

// report applies one heartbeat. Database work happens outside the lock: a slow
// write must not stall every other device's report.
func (t *playbackTracker) report(key [32]byte, userID int, username string, client sessionClient, req PlaybackReport) error {
	t.mu.Lock()
	// Lue sous le verrou : deux signaux rapprochés s'appliquent dans l'ordre de
	// leur heure, sans quoi un instant serait compté deux fois.
	now := t.now()
	entry := t.byKey[key]
	if entry != nil && req.PlayID != "" && entry.replaced == req.PlayID && now.Before(entry.replacedUntil) {
		t.mu.Unlock()
		return nil
	}
	var ended *activePlayback
	// L'arrêt de l'épisode qu'on quitte part après l'envoi de son journal, et
	// peut arriver derrière le début du suivant : il ne ferme que le sien.
	lateStop := req.Event == "stop" && entry != nil && entry.MediaID != req.MediaID
	if entry != nil && !lateStop && (entry.MediaID != req.MediaID || req.Event == "stop") {
		t.countWatchedLocked(entry, now)
		if req.Event == "stop" && entry.MediaID == req.MediaID {
			entry.Position = req.Position
		}
		ended = entry
		delete(t.byKey, key)
		t.changedLocked()
		entry = nil
	}
	t.mu.Unlock()

	if ended != nil {
		finishHistoryRow(ended)
	}
	if req.Event == "stop" {
		return nil
	}

	if entry == nil {
		created, err := t.open(key, userID, username, client, req, now)
		if err != nil {
			return err
		}
		t.mu.Lock()
		if existing := t.byKey[key]; existing != nil && existing.MediaID == req.MediaID {
			// A concurrent report won the race; keep its entry.
			entry = existing
		} else {
			t.jumps++
			created.jump = t.jumps
			// La lecture commence quand elle entre dans la liste : le temps
			// que la base a pris à l'ouvrir n'a pas été regardé.
			created.UpdatedAt = t.now()
			if ended != nil {
				created.playID, created.replaced, created.replacedUntil = ended.playID, ended.replaced, ended.replacedUntil
			}
			t.byKey[key] = created
			t.changedLocked()
			entry = created
		}
		t.mu.Unlock()
	}

	t.mu.Lock()
	now = t.now()
	before := entry.NowPlaying
	if req.PlayID != "" && entry.playID != req.PlayID {
		entry.replaced, entry.replacedUntil = entry.playID, now.Add(playbackReplacedWindow)
		entry.playID = req.PlayID
	}
	// Le temps écoulé se juge sur ce que le signal précédent disait, donc avant
	// que celui-ci ne le remplace.
	expected := entry.positionAt(now)
	t.countWatchedLocked(entry, now)
	moved := t.movePaceLocked(entry, paceOf(req), expected)
	entry.Position = req.Position
	if req.Duration > 0 {
		entry.Duration = req.Duration
	}
	switch {
	case !req.Paused:
		entry.pausedSince = time.Time{}
	case entry.pausedSince.IsZero():
		entry.pausedSince = now
	}
	entry.Paused = req.Paused
	entry.PlayMethod = normalizePlayMethod(req.PlayMethod)
	entry.Quality = cleanClientLabel(req.Quality)
	entry.Address = client.address
	entry.IsLocal = isLocalAddress(client.address)
	if client.device != "" {
		entry.DeviceName = client.device
	}
	if client.client != "" {
		entry.Client = client.client
	}
	if req.Event == "start" {
		t.handOffLocked(key, entry)
	}
	// Ce qui bouge à chaque signal ne change rien à ce qu'on en montre.
	before.Position, before.UpdatedAt, before.Watched = entry.Position, entry.UpdatedAt, entry.Watched
	changed := before != entry.NowPlaying
	if moved || changed {
		t.changedLocked()
	}
	write := changed || req.Event == "start" || now.Sub(entry.writtenAt) >= playbackHistoryEvery
	if write {
		entry.writtenAt = now
	}
	snapshot := *entry
	t.mu.Unlock()

	if !write {
		return nil
	}
	return writeHistoryRow(&snapshot)
}

// countWatchedLocked credits the time since the last report, if the player was
// playing during it. Un lecteur qui annonce une position immobile charge ou
// remplit son tampon : personne ne regarde rien pendant ce temps, et quarante
// secondes de chargement ne font pas une lecture.
func (t *playbackTracker) countWatchedLocked(entry *activePlayback, now time.Time) {
	gap := now.Sub(entry.UpdatedAt)
	still := entry.pace.known && entry.pace.rate == 0
	if !entry.Paused && !still && gap > 0 && gap <= playbackMaxCountedGap {
		// Le reste de l'arrondi passe au signal suivant : arrondir chaque
		// écart à part perdrait tout d'une suite de signaux rapprochés.
		total := entry.watchedPart + gap
		whole := total.Round(time.Second)
		entry.Watched += int(whole / time.Second)
		entry.watchedPart = total - whole
	}
	entry.UpdatedAt = now
}

func (t *playbackTracker) open(key [32]byte, userID int, username string, client sessionClient, req PlaybackReport, now time.Time) (*activePlayback, error) {
	snap, err := loadMediaSnapshot(req.MediaID)
	if err != nil {
		return nil, err
	}
	entry := &activePlayback{
		NowPlaying: NowPlaying{
			SessionID:  fmt.Sprintf("%x", key[:6]),
			UserID:     userID,
			Username:   username,
			DeviceName: client.device,
			Client:     client.client,
			MediaID:    req.MediaID,
			MediaType:  snap.mediaType,
			Title:      snap.title,
			Subtitle:   snap.subtitle,
			ShowTitle:  snap.showTitle,
			PosterURL:  snap.posterURL,
			Duration:   req.Duration,
			StartedAt:  now.UTC(),
			UpdatedAt:  now,
			PlayMethod: normalizePlayMethod(req.PlayMethod),
		},
		showID: snap.showID,
	}

	// Continue a row this device left moments ago: leaving the player to pick
	// a subtitle file, or a server restart, is still the same viewing.
	var startedAt string
	err = database.DB.QueryRow(`
		SELECT id, watched_seconds, CAST(started_at AS TEXT) FROM playback_history
		WHERE user_id = ? AND media_id = ? AND device_name = ? AND ended_at >= ?
		ORDER BY id DESC LIMIT 1`,
		userID, req.MediaID, client.device, historyStamp(now.Add(-playbackResumeWindow)),
	).Scan(&entry.historyID, &entry.Watched, &startedAt)
	if err == nil {
		if started := parseSQLiteTime(startedAt); !started.IsZero() {
			entry.StartedAt = started
		}
		return entry, nil
	}
	if err != sql.ErrNoRows {
		return nil, err
	}

	res, err := database.DB.Exec(`
		INSERT INTO playback_history (user_id, media_id, media_type, title, subtitle, show_id, show_title,
			device_name, client, play_method, started_at, ended_at, position_seconds, duration_seconds)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		userID, req.MediaID, snap.mediaType, snap.title, snap.subtitle, snap.showID, snap.showTitle,
		client.device, client.client, entry.PlayMethod, historyStamp(now), historyStamp(now), req.Position, req.Duration,
	)
	if err != nil {
		return nil, err
	}
	entry.historyID, _ = res.LastInsertId()
	return entry, nil
}

func writeHistoryRow(entry *activePlayback) error {
	if entry.historyID == 0 {
		return nil
	}
	_, err := database.DB.Exec(`
		UPDATE playback_history SET ended_at = ?, watched_seconds = ?, position_seconds = ?,
			duration_seconds = ?, play_method = ?, device_name = CASE WHEN ? != '' THEN ? ELSE device_name END,
			client = CASE WHEN ? != '' THEN ? ELSE client END
		WHERE id = ?`,
		historyStamp(entry.UpdatedAt), entry.Watched, entry.Position, entry.Duration, entry.PlayMethod,
		entry.DeviceName, entry.DeviceName, entry.Client, entry.Client, entry.historyID,
	)
	return err
}

func finishHistoryRow(entry *activePlayback) {
	if err := writeHistoryRow(entry); err != nil {
		log.Printf("Activity: failed to close a history row: %v", err)
		return
	}
	// Sauf quand elle a laissé une erreur derrière elle : voir
	// [playbackHasErrorLog]. Une lecture qui n'a jamais démarré dure zéro
	// seconde, et c'est celle qu'on cherchera dans l'historique.
	if entry.Watched < playbackMinSeconds && !playbackHasErrorLog(entry.historyID) {
		if _, err := database.DB.Exec(`DELETE FROM playback_history WHERE id = ?`, entry.historyID); err != nil {
			log.Printf("Activity: failed to drop a short play: %v", err)
		}
	}
}

// reap closes plays whose device went quiet.
func (t *playbackTracker) reap() {
	now := t.now()
	var ended []*activePlayback
	t.mu.Lock()
	for key, entry := range t.byKey {
		if now.Sub(entry.UpdatedAt) > playbackStaleAfter {
			ended = append(ended, entry)
			delete(t.byKey, key)
		}
	}
	if len(ended) > 0 {
		t.changedLocked()
	}
	t.mu.Unlock()
	for _, entry := range ended {
		finishHistoryRow(entry)
	}
}

func (t *playbackTracker) dropSession(key [32]byte) {
	t.mu.Lock()
	entry := t.byKey[key]
	delete(t.byKey, key)
	if entry != nil {
		t.changedLocked()
	}
	t.mu.Unlock()
	if entry != nil {
		finishHistoryRow(entry)
	}
}

func (t *playbackTracker) list() []NowPlaying {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.listLocked(t.now())
}

func (t *playbackTracker) listLocked(now time.Time) []NowPlaying {
	out := make([]NowPlaying, 0, len(t.byKey))
	for _, entry := range t.byKey {
		if now.Sub(entry.UpdatedAt) > playbackStaleAfter {
			continue
		}
		out = append(out, entry.describe(now))
	}
	sort.Slice(out, func(i, j int) bool { return out[i].StartedAt.Before(out[j].StartedAt) })
	return out
}

func (t *playbackTracker) count() int { return len(t.list()) }

func (t *playbackTracker) titlesBySession() map[[32]byte]string {
	t.mu.Lock()
	defer t.mu.Unlock()
	out := make(map[[32]byte]string, len(t.byKey))
	for key, entry := range t.byKey {
		title := entry.Title
		if entry.ShowTitle != "" {
			title = entry.ShowTitle + " · " + entry.Subtitle
		}
		out[key] = title
	}
	return out
}

// historyIDFor returns the history row this session's live play is writing to.
//
// Vérifie le compte autant que la session : deux jetons ne partagent pas une
// clé, mais le journal d'une lecture est une donnée de séance, et rien ne doit
// pouvoir l'écrire sur celle de quelqu'un d'autre parce qu'une clé aurait été
// devinée.
func (t *playbackTracker) historyIDFor(key [32]byte, userID int) (int64, bool) {
	t.mu.Lock()
	defer t.mu.Unlock()
	entry := t.byKey[key]
	if entry == nil || entry.historyID == 0 || entry.UserID != userID {
		return 0, false
	}
	return entry.historyID, true
}

// RunPlaybackActivity sweeps quiet plays until ctx ends.
func RunPlaybackActivity(ctx context.Context) {
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			playbackActivity.reap()
			stopChildrenOutOfTime()
		}
	}
}

// ReportPlayback receives the player's heartbeat (POST /api/playing).
func ReportPlayback(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var req PlaybackReport
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.MediaID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Rapport de lecture invalide")
		return
	}
	if req.Position < 0 {
		req.Position = 0
	}
	token := bearerToken(r)
	client, _ := sessionClientSnapshot(sessionKey(token))
	if client.address == "" {
		client.address = clientAddress(r)
	}
	var username string
	_ = database.DB.QueryRow(`SELECT username FROM users WHERE id = ?`, userID).Scan(&username)

	if err := playbackActivity.report(sessionKey(token), userID, username, client, req); err != nil {
		if err == sql.ErrNoRows {
			writeJSONError(w, http.StatusNotFound, "Média introuvable")
			return
		}
		log.Printf("ReportPlayback: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListNowPlaying returns the live plays (GET /api/admin/activity, manage_users).
func ListNowPlaying(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, _ int) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(playbackActivity.list())
}

// HistoryEntry is one finished or ongoing play.
type HistoryEntry struct {
	ID         int64     `json:"id"`
	UserID     int       `json:"user_id"`
	Username   string    `json:"username"`
	MediaID    int       `json:"media_id,omitempty"`
	MediaType  string    `json:"media_type"`
	Title      string    `json:"title"`
	Subtitle   string    `json:"subtitle,omitempty"`
	ShowTitle  string    `json:"show_title,omitempty"`
	PosterURL  string    `json:"poster_url,omitempty"`
	DeviceName string    `json:"device_name"`
	Client     string    `json:"client"`
	PlayMethod string    `json:"play_method"`
	StartedAt  time.Time `json:"started_at"`
	EndedAt    time.Time `json:"ended_at"`
	Watched    int       `json:"watched_seconds"`
	Position   int       `json:"position_seconds"`
	Duration   int       `json:"duration_seconds"`
}

func queryHistory(userID int, limit int, beforeID int64) ([]HistoryEntry, error) {
	query := `
		SELECT h.id, h.user_id, COALESCE(u.username, ''), COALESCE(h.media_id, 0), h.media_type, h.title,
		       h.subtitle, h.show_title,
		       COALESCE(NULLIF(show.poster_url, ''), NULLIF(m.poster_url, ''), ''),
		       h.device_name, h.client, h.play_method, CAST(h.started_at AS TEXT), CAST(h.ended_at AS TEXT),
		       h.watched_seconds, h.position_seconds, h.duration_seconds
		FROM playback_history h
		LEFT JOIN users u ON u.id = h.user_id
		LEFT JOIN medias m ON m.id = h.media_id
		LEFT JOIN medias show ON show.id = h.show_id
		WHERE h.watched_seconds >= ?`
	args := []any{playbackMinSeconds}
	if userID > 0 {
		query += ` AND h.user_id = ?`
		args = append(args, userID)
	}
	if beforeID > 0 {
		query += ` AND h.id < ?`
		args = append(args, beforeID)
	}
	query += ` ORDER BY h.id DESC LIMIT ?`
	args = append(args, limit)

	rows, err := database.DB.Query(query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	entries := []HistoryEntry{}
	for rows.Next() {
		var e HistoryEntry
		var started, ended string
		if err := rows.Scan(&e.ID, &e.UserID, &e.Username, &e.MediaID, &e.MediaType, &e.Title, &e.Subtitle,
			&e.ShowTitle, &e.PosterURL, &e.DeviceName, &e.Client, &e.PlayMethod, &started, &ended,
			&e.Watched, &e.Position, &e.Duration); err != nil {
			return nil, err
		}
		e.StartedAt = parseSQLiteTime(started)
		e.EndedAt = parseSQLiteTime(ended)
		entries = append(entries, e)
	}
	return entries, rows.Err()
}

func queryInt(r *http.Request, name string, fallback, min, max int) int {
	value, err := strconv.Atoi(r.URL.Query().Get(name))
	if err != nil {
		return fallback
	}
	if value < min {
		return min
	}
	if value > max {
		return max
	}
	return value
}

// ListPlaybackHistory pages through every play (GET /api/admin/history,
// manage_users). Filters: user_id, before_id, limit.
func ListPlaybackHistory(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	userFilter := queryInt(r, "user_id", 0, 0, 1<<31-1)
	beforeID, _ := strconv.ParseInt(r.URL.Query().Get("before_id"), 10, 64)
	entries, err := queryHistory(userFilter, queryInt(r, "limit", 50, 1, 200), beforeID)
	if err != nil {
		log.Printf("ListPlaybackHistory: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(entries)
}

// ClearPlaybackHistory empties the history (DELETE /api/admin/history,
// manage_users). Plays in progress stay on the dashboard but are no longer
// recorded; the next play of each device starts afresh.
func ClearPlaybackHistory(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, _ int) {
	playbackActivity.mu.Lock()
	for _, entry := range playbackActivity.byKey {
		entry.historyID = 0
	}
	playbackActivity.mu.Unlock()
	if _, err := database.DB.Exec(`DELETE FROM playback_history`); err != nil {
		log.Printf("ClearPlaybackHistory: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
