package handlers

import (
	"database/sql"
	"fmt"
	"strings"

	"project-player/server/database"
)

// Le détail par séance de « Mes stats » : chaque lecture de la période avec son
// titre, son appareil et son heure. C'est lui qui permet à l'app de croiser les
// filtres (un titre, un genre, des jours, une heure) et de colorer chaque barre
// par titre sans redemander quoi que ce soit au serveur.
// Voir l'ADR 2027-01-02-fytroz-mes-stats-en-mosaique.

// sessionClock est l'heure murale de l'appareil, sans fuseau : l'app range une
// séance dans un jour et une heure, elle ne la convertit pas.
const sessionClock = "2006-01-02T15:04:05"

// viewingSessions range les titres et les appareils à part : une année de
// lectures ne répète pas mille fois la même affiche.
type viewingSessions struct {
	Titles  []sessionTitle  `json:"titles"`
	Devices []sessionDevice `json:"devices"`
	// Plays remonte une période plus tôt que les autres chiffres (sauf depuis le
	// début), pour comparer avec la période d'avant sous n'importe quel filtre.
	Plays []sessionPlay `json:"plays"`
}

type sessionTitle struct {
	// ID est la fiche à ouvrir ; absent quand le titre a quitté le catalogue.
	ID        int    `json:"id,omitempty"`
	Title     string `json:"title"`
	Movie     bool   `json:"movie"`
	PosterURL string `json:"poster_url,omitempty"`
	Year      int    `json:"year,omitempty"`
	Genres    []int  `json:"genres,omitempty"`
	// L'avancement d'une série, puis celui d'un film commencé et pas fini.
	EpisodesSeen  int `json:"episodes_seen,omitempty"`
	EpisodesTotal int `json:"episodes_total,omitempty"`
	Percent       int `json:"percent,omitempty"`
}

type sessionDevice struct {
	Name   string `json:"name"`
	Client string `json:"client,omitempty"`
}

type sessionPlay struct {
	Title  int `json:"title"`  // rang dans titles
	Device int `json:"device"` // rang dans devices
	// Media distingue deux épisodes d'une série ; négatif quand le fichier a
	// quitté le catalogue.
	Media   int    `json:"media"`
	At      string `json:"at"`
	Watched int    `json:"watched_seconds"`
}

func (q personalQuery) sessionsSince(allTime bool) string {
	if allTime {
		return q.window.since
	}
	return historyStamp(q.window.firstDay.AddDate(0, 0, -q.window.days))
}

func loadSessions(q personalQuery, p *PersonalStats) error {
	since := q.sessionsSince(p.AllTime)
	rows, err := database.DB.Query(`
		SELECT COALESCE(h.media_id, 0), h.media_type, h.title, COALESCE(h.show_id, 0), COALESCE(h.show_title, ''),
		       COALESCE(h.device_name, ''), COALESCE(h.client, ''), h.started_at, h.watched_seconds
		FROM playback_history h
		WHERE h.user_id = ? AND h.watched_seconds >= ? AND h.started_at >= ?
		ORDER BY h.started_at, h.id`, q.userID, playbackMinSeconds, since)
	if err != nil {
		return fmt.Errorf("sessions: %w", err)
	}
	defer rows.Close()

	out := &viewingSessions{Titles: []sessionTitle{}, Devices: []sessionDevice{}, Plays: []sessionPlay{}}
	titles, devices, gone := map[string]int{}, map[string]int{}, map[string]int{}
	zone := q.window.today.Location()
	for rows.Next() {
		var mediaID, showID, watched int
		var mediaType, title, showTitle, device, client string
		var started sql.NullString
		if err := rows.Scan(&mediaID, &mediaType, &title, &showID, &showTitle, &device, &client, &started, &watched); err != nil {
			return fmt.Errorf("scan session: %w", err)
		}

		// Même regroupement que top_media : une série par son nom, un film par
		// sa fiche.
		key, entry := "", sessionTitle{}
		switch {
		case mediaType == "episode" && showTitle != "":
			key, entry = "show:"+showTitle, sessionTitle{ID: showID, Title: showTitle}
		case mediaID > 0:
			key, entry = fmt.Sprintf("media:%d", mediaID), sessionTitle{ID: mediaID, Title: title, Movie: mediaType == "movie"}
		default:
			key, entry = "media:"+title, sessionTitle{Title: title, Movie: mediaType == "movie"}
		}
		t, known := titles[key]
		if !known {
			t = len(out.Titles)
			titles[key] = t
			out.Titles = append(out.Titles, entry)
		} else if entry.ID > 0 {
			// Une série effacée puis remise change de numéro : le dernier vaut.
			out.Titles[t].ID = entry.ID
		}

		name := device
		if name == "" {
			name = "\x00" + clientWithoutVersion(client)
		}
		d, known := devices[name]
		if !known {
			d = len(out.Devices)
			devices[name] = d
			out.Devices = append(out.Devices, sessionDevice{Name: device})
		}
		out.Devices[d].Client = clientWithoutVersion(client)

		if mediaID == 0 {
			label := key + "\x00" + title
			if gone[label] == 0 {
				gone[label] = -(len(gone) + 1)
			}
			mediaID = gone[label]
		}
		out.Plays = append(out.Plays, sessionPlay{
			Title: t, Device: d, Media: mediaID, Watched: watched,
			At: scanSQLiteTime(started).In(zone).Format(sessionClock),
		})
	}
	if err := rows.Err(); err != nil {
		return err
	}
	rows.Close()

	if err := describeSessionTitles(q, since, out.Titles); err != nil {
		return err
	}
	for i := range out.Titles {
		t := &out.Titles[i]
		if show, ok := p.progress.shows[t.ID]; ok && !t.Movie {
			t.EpisodesSeen, t.EpisodesTotal = show.EpisodesSeen, show.EpisodesTotal
		}
		if t.Movie {
			t.Percent = p.progress.movies[t.ID]
		}
	}
	p.Sessions = out
	return nil
}

