// Package episodeorder relie la numérotation des fichiers d'une série à celle
// de la diffusion TMDB, quand la série suit un groupe d'épisodes TMDB
// (ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie).
//
// Blue Box est une saison de 37 épisodes dans l'ordre de diffusion TMDB, mais
// deux saisons sur Netflix et dans les releases : le groupe « Seasons » dit
// que S02E05 est S01E30. Sorraa nomme les fichiers dans l'ordre qu'il suit et
// l'annonce ; Onyx garde les numéros des fichiers dans la bibliothèque et ne
// passe par ce paquet que pour parler à TMDB, qui ne connaît que la diffusion.
package episodeorder

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strings"
	"time"

	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/tmdb"
	"project-player/server/ttlcache"
)

// SourceManager : l'ordre vient du gestionnaire qui nomme les fichiers
// (sorraa, par media.imported). C'est lui qui fait foi : les numéros des
// fichiers sont les siens.
const SourceManager = "manager"

// SourceMediaHub : l'ordre vient de la disponibilité que MediaHub rend
// (episodeOrder). MediaHub choisit le découpage des saisons et sorraa nomme
// les fichiers dans ce découpage ; il est relu à chaque disponibilité (ADR
// 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub).
const SourceMediaHub = "mediahub"

// SourceFiles : l'ordre vient du rangement des fichiers de la bibliothèque
// (deduce.go). Il passe avant les deux autres : un fichier S02E05 de Blue Box
// est rangé ainsi, quoi que MediaHub ou le gestionnaire annoncent ensuite
// (ADR 2026-12-08-tsuky-la-bibliotheque-suit-le-rangement-des-fichiers).
const SourceFiles = "files"

// Entry place un épisode : sa place dans le groupe, et son numéro de
// diffusion TMDB.
type Entry struct {
	GroupSeason, GroupEpisode int
	Season, Episode           int
}

// Mapping est l'ordre que suit une série. Le zéro est l'ordre de diffusion :
// chaque numéro reste le même.
type Mapping struct {
	GroupID string
	toAired map[[2]int][2]int
	toGroup map[[2]int][2]int
	seasons map[int][][2]int
}

// NewMapping construit l'ordre d'un groupe à partir de ses entrées.
func NewMapping(groupID string, entries []Entry) Mapping {
	m := Mapping{
		GroupID: groupID,
		toAired: make(map[[2]int][2]int, len(entries)),
		toGroup: make(map[[2]int][2]int, len(entries)),
		seasons: map[int][][2]int{},
	}
	sorted := append([]Entry(nil), entries...)
	sort.SliceStable(sorted, func(i, j int) bool {
		if sorted[i].GroupSeason != sorted[j].GroupSeason {
			return sorted[i].GroupSeason < sorted[j].GroupSeason
		}
		return sorted[i].GroupEpisode < sorted[j].GroupEpisode
	})
	for _, e := range sorted {
		group := [2]int{e.GroupSeason, e.GroupEpisode}
		aired := [2]int{e.Season, e.Episode}
		m.toAired[group] = aired
		m.toGroup[aired] = group
		m.seasons[e.GroupSeason] = append(m.seasons[e.GroupSeason], aired)
	}
	return m
}

// Aired rend le numéro de diffusion TMDB d'un épisode numéroté comme son
// fichier. Un numéro que le groupe ne liste pas est déjà celui de la
// diffusion : c'est le cas des fichiers rangés avant que le gestionnaire ne
// les renomme (Blue Box S01E30 reste S01E30 tant qu'il n'est pas S02E05).
func (m Mapping) Aired(season, episode int) (int, int) {
	if aired, ok := m.toAired[[2]int{season, episode}]; ok {
		return aired[0], aired[1]
	}
	return season, episode
}

// InGroup rend la place dans le groupe d'un épisode de diffusion, pour
// l'afficher comme les fichiers et les plateformes le numérotent.
func (m Mapping) InGroup(season, episode int) (int, int) {
	if group, ok := m.toGroup[[2]int{season, episode}]; ok {
		return group[0], group[1]
	}
	return season, episode
}

// Season rend, dans l'ordre, les épisodes de diffusion qu'une saison du
// groupe réunit ; nil quand le groupe ne la liste pas.
func (m Mapping) Season(groupSeason int) [][2]int {
	return m.seasons[groupSeason]
}

// IsAired dit si la série suit l'ordre de diffusion (aucun groupe connu).
func (m Mapping) IsAired() bool { return len(m.toAired) == 0 }

// Set enregistre l'ordre d'une série ; un groupe vide la remet dans l'ordre
// de diffusion. changed dit si l'ordre a changé, pour que l'appelant relise
// les épisodes. Un ordre que les fichiers ont donné (SourceFiles) ne cède
// qu'à un autre ordre des fichiers ; la diffusion qu'ils donnent reste alors
// une ligne, sinon la prochaine annonce remettrait le groupe.
func Set(tmdbID int, groupID, source string) (changed bool, err error) {
	if tmdbID <= 0 || database.DB == nil {
		return false, nil
	}
	groupID = strings.TrimSpace(groupID)
	current, err := rowOf(tmdbID)
	if err != nil {
		return false, err
	}
	if current.found && current.source == SourceFiles && source != SourceFiles {
		// Les fichiers ont tranché : une annonce ne les contredit pas.
		return false, nil
	}
	if current.groupID == groupID {
		return false, nil
	}
	if groupID == "" && source != SourceFiles {
		_, err = database.DB.Exec(`DELETE FROM show_episode_orders WHERE tmdb_id = ?`, tmdbID)
	} else {
		_, err = database.DB.Exec(`
			INSERT INTO show_episode_orders (tmdb_id, group_id, source, updated_at)
			VALUES (?, ?, ?, CURRENT_TIMESTAMP)
			ON CONFLICT(tmdb_id) DO UPDATE SET
				group_id = excluded.group_id, source = excluded.source, updated_at = CURRENT_TIMESTAMP`,
			tmdbID, groupID, source)
	}
	if err != nil {
		return false, fmt.Errorf("ordre des épisodes de tv %d: %w", tmdbID, err)
	}
	return true, nil
}

