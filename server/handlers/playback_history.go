package handlers

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"project-player/server/database"
	"project-player/server/titleindex"

	"github.com/julienschmidt/httprouter"
)

// Ce qui a été regardé, relu par qui administre le serveur : la liste et ses
// filtres, et ce que le serveur sait d'un titre. activity.go tient les lignes,
// ce fichier ne fait que les lire (ADR
// 2027-01-02-fytroz-l-historique-en-fiche-et-liste).

// HistoryEntry is one finished or ongoing play.
type HistoryEntry struct {
	ID       int64  `json:"id"`
	UserID   int    `json:"user_id"`
	Username string `json:"username"`
	MediaID  int    `json:"media_id,omitempty"`
	// ShowID est la série d'un épisode, absente quand elle n'est plus dans la
	// bibliothèque : l'app n'ouvre que ce qui existe encore.
	ShowID    int    `json:"show_id,omitempty"`
	MediaType string `json:"media_type"`
	Title     string `json:"title"`
	Subtitle  string `json:"subtitle,omitempty"`
	ShowTitle string `json:"show_title,omitempty"`
	PosterURL string `json:"poster_url,omitempty"`
	// StillURL est la vignette de l'épisode, quand il en a une à lui.
	StillURL   string    `json:"still_url,omitempty"`
	DeviceName string    `json:"device_name"`
	Client     string    `json:"client"`
	PlayMethod string    `json:"play_method"`
	StartedAt  time.Time `json:"started_at"`
	EndedAt    time.Time `json:"ended_at"`
	Watched    int       `json:"watched_seconds"`
	Position   int       `json:"position_seconds"`
	Duration   int       `json:"duration_seconds"`
	// Active : cet appareil lit encore, l'arrêt n'est pas connu.
	Active bool `json:"active,omitempty"`
	// HasError : le lecteur a écrit au moins une erreur.
	HasError bool `json:"has_error,omitempty"`
	// Buffering est le nombre de coupures, absent quand rien n'a été mesuré :
	// « aucune coupure » et « on ne sait pas » ne se disent pas pareil.
	Buffering *int `json:"buffering_events,omitempty"`
}

// historyFilter est ce qu'on garde de l'historique. Une valeur nulle ne filtre
// pas.
type historyFilter struct {
	UserID int
	Since  time.Time
	Device string
	Method string
	// Query cherche dans les titres, sans tenir compte des accents.
	Query string
	// Issues ne garde que les lectures en erreur ou coupées.
	Issues bool
	// Failures ajoute les lectures trop courtes pour compter, mais gardées
	// parce qu'elles ont laissé une erreur (finishHistoryRow).
	Failures bool
}

const historyIssue = `(h.has_error = 1 OR COALESCE(h.buffering_events, 0) > 0)`

// where rend la clause et ses arguments, pour une requête sur
// « playback_history h ».
func (f historyFilter) where() (string, []any, error) {
	clause := ` WHERE h.watched_seconds >= ?`
	if f.Failures {
		clause = ` WHERE (h.watched_seconds >= ? OR h.has_error = 1)`
	}
	args := []any{playbackMinSeconds}
	add := func(condition string, values ...any) {
		clause += ` AND ` + condition
		args = append(args, values...)
	}
	if f.UserID > 0 {
		add(`h.user_id = ?`, f.UserID)
	}
	if !f.Since.IsZero() {
		add(`h.started_at >= ?`, historyStamp(f.Since))
	}
	if f.Device != "" {
		add(`h.device_name = ?`, f.Device)
	}
	if f.Method != "" {
		add(`h.play_method = ?`, f.Method)
	}
	if f.Issues {
		add(historyIssue)
	}
	if strings.TrimSpace(f.Query) != "" {
		titles, err := historyTitlesMatching(f.Query)
		if err != nil {
			return "", nil, err
		}
		add(`(h.title IN (SELECT value FROM json_each(?)) OR h.show_title IN (SELECT value FROM json_each(?)))`,
			titles, titles)
	}
	return clause, args, nil
}

// historyTitlesMatching rend, en tableau JSON, les titres de l'historique qui
// contiennent tous les mots cherchés.
//
// Comparés en Go : le LIKE de SQLite ne replie ni les accents ni les
// majuscules accentuées, et « amelie » ne trouvait pas « Amélie ».
func historyTitlesMatching(query string) (string, error) {
	words := strings.Fields(titleindex.Fold(query))
	rows, err := database.DB.Query(
		`SELECT title FROM playback_history UNION SELECT show_title FROM playback_history WHERE show_title != ''`)
	if err != nil {
		return "", fmt.Errorf("history titles: %w", err)
	}
	defer rows.Close()
	matches := []string{}
	for rows.Next() {
		var title string
		if err := rows.Scan(&title); err != nil {
			return "", fmt.Errorf("history titles: %w", err)
		}
		if containsAllWords(titleindex.Fold(title), words) {
			matches = append(matches, title)
		}
	}
	if err := rows.Err(); err != nil {
		return "", fmt.Errorf("history titles: %w", err)
	}
	encoded, err := json.Marshal(matches)
	return string(encoded), err
}