// describeSessionTitles ajoute ce que le catalogue sait de chaque titre :
// affiche, année, genres. Deux requêtes pour tous, pas une par titre. Un
// numéro que le catalogue ne connaît plus est retiré : il n'y a rien à ouvrir.
func describeSessionTitles(q personalQuery, since string, titles []sessionTitle) error {
	watched := `(SELECT ` + titleIDSQL + ` FROM playback_history h
		WHERE h.user_id = ? AND h.watched_seconds >= ? AND h.started_at >= ?)`
	args := []any{q.userID, playbackMinSeconds, since}

	type card struct {
		poster string
		year   int
		genres []int
	}
	cards := map[int]*card{}
	rows, err := database.DB.Query(`
		SELECT t.id, COALESCE(t.poster_url, ''),
		       CASE WHEN t.release_date GLOB '[12][0-9][0-9][0-9]*' THEN CAST(substr(t.release_date, 1, 4) AS INTEGER) ELSE 0 END
		FROM medias t WHERE t.id IN `+watched, args...)
	if err != nil {
		return fmt.Errorf("session titles: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var id int
		c := &card{}
		if err := rows.Scan(&id, &c.poster, &c.year); err != nil {
			return fmt.Errorf("scan session title: %w", err)
		}
		cards[id] = c
	}
	if err := rows.Err(); err != nil {
		return err
	}
	rows.Close()

	genres, err := database.DB.Query(`
		SELECT g.media_id, g.genre_id FROM media_genres g
		WHERE g.media_id IN `+watched+` ORDER BY g.media_id, g.genre_id`, args...)
	if err != nil {
		return fmt.Errorf("session genres: %w", err)
	}
	defer genres.Close()
	for genres.Next() {
		var id, genreID int
		if err := genres.Scan(&id, &genreID); err != nil {
			return fmt.Errorf("scan session genre: %w", err)
		}
		if c := cards[id]; c != nil {
			c.genres = appendFoldedGenre(c.genres, genreID)
		}
	}
	if err := genres.Err(); err != nil {
		return err
	}

	for i := range titles {
		c := cards[titles[i].ID]
		if c == nil {
			titles[i].ID = 0
			continue
		}
		titles[i].PosterURL, titles[i].Year, titles[i].Genres = c.poster, c.year, c.genres
	}
	return nil
}

// appendFoldedGenre ajoute un genre, replié sur ceux des films (tvGenreFold),
// sans doublon : un titre rangé deux fois en science-fiction n'y compte qu'une
// fois.
func appendFoldedGenre(genres []int, genreID int) []int {
	targets, folded := tvGenreFold[genreID]
	if !folded {
		targets = []int{genreID}
	}
next:
	for _, id := range targets {
		for _, have := range genres {
			if have == id {
				continue next
			}
		}
		genres = append(genres, id)
	}
	return genres
}

// clientWithoutVersion : « Android TV 1.4.2 » → « Android TV ».
func clientWithoutVersion(client string) string {
	fields := strings.Fields(client)
	if len(fields) > 1 {
		last := fields[len(fields)-1]
		if last[0] >= '0' && last[0] <= '9' {
			return strings.Join(fields[:len(fields)-1], " ")
		}
	}
	return client
}
