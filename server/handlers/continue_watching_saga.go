package handlers

import (
	"database/sql"
	"fmt"
	"slices"
	"time"

	"project-player/server/database"
	"project-player/server/indexer"
	"project-player/server/models"
	"project-player/server/parental"
)

// La suite d'une saga dans « Reprendre » (ADR
// 2026-12-30-fytroz-la-suite-d-une-saga-dans-reprendre).

// sagaNextWindow : passé ce délai après le dernier film terminé, la suite
// quitte la rangée. Sans lui, un compte qui a des années d'historique la
// verrait se remplir de sagas laissées de côté depuis longtemps.
const sagaNextWindow = 60 * 24 * time.Hour

// sagaFilm est un film d'une saga, toutes ses copies réunies.
type sagaFilm struct {
	copies      []models.HomeMediaItem
	releaseDate string
	finished    bool
	// watchedAt : la dernière fois que le compte l'a regardé.
	watchedAt time.Time
	// inRow : sa progression suffit à le mettre elle-même dans la rangée.
	inRow bool
}

// buildSagaContinueWatching rend, pour chaque saga dont le compte vient de
// terminer un film, le film suivant du serveur dans l'ordre de sortie. Il prend
// la date du film terminé : il se range à la place que celui-ci laisse.
func buildSagaContinueWatching(userID int, hidden map[string]struct{}, child parental.Limit) ([]models.HomeMediaItem, error) {
	sagas, err := loadStartedSagas(userID, child, time.Now().UTC().Add(-sagaNextWindow))
	if err != nil {
		return nil, err
	}
	var items []models.HomeMediaItem
	for _, films := range sagas {
		next, since := nextInSaga(films)
		if next == nil || slices.ContainsFunc(next.copies, func(c models.HomeMediaItem) bool {
			return isContinueWatchingHidden(hidden, c.ID, 0)
		}) {
			continue
		}
		grouped, err := groupMediaVersions(next.copies)
		if err != nil {
			return nil, fmt.Errorf("versions of the next saga film: %w", err)
		}
		item := grouped[0]
		item.Versions = nil
		item.UpdatedAt = since
		item.NextInSaga = true
		items = append(items, item)
	}
	return items, nil
}

// nextInSaga choisit le film à proposer, et dit quand le précédent a été
// terminé. Rien quand un film de la saga est déjà dans la rangée pour
// lui-même, ou quand tout est vu.
func nextInSaga(films []sagaFilm) (*sagaFilm, time.Time) {
	last := -1
	for i, film := range films {
		if film.finished && (last < 0 || film.watchedAt.After(films[last].watchedAt)) {
			last = i
		}
	}
	if last < 0 {
		return nil, time.Time{}
	}
	since := films[last].watchedAt
	for _, film := range films {
		// Le compte est passé à un autre film depuis : c'est lui, la suite.
		if film.inRow && film.watchedAt.After(since) {
			return nil, time.Time{}
		}
	}
	for i := last + 1; i < len(films); i++ {
		film := &films[i]
		if film.finished || !film.playable() {
			continue
		}
		if film.inRow {
			return nil, time.Time{}
		}
		return film, since
	}
	return nil, time.Time{}
}

func (f *sagaFilm) playable() bool {
	return slices.ContainsFunc(f.copies, func(c models.HomeMediaItem) bool { return c.FilePath != "" })
}

func (f *sagaFilm) add(item models.HomeMediaItem, watchedAt time.Time) {
	f.copies = append(f.copies, item)
	if f.releaseDate == "" {
		f.releaseDate = item.ReleaseDate
	}
	f.finished = f.finished || item.IsFinished
	if watchedAt.After(f.watchedAt) {
		f.watchedAt = watchedAt
	}
	f.inRow = f.inRow || (!item.IsFinished &&
		meetsContinueWatchingThreshold(item.CurrentPositionSeconds, item.Duration))
}

// loadStartedSagas lit les sagas dont le compte a terminé un film depuis
// since, chacune avec ses films du serveur dans leur ordre de sortie. Un
// profil enfant n'y a que ceux qu'il peut voir.
func loadStartedSagas(userID int, child parental.Limit, since time.Time) ([][]sagaFilm, error) {
	// La date en tête d'updated_at se compare telle quelle, quel que soit le
	// format de l'heure qui la suit.
	rows, err := database.DB.Query(`
		SELECT `+libraryItemColumns+`, p.updated_at, CAST(json_extract(t.traits, '$.collection') AS INTEGER) AS saga
		FROM medias m
		JOIN title_traits t ON t.media_type = 'movie' AND t.tmdb_id = m.tmdb_id
		LEFT JOIN progressions p ON p.media_id = m.id AND p.user_id = ?
		WHERE m.type = 'movie'`+child.And("m")+` AND saga > 0 AND saga IN (
			SELECT CAST(json_extract(seen_t.traits, '$.collection') AS INTEGER)
			FROM progressions seen
			JOIN medias seen_m ON seen_m.id = seen.media_id AND seen_m.type = 'movie'
			JOIN title_traits seen_t ON seen_t.media_type = 'movie' AND seen_t.tmdb_id = seen_m.tmdb_id
			WHERE seen.user_id = ? AND seen.is_finished = 1 AND seen.updated_at >= ?)
		ORDER BY m.id`, userID, userID, since.Format(time.DateOnly))
	if err != nil {
		return nil, fmt.Errorf("list started sagas: %w", err)
	}
	defer rows.Close()

	type filmKey struct{ saga, tmdbID int }
	var order []int
	bySaga := map[int][]sagaFilm{}
	places := map[filmKey]int{}
	for rows.Next() {
		var watchedAt sql.NullTime
		var saga int
		item, err := scanLibraryItem(rows, &watchedAt, &saga)
		if err != nil {
			return nil, fmt.Errorf("scan saga film: %w", err)
		}
		if _, known := bySaga[saga]; !known {
			order = append(order, saga)
		}
		key := filmKey{saga, item.TMDBID}
		place, known := places[key]
		if !known {
			place = len(bySaga[saga])
			places[key] = place
			bySaga[saga] = append(bySaga[saga], sagaFilm{})
		}
		bySaga[saga][place].add(item, watchedAt.Time)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("read saga films: %w", err)
	}

	sagas := make([][]sagaFilm, 0, len(order))
	for _, saga := range order {
		films := bySaga[saga]
		indexer.SortByRelease(films, func(i int) string { return films[i].releaseDate })
		sagas = append(sagas, films)
	}
	return sagas, nil
}