func containsAllWords(text string, words []string) bool {
	for _, word := range words {
		if !strings.Contains(text, word) {
			return false
		}
	}
	return len(words) > 0
}

func queryHistory(filter historyFilter, limit int, beforeID int64) ([]HistoryEntry, error) {
	where, args, err := filter.where()
	if err != nil {
		return nil, err
	}
	if beforeID > 0 {
		where += ` AND h.id < ?`
		args = append(args, beforeID)
	}
	args = append(args, limit)

	rows, err := database.DB.Query(`
		SELECT h.id, h.user_id, COALESCE(u.username, ''), COALESCE(m.id, 0), COALESCE(show.id, 0),
		       h.media_type, h.title, h.subtitle, h.show_title,
		       COALESCE(NULLIF(show.poster_url, ''), NULLIF(m.poster_url, ''), ''),
		       CASE WHEN m.type = 'episode' AND COALESCE(m.poster_url, '') != COALESCE(show.poster_url, '')
		            THEN COALESCE(m.poster_url, '') ELSE '' END,
		       h.device_name, h.client, h.play_method, CAST(h.started_at AS TEXT), CAST(h.ended_at AS TEXT),
		       h.watched_seconds, h.position_seconds, h.duration_seconds, h.has_error, h.buffering_events
		FROM playback_history h
		LEFT JOIN users u ON u.id = h.user_id
		LEFT JOIN medias m ON m.id = h.media_id
		LEFT JOIN medias show ON show.id = h.show_id`+where+`
		ORDER BY h.id DESC LIMIT ?`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	active := playbackActivity.activeHistoryIDs()
	entries := []HistoryEntry{}
	for rows.Next() {
		var e HistoryEntry
		var started, ended string
		var buffering sql.NullInt64
		if err := rows.Scan(&e.ID, &e.UserID, &e.Username, &e.MediaID, &e.ShowID, &e.MediaType, &e.Title,
			&e.Subtitle, &e.ShowTitle, &e.PosterURL, &e.StillURL, &e.DeviceName, &e.Client, &e.PlayMethod,
			&started, &ended, &e.Watched, &e.Position, &e.Duration, &e.HasError, &buffering); err != nil {
			return nil, err
		}
		e.StartedAt = parseSQLiteTime(started)
		e.EndedAt = parseSQLiteTime(ended)
		e.Active = active[e.ID]
		if buffering.Valid {
			count := int(buffering.Int64)
			e.Buffering = &count
		}
		entries = append(entries, e)
	}
	return entries, rows.Err()
}

// activeHistoryIDs rend les lignes que des lecteurs alimentent en ce moment.
func (t *playbackTracker) activeHistoryIDs() map[int64]bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	ids := make(map[int64]bool, len(t.byKey))
	now := t.now()
	for _, entry := range t.byKey {
		if entry.historyID != 0 && now.Sub(entry.UpdatedAt) <= playbackStaleAfter {
			ids[entry.historyID] = true
		}
	}
	return ids
}

// readHistoryFilter lit les filtres d'une adresse. ok est faux, et la réponse
// déjà écrite, quand la date de « since » est illisible : l'ignorer montrerait
// tout l'historique sous le nom d'une période.
func readHistoryFilter(w http.ResponseWriter, r *http.Request) (filter historyFilter, ok bool) {
	q := r.URL.Query()
	filter = historyFilter{
		UserID:   queryInt(r, "user_id", 0, 0, 1<<31-1),
		Device:   q.Get("device"),
		Method:   q.Get("method"),
		Query:    q.Get("q"),
		Issues:   q.Get("issues") == "1",
		Failures: true,
	}
	if raw := q.Get("since"); raw != "" {
		since, err := time.Parse(time.RFC3339, raw)
		if err != nil {
			writeJSONError(w, http.StatusBadRequest, "Paramètre « since » invalide")
			return filter, false
		}
		filter.Since = since
	}
	return filter, true
}

