package tonight

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"math"
	"strconv"
	"strings"
	"time"

	"project-player/server/models"
)

// Traits est ce que TMDB dit d'un titre au-delà de ses genres, par numéros :
// assez pour rapprocher deux titres, rien à afficher. Rempli par
// indexer.RunTraitFiller, rangé dans title_traits.
type Traits struct {
	// Makers : les réalisateurs d'un film, les créateurs d'une série.
	Makers []int `json:"makers,omitempty"`
	// Cast : les premiers rôles.
	Cast       []int  `json:"cast,omitempty"`
	Keywords   []int  `json:"keywords,omitempty"`
	Collection int    `json:"collection,omitempty"`
	Language   string `json:"language,omitempty"`
}

// title est un titre et ce qui le décrit.
type title struct {
	id     int
	genres []int
	date   string
	// decade vaut 0 quand la date manque.
	decade int
	Traits
}

// candidate est un titre que le compte pourrait voir ce soir.
type candidate struct {
	title
	rating float64
	votes  int
	// listed : le compte l'a rangé dans une de ses listes.
	listed bool
}

// seen est un titre de l'historique. weight dit combien il a plu : au-dessus de
// zéro s'il a été vu, davantage s'il a été revu ou suivi longtemps, en dessous
// s'il a été abandonné.
type seen struct {
	title
	weight float64
}

// described rend les colonnes qui décrivent le titre alias, lues par
// titleScan. Les genres viennent d'une sous-requête : une jointure multiplierait
// les lignes que l'historique additionne.
func described(alias string) string {
	return alias + `.id,
			COALESCE((SELECT GROUP_CONCAT(genre_id) FROM media_genres WHERE media_id = ` + alias + `.id), ''),
			COALESCE(` + alias + `.release_date, ''),
			COALESCE((SELECT traits FROM title_traits x WHERE x.media_type = ` + alias + `.type AND x.tmdb_id = ` + alias + `.tmdb_id), '{}')`
}

type titleScan struct {
	id                     int
	genres, date, encoding string
}

func (s *titleScan) targets() []any { return []any{&s.id, &s.genres, &s.date, &s.encoding} }

func (s *titleScan) title() (title, error) {
	t := title{id: s.id, date: s.date}
	for _, text := range strings.Split(s.genres, ",") {
		if id, err := strconv.Atoi(text); err == nil {
			t.genres = append(t.genres, id)
		}
	}
	if len(s.date) >= 4 {
		if year, err := strconv.Atoi(s.date[:4]); err == nil {
			t.decade = year / 10
		}
	}
	if err := json.Unmarshal([]byte(s.encoding), &t.Traits); err != nil {
		return title{}, fmt.Errorf("decode traits of title %d: %w", s.id, err)
	}
	return t, nil
}

