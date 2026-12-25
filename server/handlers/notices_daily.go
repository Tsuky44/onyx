package handlers

import (
	"context"
	"fmt"
	"log"
	"math"
	"time"

	"project-player/server/database"
	"project-player/server/hoststats"
	"project-player/server/indexer"
	"project-player/server/libraries"
	"project-player/server/mediahub"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/parental"
)

// Ce qui s'annonce à heure fixe, dans le fuseau du serveur (TZ), et la place
// sur les disques.

// rendezvous est une annonce régulière. Chacune part au plus une fois par jour,
// même si le serveur redémarre.
type rendezvous struct {
	key string
	// weekday est nil pour tous les jours.
	weekday *time.Weekday
	hour    int
	run     func(ctx context.Context, now time.Time) error
}

func onDay(day time.Weekday) *time.Weekday { return &day }

var rendezvousList = []rendezvous{
	{key: "forgotten", weekday: onDay(time.Monday), hour: 10, run: noticeForgotten},
	{key: "retro", hour: 11, run: noticeRetro},
	{key: "week", weekday: onDay(time.Friday), hour: 18, run: noticeWeek},
	{key: "files-to-check", hour: 18, run: noticeFilesToCheck},
	{key: "child-week", weekday: onDay(time.Sunday), hour: 19, run: noticeChildWeeks},
	{key: "day", hour: 21, run: noticeDay},
}

// rendezvousGrace : un serveur redémarré peu après l'heure se rattrape ; au-delà,
// il attend la fois suivante.
const rendezvousGrace = 3

func (r rendezvous) due(now time.Time) bool {
	return (r.weekday == nil || now.Weekday() == *r.weekday) && now.Hour() >= r.hour && now.Hour() < r.hour+rendezvousGrace
}

