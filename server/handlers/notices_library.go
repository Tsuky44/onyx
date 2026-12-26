package handlers

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log"
	"slices"
	"time"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/parental"
	"project-player/server/safego"
	"project-player/server/sharelinks"
)

// Ce qui arrive dans la bibliothèque : un épisode d'une série suivie, un titre
// attendu dans une liste. Et ce qui s'y fait à plusieurs : listes et liens.

const (
	libraryNoticeInterval = time.Minute
	// librarySettle laisse l'indexeur lire la fiche TMDB d'un fichier tout juste
	// arrivé, et les autres épisodes d'une même saison le rejoindre.
	librarySettle = 3 * time.Minute
	libraryCursor = "library-cursor"
	// libraryBatch borne un tour : une bibliothèque entière ajoutée d'un coup
	// se traite en plusieurs.
	libraryBatch = 500
)

func runLibraryNotices(ctx context.Context) {
	ticker := time.NewTicker(libraryNoticeInterval)
	defer ticker.Stop()
	for {
		if err := checkLibrary(time.Now()); err != nil {
			log.Printf("notices: bibliothèque: %v", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// arrived est un fichier que la bibliothèque vient de recevoir.
type arrived struct {
	id      int
	kind    models.MediaType
	title   string
	poster  string
	tmdbID  int
	aired   string
	season  int
	episode int
	showID  int
	at      time.Time
}

// checkLibrary annonce ce qui est arrivé depuis le tour d'avant. Le premier
// tour pose le curseur sans rien annoncer.
func checkLibrary(now time.Time) error {
	cursor, known, err := readState(libraryCursor)
	if err != nil {
		return err
	}
	if !known {
		return database.DB.QueryRow(`INSERT INTO notification_state (key, value)
			SELECT ?, COALESCE(MAX(id), 0) FROM medias RETURNING value`, libraryCursor).Scan(&cursor)
	}
	fresh, err := arrivedSince(cursor)
	if err != nil {
		return err
	}
	episodes := map[int][]arrived{}
	last := cursor
	for _, media := range fresh {
		// Le premier fichier trop récent arrête le tour : le curseur ne revient
		// pas en arrière.
		if now.Sub(media.at) < librarySettle {
			break
		}
		last = media.id
		switch media.kind {
		case models.TypeEpisode:
			episodes[media.showID] = append(episodes[media.showID], media)
		case models.TypeMovie, models.TypeShow:
			if err := noticeListArrival(media); err != nil {
				return err
			}
		}
	}
	for showID, batch := range episodes {
		if err := noticeEpisodes(showID, batch, now); err != nil {
			return err
		}
	}
	if last == cursor {
		return nil
	}
	return writeState(libraryCursor, last)
}

func readState(key string) (int, bool, error) {
	var value int
	err := database.DB.QueryRow(`SELECT value FROM notification_state WHERE key = ?`, key).Scan(&value)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, false, nil
	}
	if err != nil {
		return 0, false, fmt.Errorf("read state %s: %w", key, err)
	}
	return value, true, nil
}

func writeState(key string, value int) error {
	if _, err := database.DB.Exec(`INSERT INTO notification_state (key, value) VALUES (?, ?)
		ON CONFLICT (key) DO UPDATE SET value = excluded.value`, key, value); err != nil {
		return fmt.Errorf("write state %s: %w", key, err)
	}
	return nil
}

func arrivedSince(cursor int) ([]arrived, error) {
	rows, err := database.DB.Query(`
		SELECT m.id, m.type, m.title, COALESCE(m.poster_url, ''), COALESCE(m.tmdb_id, 0), COALESCE(m.release_date, ''),
		       COALESCE(NULLIF(m.season_number, 0), season.season_number, 0), COALESCE(m.episode_number, 0),
		       COALESCE(season.parent_id, 0), CAST(m.created_at AS TEXT)
		FROM medias m LEFT JOIN medias season ON season.id = m.parent_id AND season.type = 'season'
		WHERE m.id > ? ORDER BY m.id LIMIT ?`, cursor, libraryBatch)
	if err != nil {
		return nil, fmt.Errorf("list arrivals: %w", err)
	}
	defer rows.Close()
	var out []arrived
	for rows.Next() {
		var a arrived
		var at sql.NullString
		if err := rows.Scan(&a.id, &a.kind, &a.title, &a.poster, &a.tmdbID, &a.aired, &a.season, &a.episode, &a.showID, &at); err != nil {
			return nil, fmt.Errorf("scan arrival: %w", err)
		}
		a.at = scanSQLiteTime(at)
		out = append(out, a)
	}
	return out, rows.Err()
}

// noticeEpisodes annonce les épisodes d'une série aux comptes qui la suivent.
// Une vieille saison ajoutée d'un coup n'est pas une sortie : seuls comptent
// les épisodes diffusés autour de leur arrivée, comme pour l'étiquette
// « Nouvel épisode » de l'accueil (new_episode.go).
func noticeEpisodes(showID int, batch []arrived, now time.Time) error {
	batch = slices.DeleteFunc(batch, func(a arrived) bool {
		air, ok := parseAirDate(a.aired)
		return !ok || a.at.Sub(air).Abs() > newEpisodeAirMargin
	})
	if showID == 0 || len(batch) == 0 {
		return nil
	}
	show := notify.Title{MediaType: "tv"}
	var poster string
	if err := database.DB.QueryRow(`SELECT title, COALESCE(tmdb_id, 0), COALESCE(poster_url, '') FROM medias WHERE id = ?`, showID).
		Scan(&show.Name, &show.TMDBID, &poster); err != nil {
		return fmt.Errorf("load show %d: %w", showID, err)
	}
	show.PosterPath = tmdbPosterPath(poster)
	latest := slices.MaxFunc(batch, func(a, b arrived) int {
		if a.season != b.season {
			return a.season - b.season
		}
		return a.episode - b.episode
	})
	followers, err := showFollowers(showID, show.TMDBID, now)
	if err != nil {
		return err
	}
	for _, userID := range followers {
		visible, err := mayWatch(userID, showID)
		if err != nil {
			return err
		}
		if visible {
			notice := notify.Episodes(show, showID, latest.season, latest.episode, len(batch), latest.title)
			notice.UserID = userID
			notices.Post(notice)
		}
	}
	return nil
}

// showFollowers rend les comptes qui suivent la série : ils en ont regardé un
// épisode dans l'année, ou l'ont ajoutée à leur calendrier. Celui qui l'en a
// retirée ne la suit plus.
func showFollowers(showID, tmdbID int, now time.Time) ([]int, error) {
	rows, err := database.DB.Query(`
		SELECT u.id FROM users u
		WHERE NOT EXISTS (SELECT 1 FROM calendar_follows f WHERE f.user_id = u.id AND f.tmdb_id = ?1 AND f.followed = 0)
		  AND (EXISTS (SELECT 1 FROM calendar_follows f WHERE f.user_id = u.id AND f.tmdb_id = ?1 AND f.followed = 1)
		    OR EXISTS (SELECT 1 FROM progressions p
		        JOIN medias ep ON ep.id = p.media_id AND ep.type = 'episode'
		        JOIN medias season ON season.id = ep.parent_id
		        WHERE p.user_id = u.id AND season.parent_id = ?2 AND p.updated_at >= ?3))`,
		tmdbID, showID, now.Add(-calendarWatchingWindow).UTC().Format("2006-01-02"))
	if err != nil {
		return nil, fmt.Errorf("list followers of show %d: %w", showID, err)
	}
	return scanIDs(rows)
}

func scanIDs(rows *sql.Rows) ([]int, error) {
	defer rows.Close()
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan account: %w", err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func mayWatch(userID, mediaID int) (bool, error) {
	limit, err := parental.LimitOf(userID)
	if err != nil {
		return false, err
	}
	return limit.Allows(mediaID)
}

// noticeListArrival annonce un titre à ceux qui l'attendaient dans une liste. Un
// second fichier du même titre n'est pas une arrivée, et celui qui l'a demandé
// l'apprend déjà par sa demande.
func noticeListArrival(media arrived) error {
	if media.tmdbID == 0 {
		return nil
	}
	var had bool
	if err := database.DB.QueryRow(`SELECT EXISTS (SELECT 1 FROM medias WHERE type = ? AND tmdb_id = ? AND id < ?)`,
		media.kind, media.tmdbID, media.id).Scan(&had); err != nil {
		return fmt.Errorf("find earlier file: %w", err)
	}
	if had {
		return nil
	}
	title := notify.Title{Name: media.title, MediaType: companionMediaType(string(media.kind)), TMDBID: media.tmdbID,
		PosterPath: tmdbPosterPath(media.poster)}
	rows, err := database.DB.Query(`
		SELECT reader.user_id, list.name, list.kind = 'watch_later' FROM watch_list_items item
		JOIN watch_lists list ON list.id = item.list_id
		JOIN (SELECT id AS list_id, owner_id AS user_id FROM watch_lists
		      UNION SELECT list_id, user_id FROM watch_list_members) reader ON reader.list_id = list.id
		WHERE item.media_type = ? AND item.tmdb_id = ?
		GROUP BY reader.user_id`, media.kind, media.tmdbID)
	if err != nil {
		return fmt.Errorf("list who waits for %d: %w", media.tmdbID, err)
	}
	type waiter struct {
		userID     int
		list       string
		watchLater bool
	}
	var waiters []waiter
	for rows.Next() {
		var w waiter
		if err := rows.Scan(&w.userID, &w.list, &w.watchLater); err != nil {
			rows.Close()
			return fmt.Errorf("scan who waits: %w", err)
		}
		waiters = append(waiters, w)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return fmt.Errorf("list who waits for %d: %w", media.tmdbID, err)
	}
	for _, w := range waiters {
		_, _, asked, err := notices.Last(w.userID, title.Thread())
		if err != nil {
			return err
		}
		visible, err := mayWatch(w.userID, media.id)
		if err != nil {
			return err
		}
		if asked || !visible {
			continue
		}
		notice := notify.Arrival(title, w.list, w.watchLater)
		notice.UserID = w.userID
		notices.Post(notice)
	}
	return nil
}

// noticeListChanged annonce des titres ajoutés aux autres comptes d'une liste.
func noticeListChanged(actorID, listID int, titles []string, only *models.WatchListItem) {
	titles = slices.DeleteFunc(titles, func(title string) bool { return title == "" })
	if len(titles) == 0 {
		return
	}
	go safego.Run("handlers.noticeListChanged", func() {
		actor, name, readers, err := listReaders(actorID, listID)
		if err != nil {
			log.Printf("noticeListChanged: %v", err)
			return
		}
		var title *notify.Title
		if only != nil {
			title = &notify.Title{MediaType: companionMediaType(only.MediaType), TMDBID: only.TMDBID, PosterPath: tmdbPosterPath(only.PosterURL)}
		}
		for _, reader := range readers {
			limit, err := parental.LimitOf(reader)
			if err != nil {
				log.Printf("noticeListChanged: %v", err)
				return
			}
			// Un profil enfant pourrait y lire un titre qui n'est pas de son âge.
			if limit.Restricted() {
				continue
			}
			notice := notify.Additions(actor, listID, name, titles, title)
			notice.UserID = reader
			notices.Post(notice)
		}
	})
}

// listReaders rend le nom de l'auteur, celui de la liste, et les autres comptes
// qui la voient parce qu'elle est à eux ou qu'ils y sont invités.
func listReaders(actorID, listID int) (actor, name string, readers []int, err error) {
	if err := database.DB.QueryRow(`SELECT u.username, l.name FROM users u, watch_lists l WHERE u.id = ? AND l.id = ?`,
		actorID, listID).Scan(&actor, &name); err != nil {
		return "", "", nil, fmt.Errorf("load list %d: %w", listID, err)
	}
	rows, err := database.DB.Query(`SELECT user_id FROM (
			SELECT owner_id AS user_id FROM watch_lists WHERE id = ?1
			UNION SELECT user_id FROM watch_list_members WHERE list_id = ?1) WHERE user_id != ?2`, listID, actorID)
	if err != nil {
		return "", "", nil, fmt.Errorf("list readers of %d: %w", listID, err)
	}
	readers, err = scanIDs(rows)
	return actor, name, readers, err
}

// noticeListShared annonce une liste à celui qu'on vient d'y inviter.
func noticeListShared(actorID, listID, memberID int) {
	actor, name, _, err := listReaders(actorID, listID)
	if err != nil {
		log.Printf("noticeListShared: %v", err)
		return
	}
	notice := notify.Shared(actor, listID, name)
	notice.UserID = memberID
	notices.Post(notice)
}

// noticeShareOpened annonce un lien ouvert à celui qui l'a créé.
func noticeShareOpened(share sharelinks.Share) {
	var title string
	if err := database.DB.QueryRow(`SELECT title FROM medias WHERE id = ?`, share.MediaID).Scan(&title); err != nil {
		log.Printf("noticeShareOpened: %v", err)
		return
	}
	notice := notify.LinkOpened(share.ID, title, share.Views)
	notice.UserID = share.CreatedBy
	notices.Post(notice)
}