// StoredGroup rend le groupe enregistré pour une série, sans demander quoi
// que ce soit à TMDB ; "" pour l'ordre de diffusion. C'est l'ordre dans
// lequel la fiche numérote les saisons, celui qu'une demande annonce.
func StoredGroup(tmdbID int) (string, error) {
	if tmdbID <= 0 || database.DB == nil {
		return "", nil
	}
	return groupIDOf(tmdbID)
}

func groupIDOf(tmdbID int) (string, error) {
	row, err := rowOf(tmdbID)
	return row.groupID, err
}

// storedRow est la ligne d'une série dans show_episode_orders. Une ligne
// à groupe vide n'existe que pour SourceFiles : des fichiers rangés dans la
// diffusion, qu'aucune annonce ne doit remettre dans un groupe.
type storedRow struct {
	groupID, source string
	found           bool
}

func rowOf(tmdbID int) (storedRow, error) {
	var row storedRow
	err := database.DB.QueryRow(`SELECT group_id, source FROM show_episode_orders WHERE tmdb_id = ?`, tmdbID).
		Scan(&row.groupID, &row.source)
	if errors.Is(err, sql.ErrNoRows) {
		return storedRow{}, nil
	}
	if err != nil {
		return storedRow{}, fmt.Errorf("lecture de l'ordre des épisodes de tv %d: %w", tmdbID, err)
	}
	row.found = true
	return row, nil
}

// For rend l'ordre que suit une série. Sans groupe, ou si TMDB ne le donne
// pas maintenant, c'est l'ordre de diffusion : on retombe sur ce qu'Onyx
// faisait avant, jamais sur une erreur.
func For(tmdbID int) Mapping {
	if tmdbID <= 0 || database.DB == nil {
		return Mapping{}
	}
	groupID, err := groupIDOf(tmdbID)
	if err != nil || groupID == "" {
		return Mapping{}
	}
	return mappingOf(groupID)
}

// ForShows rend en une requête l'ordre des séries qui en suivent un ; les
// autres sont absentes de la table rendue.
func ForShows(tmdbIDs []int) map[int]Mapping {
	out := map[int]Mapping{}
	if len(tmdbIDs) == 0 || database.DB == nil {
		return out
	}
	args := make([]any, len(tmdbIDs))
	for i, id := range tmdbIDs {
		args[i] = id
	}
	rows, err := database.DB.Query(fmt.Sprintf(
		`SELECT tmdb_id, group_id FROM show_episode_orders WHERE tmdb_id IN (%s)`,
		strings.TrimRight(strings.Repeat("?,", len(args)), ",")), args...)
	if err != nil {
		return out
	}
	defer rows.Close()
	groups := map[int]string{}
	for rows.Next() {
		var id int
		var groupID string
		if rows.Scan(&id, &groupID) == nil && groupID != "" {
			groups[id] = groupID
		}
	}
	if rows.Err() != nil {
		return out
	}
	for id, groupID := range groups {
		if m := mappingOf(groupID); !m.IsAired() {
			out[id] = m
		}
	}
	return out
}

// Un groupe change rarement (un contributeur TMDB qui ajoute la saison en
// cours) : une demi-journée suffit, et une saison qui sort chaque semaine le
// voit à temps.
var groupCache = ttlcache.New[[]Entry](12*time.Hour, 256)

// fetchGroup lit un groupe chez TMDB ; remplacé par les tests.
var fetchGroup = func(groupID string) ([]Entry, error) {
	resp, err := tmdb.Get(httpx.Standard, "/tv/episode_group/"+groupID)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("tmdb episode_group %s: %s", groupID, resp.Status)
	}
	var payload struct {
		Groups []struct {
			Order    int `json:"order"`
			Episodes []struct {
				Order         int `json:"order"`
				SeasonNumber  int `json:"season_number"`
				EpisodeNumber int `json:"episode_number"`
			} `json:"episodes"`
		} `json:"groups"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil, fmt.Errorf("tmdb episode_group %s: %w", groupID, err)
	}
	// Même règle que sorraa (son ADR 0038) : la saison est l'order du groupe,
	// l'épisode son order + 1. Les deux doivent compter pareil, sinon le
	// fichier S02E05 de sorraa serait lu comme un autre épisode ici.
	var entries []Entry
	for _, season := range payload.Groups {
		for _, ep := range season.Episodes {
			entries = append(entries, Entry{
				GroupSeason: season.Order, GroupEpisode: ep.Order + 1,
				Season: ep.SeasonNumber, Episode: ep.EpisodeNumber,
			})
		}
	}
	return entries, nil
}

func mappingOf(groupID string) Mapping {
	m, err := loadMapping(groupID)
	if err != nil {
		// TMDB injoignable : l'ordre de diffusion le temps qu'il revienne,
		// sans mettre l'échec en cache.
		return Mapping{}
	}
	return m
}

// loadMapping lit un groupe, en cache ou chez TMDB ; l'échec n'est pas mis en
// cache.
func loadMapping(groupID string) (Mapping, error) {
	entries, ok := groupCache.Get(groupID)
	if !ok {
		var err error
		entries, err = fetchGroup(groupID)
		if err != nil {
			return Mapping{}, err
		}
		groupCache.Put(groupID, entries)
	}
	return NewMapping(groupID, entries), nil
}