func runDailyNotices(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	disks := time.Time{}
	for {
		now := time.Now()
		for _, r := range rendezvousList {
			if !r.due(now) {
				continue
			}
			// Réservée d'abord : une annonce qui échoue à moitié ne recommence
			// pas chaque minute chez ceux qui l'ont reçue.
			first, err := claimPeriod("rendezvous:"+r.key, now, 20*time.Hour)
			if err == nil && first {
				err = r.run(ctx, now)
			}
			if err != nil {
				log.Printf("notices: %s: %v", r.key, err)
			}
		}
		if now.Sub(disks) >= 30*time.Minute {
			disks = now
			if err := noticeDisks(now); err != nil {
				log.Printf("notices: disques: %v", err)
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// namesShown : une notification nomme quelques titres, pas toute la liste.
const namesShown = 4

func noticeWeek(_ context.Context, now time.Time) error {
	users, err := accountsFor(notify.WeeklyAdditions)
	if err != nil {
		return err
	}
	for _, user := range users {
		limit, err := parental.LimitOf(user.ID)
		if err != nil {
			return err
		}
		// Un film en deux fichiers est un seul film : le numéro TMDB d'abord.
		rows, err := database.DB.Query(`SELECT m.type, m.title, COALESCE(m.poster_url, '') FROM medias m
			WHERE m.type IN ('movie', 'show') AND m.created_at >= ?`+limit.And("m")+`
			  AND NOT EXISTS (SELECT 1 FROM medias old WHERE old.type = m.type AND old.tmdb_id = m.tmdb_id AND old.tmdb_id > 0 AND old.id < m.id)
			ORDER BY m.created_at DESC`, historyStamp(now.AddDate(0, 0, -7)))
		if err != nil {
			return fmt.Errorf("list the week: %w", err)
		}
		movies, shows := 0, 0
		var names []string
		var poster *string
		for rows.Next() {
			var kind models.MediaType
			var title, url string
			if err := rows.Scan(&kind, &title, &url); err != nil {
				rows.Close()
				return fmt.Errorf("scan the week: %w", err)
			}
			if kind == models.TypeMovie {
				movies++
			} else {
				shows++
			}
			if len(names) < namesShown {
				names = append(names, title)
			}
			if poster == nil {
				poster = tmdbPosterPath(url)
			}
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return fmt.Errorf("list the week: %w", err)
		}
		if movies+shows == 0 {
			continue
		}
		notice := notify.Week(movies, shows, names, poster, now)
		notice.UserID = user.ID
		notices.Post(notice)
	}
	return nil
}

// noticeRetro annonce le Rétro une fois par an à ceux qui en ont un.
func noticeRetro(_ context.Context, now time.Time) error {
	season := retroCalendar(now, retroPreview())
	if !season.Open {
		return nil
	}
	users, err := accountsFor(notify.RetroReady)
	if err != nil {
		return err
	}
	for _, user := range users {
		seen, err := retroSeen(user.ID, season.Year)
		if err != nil {
			return err
		}
		key := fmt.Sprintf("retro:%d:%d", season.Year, user.ID)
		_, told, err := readState(key)
		if err != nil {
			return err
		}
		if seen || told {
			continue
		}
		_, offset := now.Zone()
		report, err := computeRetro(user.ID, season.Year, offset/60)
		if err != nil {
			return err
		}
		if err := writeState(key, 1); err != nil {
			return err
		}
		if report.Eligible {
			notice := notify.Retro(season.Year)
			notice.UserID = user.ID
			notices.Post(notice)
		}
	}
	return nil
}

// forgottenAfter : passé ce délai, une demande sans réponse est oubliée.
const forgottenAfter = 3 * 24 * time.Hour

func noticeForgotten(ctx context.Context, now time.Time) error {
	hub := mediaHubClient(mediaHubHTTPClient)
	admins, err := accountsFor(notify.RequestsWaiting)
	if err != nil || !hub.Configured() || len(admins) == 0 {
		return err
	}
	for _, admin := range admins {
		lots, err := hub.Requests(ctx, mediahub.Account{ID: admin.ID, Username: admin.Username}, mediahub.ScopeAll)
		if err != nil {
			return fmt.Errorf("list all requests: %w", err)
		}
		count := 0
		var names []string
		for _, lot := range lots {
			at, err := time.Parse(time.RFC3339, lot.RequestedAt)
			if lot.Status != "pending" || err != nil || now.Sub(at) < forgottenAfter {
				continue
			}
			count++
			if len(names) < namesShown {
				names = append(names, lot.Title)
			}
		}
		if count > 0 {
			notice := notify.Forgotten(count, names, now)
			notice.UserID = admin.ID
			notices.Post(notice)
		}
	}
	return nil
}

// noticeFilesToCheck annonce les fichiers arrivés dans la journée qu'Onyx n'a
// pas reconnus. Les anciens restent dans l'écran : les redire chaque jour
// apprendrait seulement à ne plus lire.
func noticeFilesToCheck(_ context.Context, now time.Time) error {
	identifiable, args := indexer.OutsidePlainLibraries("m.file_path")
	rows, err := database.DB.Query(`SELECT m.title FROM medias m
		WHERE m.type IN ('movie', 'show') AND COALESCE(m.tmdb_id, 0) <= 0 AND m.created_at >= ?`+identifiable+`
		ORDER BY m.created_at DESC`, append([]any{historyStamp(now.AddDate(0, 0, -1))}, args...)...)
	if err != nil {
		return fmt.Errorf("list files to check: %w", err)
	}
	defer rows.Close()
	count := 0
	var names []string
	for rows.Next() {
		var name string
		if err := rows.Scan(&name); err != nil {
			return fmt.Errorf("scan file to check: %w", err)
		}
		count++
		if len(names) < namesShown {
			names = append(names, name)
		}
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("list files to check: %w", err)
	}
	if count > 0 {
		postToAll(notify.ToCheck(count, names), 0)
	}
	return nil
}

func noticeChildWeeks(_ context.Context, now time.Time) error {
	guardians, err := accountsFor(notify.ChildWeek)
	if err != nil {
		return err
	}
	for _, guardian := range guardians {
		for _, child := range guardian.Children {
			watched, names, err := watchedBy(child.ID, now.AddDate(0, 0, -7))
			if err != nil {
				return err
			}
			if watched < time.Minute {
				continue
			}
			notice := notify.ChildReport(child.ID, child.Username, watched, names, now)
			notice.UserID = guardian.ID
			notices.Post(notice)
		}
	}
	return nil
}

// watchedBy rend le temps regardé par un compte depuis since, et ses titres les
// plus regardés. Un épisode compte pour sa série.
func watchedBy(userID int, since time.Time) (time.Duration, []string, error) {
	rows, err := database.DB.Query(`
		SELECT COALESCE(NULLIF(show_title, ''), title) AS name, SUM(watched_seconds) AS seconds
		FROM playback_history WHERE user_id = ? AND started_at >= ?
		GROUP BY name HAVING seconds > 0 ORDER BY seconds DESC`, userID, historyStamp(since))
	if err != nil {
		return 0, nil, fmt.Errorf("history of user %d: %w", userID, err)
	}
	defer rows.Close()
	total := 0
	var names []string
	for rows.Next() {
		var name string
		var seconds int
		if err := rows.Scan(&name, &seconds); err != nil {
			return 0, nil, fmt.Errorf("scan history of user %d: %w", userID, err)
		}
		total += seconds
		if len(names) < namesShown {
			names = append(names, name)
		}
	}
	return time.Duration(total) * time.Second, names, rows.Err()
}

// noticeChildDone annonce aux parents que le temps d'écran vient de finir.
func noticeChildDone(childID int, now time.Time) {
	child, err := LoadUser(childID)
	if err != nil {
		log.Printf("noticeChildDone: %v", err)
		return
	}
	for _, guardian := range child.Guardians {
		notice := notify.ChildDone(childID, child.Username, now)
		notice.UserID = guardian.ID
		notices.Post(notice)
	}
}

func noticeDay(_ context.Context, now time.Time) error {
	start := historyStamp(time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location()))
	var plays, people, additions int
	if err := database.DB.QueryRow(`SELECT COUNT(*), COUNT(DISTINCT user_id) FROM playback_history WHERE started_at >= ?`, start).
		Scan(&plays, &people); err != nil {
		return fmt.Errorf("count plays: %w", err)
	}
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM medias WHERE type IN ('movie', 'show') AND created_at >= ?`, start).
		Scan(&additions); err != nil {
		return fmt.Errorf("count additions: %w", err)
	}
	if plays+additions > 0 {
		postToAll(notify.Summary(plays, people, additions, now), 0)
	}
	return nil
}

const (
	// Un disque est presque plein sous 5 % libres, et sous 100 Go : 5 % d'un
	// disque de 20 To laissent encore passer des centaines de films.
	diskLowFraction = 0.05
	diskLowBytes    = 100 << 30
	// diskReminder : tant qu'il reste plein, il se redit chaque semaine.
	diskReminder = 7 * 24 * time.Hour
)

func noticeDisks(now time.Time) error {
	libs, err := libraries.List()
	if err != nil {
		return err
	}
	paths := []string{database.DataDir()}
	for _, lib := range libs {
		if lib.Path != "" {
			paths = append(paths, lib.Path)
		}
	}
	for _, volume := range hoststats.Volumes(paths) {
		path := volume.Paths[len(volume.Paths)-1]
		key := "disk:" + path
		if !diskIsLow(volume.Disk) {
			// Oublié dès qu'il a de la place : le prochain remplissage est une
			// nouvelle.
			if _, err := database.DB.Exec(`DELETE FROM notification_state WHERE key = ?`, key); err != nil {
				return fmt.Errorf("forget disk: %w", err)
			}
			continue
		}
		first, err := claimPeriod(key, now, diskReminder)
		if err != nil {
			return err
		}
		if first {
			postToAll(notify.Disk(path, clampBytes(volume.FreeBytes), clampBytes(volume.TotalBytes)), 0)
		}
	}
	return nil
}

func diskIsLow(disk hoststats.Disk) bool {
	return disk.FreeBytes < diskLowBytes && 1-disk.UsedFraction() < diskLowFraction
}

func clampBytes(n uint64) int64 {
	if n > math.MaxInt64 {
		return math.MaxInt64
	}
	return int64(n)
}