// loadCandidates lit les titres que where retient ; ?1 est le compte. D'un film
// en plusieurs fichiers, un seul sort : SQLite prend les autres colonnes sur la
// ligne du MAX.
func loadCandidates(db *sql.DB, where string, args ...any) ([]candidate, error) {
	rows, err := db.Query(`
		SELECT `+described("m")+`,
			COALESCE((SELECT rating FROM title_traits x WHERE x.media_type = m.type AND x.tmdb_id = m.tmdb_id), 0),
			COALESCE((SELECT votes FROM title_traits x WHERE x.media_type = m.type AND x.tmdb_id = m.tmdb_id), 0),
			EXISTS (SELECT 1 FROM watch_list_items item JOIN watch_lists list ON list.id = item.list_id
				WHERE list.owner_id = ?1 AND item.media_type = m.type
				  AND (item.media_id = m.id OR (item.tmdb_id > 0 AND item.tmdb_id = m.tmdb_id))),
			MAX(m.id)
		FROM medias m`+where+`
		GROUP BY `+titleKey("m"), args...)
	if err != nil {
		return nil, fmt.Errorf("load candidates for tonight: %w", err)
	}
	defer rows.Close()
	var out []candidate
	for rows.Next() {
		var scan titleScan
		var c candidate
		var newest int
		if err := rows.Scan(append(scan.targets(), &c.rating, &c.votes, &c.listed, &newest)...); err != nil {
			return nil, fmt.Errorf("scan candidate for tonight: %w", err)
		}
		if c.title, err = scan.title(); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// historyOf rend tout ce que le compte a lu de ce type, jamais seulement les
// derniers titres : un goût ancien compte encore, moins qu'un récent.
func historyOf(db *sql.DB, userID int, kind models.MediaType, now time.Time) ([]seen, error) {
	// share est la part vue du titre : du film, ou des épisodes de la série.
	// again : le temps passé dessus dépasse nettement sa durée.
	measures := `MAX(p.is_finished),
			MAX(CASE WHEN w.duration > 0 THEN 1.0 * p.current_position_seconds / w.duration ELSE 1 END),
			COALESCE((SELECT SUM(h.watched_seconds) FROM playback_history h WHERE h.user_id = ?1 AND h.media_id = w.id), 0) > 1.6 * MAX(w.duration) AND MAX(w.duration) > 0`
	if kind == models.TypeShow {
		measures = `COUNT(DISTINCT CASE WHEN p.is_finished = 1 THEN e.id END),
			1.0 * COUNT(DISTINCT CASE WHEN p.is_finished = 1 THEN e.id END) / (
				SELECT COUNT(*) FROM medias every JOIN medias above ON above.id = every.parent_id
				WHERE every.type = 'episode' AND (above.id = w.id OR (above.type = 'season' AND above.parent_id = w.id))),
			0`
	}
	rows, err := db.Query(`
		SELECT `+described("w")+`, COALESCE(julianday(?2) - julianday(MAX(p.updated_at)), 0), `+measures+
		playedFrom(kind)+` AND (p.is_finished = 1 OR p.current_position_seconds > 0)
		GROUP BY `+titleKey("w")+` ORDER BY MAX(p.updated_at) DESC, w.id DESC`,
		userID, now.UTC().Format(time.DateTime))
	if err != nil {
		return nil, fmt.Errorf("load history for tonight: %w", err)
	}
	defer rows.Close()
	var out []seen
	for rows.Next() {
		var scan titleScan
		var days, share float64
		var finished int
		var again bool
		if err := rows.Scan(append(scan.targets(), &days, &finished, &share, &again)...); err != nil {
			return nil, fmt.Errorf("scan history for tonight: %w", err)
		}
		liked := likedFilm(finished > 0, share, again, days)
		if kind == models.TypeShow {
			liked = likedShow(finished, share, days)
		}
		if liked == 0 {
			continue
		}
		described, err := scan.title()
		if err != nil {
			return nil, err
		}
		out = append(out, seen{title: described, weight: liked * freshness(days)})
	}
	return out, rows.Err()
}

const (
	// Un film laissé là depuis un mois ne sera pas repris ; une série, on y
	// revient plus tard.
	filmLeftDays = 30
	showLeftDays = 60
	// Un film arrêté après les deux tiers a été vu presque en entier : on n'en
	// conclut rien.
	filmLeftShare = 0.66
)

func likedFilm(finished bool, share float64, again bool, days float64) float64 {
	switch {
	case finished && again:
		return 1.5
	case finished:
		return 1
	case days > filmLeftDays && share < filmLeftShare:
		return -0.5
	}
	return 0
}

func likedShow(episodes int, share, days float64) float64 {
	if episodes <= 2 && share < 0.5 {
		if days > showLeftDays {
			return -0.5
		}
		// Commencée hier : trop tôt pour savoir.
		return 0.3 * float64(episodes)
	}
	// Vingt épisodes, ou la série entière si elle est courte.
	return math.Max(math.Min(1.5, 0.5+float64(episodes)/20), math.Min(1.5, 0.5+share))
}

// freshness va de 1 pour hier à un tiers pour un titre d'il y a des années.
func freshness(days float64) float64 {
	return 1.0/3 + 2.0/3*math.Pow(0.5, math.Max(days, 0)/365)
}