// ListPlaybackHistory pages through every play (GET /api/admin/history,
// manage_users). Filters: user_id, since, device, method, q, issues, before_id,
// limit.
func ListPlaybackHistory(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	filter, ok := readHistoryFilter(w, r)
	if !ok {
		return
	}
	beforeID, _ := strconv.ParseInt(r.URL.Query().Get("before_id"), 10, 64)
	entries, err := queryHistory(filter, queryInt(r, "limit", 50, 1, 200), beforeID)
	if err != nil {
		log.Printf("ListPlaybackHistory: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(entries)
}

// historyFacets est ce que la barre de filtres propose.
type historyFacets struct {
	// Devices : les appareils qui ont lu sous les autres filtres, le plus
	// utilisé d'abord.
	Devices []string `json:"devices"`
	// Issues : combien de lectures « À problème » garderait.
	Issues int `json:"issues"`
}

// GetHistoryFilters dit quoi proposer dans les filtres de l'historique
// (GET /api/admin/history-filters, manage_users). Mêmes paramètres que la
// liste.
//
// Hors de `/api/admin/history/` : `:id` y occupe déjà le segment.
func GetHistoryFilters(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	filter, ok := readHistoryFilter(w, r)
	if !ok {
		return
	}
	facets, err := loadHistoryFacets(filter)
	if err != nil {
		log.Printf("GetHistoryFilters: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(facets)
}

func loadHistoryFacets(filter historyFilter) (historyFacets, error) {
	facets := historyFacets{Devices: []string{}}

	issues := filter
	issues.Issues = true
	where, args, err := issues.where()
	if err != nil {
		return facets, err
	}
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM playback_history h`+where, args...).
		Scan(&facets.Issues); err != nil {
		return facets, fmt.Errorf("history issues: %w", err)
	}

	// Sans l'appareil choisi, sinon le menu ne proposerait plus que lui.
	devices := filter
	devices.Device = ""
	where, args, err = devices.where()
	if err != nil {
		return facets, err
	}
	rows, err := database.DB.Query(`SELECT h.device_name FROM playback_history h`+where+`
		AND h.device_name != '' GROUP BY h.device_name ORDER BY COUNT(*) DESC, h.device_name`, args...)
	if err != nil {
		return facets, fmt.Errorf("history devices: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var name string
		if err := rows.Scan(&name); err != nil {
			return facets, fmt.Errorf("history devices: %w", err)
		}
		facets.Devices = append(facets.Devices, name)
	}
	return facets, rows.Err()
}

// historyTitleStats est ce que le serveur sait du titre d'une lecture : la
// série entière pour un épisode, tous comptes confondus.
type historyTitleStats struct {
	Users   int `json:"users"`
	Plays   int `json:"plays"`
	Watched int `json:"watched_seconds"`
}

// GetHistoryTitleStats compte les lectures du titre d'une ligne d'historique
// (GET /api/admin/history/:id/title, manage_users).
func GetHistoryTitleStats(w http.ResponseWriter, _ *http.Request, ps httprouter.Params, _ int) {
	historyID, err := strconv.ParseInt(ps.ByName("id"), 10, 64)
	if err != nil || historyID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant d’historique invalide")
		return
	}
	stats, err := loadHistoryTitleStats(historyID)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSONError(w, http.StatusNotFound, "Lecture introuvable")
		return
	}
	if err != nil {
		log.Printf("GetHistoryTitleStats: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(stats)
}

func loadHistoryTitleStats(historyID int64) (historyTitleStats, error) {
	var stats historyTitleStats
	var showID, mediaID sql.NullInt64
	var mediaType, title, showTitle string
	if err := database.DB.QueryRow(
		`SELECT show_id, media_id, media_type, title, show_title FROM playback_history WHERE id = ?`, historyID,
	).Scan(&showID, &mediaID, &mediaType, &title, &showTitle); err != nil {
		return stats, err
	}

	// Un titre retiré de la bibliothèque n'a plus d'identifiant : son nom,
	// figé au moment de la lecture, le retrouve.
	var match string
	var args []any
	switch {
	case showID.Valid:
		match, args = `show_id = ?`, []any{showID.Int64}
	case showTitle != "":
		match, args = `show_title = ?`, []any{showTitle}
	case mediaID.Valid:
		match, args = `media_id = ?`, []any{mediaID.Int64}
	default:
		match, args = `media_type = ? AND title = ? AND show_title = ''`, []any{mediaType, title}
	}
	err := database.DB.QueryRow(`
		SELECT COUNT(DISTINCT user_id), COUNT(*), COALESCE(SUM(watched_seconds), 0)
		FROM playback_history WHERE watched_seconds >= ? AND `+match,
		append([]any{playbackMinSeconds}, args...)...,
	).Scan(&stats.Users, &stats.Plays, &stats.Watched)
	return stats, err
}
