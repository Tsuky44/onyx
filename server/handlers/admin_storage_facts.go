package handlers

import (
	"database/sql"
	"fmt"
	"log"
	"strings"

	"project-player/server/database"
	"project-player/server/hoststats"
	"project-player/server/libraries"
)

// Ce que l'administration d'Onyx ajoute à chaque ligne du stockage (ADR
// 2027-01-02-fytroz-le-stockage-en-fiche-et-liste) : de quoi l'identifier d'un
// coup d'œil, et si ceux qui l'ont demandée l'ont finie. MediaHub n'en a pas
// besoin : sa liste, elle, ne change pas.

// storageFacts : l'affiche, la sortie, la durée d'un film et le nombre de
// saisons d'une série.
type storageFacts struct {
	poster      string
	releaseDate string
	duration    int
	seasons     int
}

// loadStorageFacts ne compte que les saisons qui ont un fichier : une saison
// vide n'occupe rien et n'a rien à faire dans un gestionnaire de place.
func loadStorageFacts() (map[int]storageFacts, error) {
	rows, err := database.DB.Query(`
		WITH held AS (
			SELECT se.parent_id AS show_id, COUNT(DISTINCT se.id) AS n
			FROM medias se
			JOIN medias e ON e.parent_id = se.id AND e.type = 'episode' AND COALESCE(e.file_path, '') != ''
			WHERE se.type = 'season' GROUP BY se.parent_id
		)
		SELECT m.id, COALESCE(m.poster_url, ''), COALESCE(m.release_date, ''),
			CASE WHEN m.type = 'movie' THEN COALESCE(m.duration, 0) ELSE 0 END, COALESCE(held.n, 0)
		FROM medias m
		LEFT JOIN held ON held.show_id = m.id
		WHERE m.type IN ('movie', 'show')`)
	if err != nil {
		return nil, fmt.Errorf("storage facts: %w", err)
	}
	defer rows.Close()
	facts := map[int]storageFacts{}
	for rows.Next() {
		var id int
		var f storageFacts
		if err := rows.Scan(&id, &f.poster, &f.releaseDate, &f.duration, &f.seasons); err != nil {
			return nil, fmt.Errorf("scan storage facts: %w", err)
		}
		facts[id] = f
	}
	return facts, rows.Err()
}

// storageWatched : combien de fichiers de chaque titre chaque compte a finis,
// par titre puis par nom en minuscules. Un film en a un, une série un par
// épisode.
type storageWatched map[int]map[string]int

func loadStorageWatched() (storageWatched, error) {
	rows, err := database.DB.Query(`
		SELECT CASE WHEN m.type = 'movie' THEN m.id WHEN par.type = 'season' THEN par.parent_id ELSE par.id END,
			u.username, COUNT(DISTINCT m.id)
		FROM progressions p
		JOIN medias m ON m.id = p.media_id
		JOIN users u ON u.id = p.user_id
		LEFT JOIN medias par ON par.id = m.parent_id
		WHERE p.is_finished = 1
			AND (m.type = 'movie' OR (m.type = 'episode' AND COALESCE(m.file_path, '') != '' AND par.id IS NOT NULL))
		GROUP BY 1, u.id`)
	if err != nil {
		return nil, fmt.Errorf("storage watched: %w", err)
	}
	defer rows.Close()
	watched := storageWatched{}
	for rows.Next() {
		var title sql.NullInt64
		var name string
		var count int
		if err := rows.Scan(&title, &name, &count); err != nil {
			return nil, fmt.Errorf("scan storage watched: %w", err)
		}
		// Une saison orpheline n'a pas de série à qui compter ses épisodes.
		if !title.Valid {
			continue
		}
		id := int(title.Int64)
		if watched[id] == nil {
			watched[id] = map[string]int{}
		}
		watched[id][strings.ToLower(name)] = count
	}
	return watched, rows.Err()
}

// seenByRequesters dit si tous ceux qui ont demandé le titre l'ont fini, tel
// qu'il est sur le disque. MediaHub nomme un demandeur, sans son numéro ici :
// le nom fait le lien, comme pour ses annonces (accountsNamed).
//
// Le doute profite au titre. Un demandeur sans nom (compte supprimé) ou sans
// compte à ce nom peut encore l'attendre : on ne le propose pas au ménage.
func (w storageWatched) seenByRequesters(item adminStorageItem) bool {
	if len(item.Requests) == 0 {
		return false
	}
	files := 1
	if item.Type == "show" {
		files = item.EpisodeCount
	}
	if files == 0 {
		return false
	}
	for _, request := range item.Requests {
		if request.Requester == "" || w[item.ID][strings.ToLower(request.Requester)] < files {
			return false
		}
	}
	return true
}

// describeStorage pose sur chaque ligne ce que MediaHub ne montre pas.
func describeStorage(items []adminStorageItem, facts map[int]storageFacts, watched storageWatched) {
	for i := range items {
		f := facts[items[i].ID]
		items[i].PosterURL = f.poster
		items[i].ReleaseDate = f.releaseDate
		items[i].Duration = f.duration
		items[i].SeasonCount = f.seasons
		items[i].SeenByRequesters = watched.seenByRequesters(items[i])
	}
}

// storageSpace : la place des disques où se rangent films et séries.
type storageSpace struct {
	TotalBytes uint64 `json:"total_bytes"`
	FreeBytes  uint64 `json:"free_bytes"`
}

// loadStorageSpace additionne les disques des bibliothèques de films et de
// séries, chacun une fois : ce que la page supprime ne libère de place que là.
// Nul si aucun ne répond ; la liste n'en dépend pas.
func loadStorageSpace() *storageSpace {
	libs, err := libraries.List()
	if err != nil {
		log.Printf("AdminStorage: libraries: %v", err)
		return nil
	}
	var paths []string
	for _, lib := range libs {
		if lib.Path != "" && lib.Kind != libraries.KindOther {
			paths = append(paths, lib.Path)
		}
	}
	var space storageSpace
	for _, volume := range hoststats.Volumes(paths) {
		space.TotalBytes += volume.TotalBytes
		space.FreeBytes += volume.FreeBytes
	}
	if space.TotalBytes == 0 {
		return nil
	}
	return &space
}
