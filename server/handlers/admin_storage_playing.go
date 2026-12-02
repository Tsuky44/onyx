package handlers

import (
	"sort"

	"project-player/server/database"
)

// Un titre qu'on regarde ne se supprime pas : le film partirait sous les yeux
// de quelqu'un. La liste dit qui regarde (la page grise la suppression) et la
// suppression le revérifie : entre les deux, quelqu'un a pu lancer le titre.

// viewersByTitle dit qui regarde quoi en ce moment : par film, et par série
// pour un épisode. Une lecture passée sur un autre appareil n'est plus qu'une
// trace, et une lecture muette depuis trop longtemps est finie.
func (t *playbackTracker) viewersByTitle() map[int][]string {
	names := map[int]map[string]bool{}
	t.eachLive(func(entry *activePlayback) {
		id := entry.MediaID
		if entry.showID.Valid {
			id = int(entry.showID.Int64)
		}
		if names[id] == nil {
			names[id] = map[string]bool{}
		}
		names[id][entry.Username] = true
	})
	viewers := make(map[int][]string, len(names))
	for id, set := range names {
		viewers[id] = sortedNames(set)
	}
	return viewers
}

// viewersOf dit qui regarde l'un de ces fichiers en ce moment.
func (t *playbackTracker) viewersOf(mediaIDs map[int]bool) []string {
	names := map[string]bool{}
	t.eachLive(func(entry *activePlayback) {
		if mediaIDs[entry.MediaID] {
			names[entry.Username] = true
		}
	})
	return sortedNames(names)
}

func (t *playbackTracker) eachLive(visit func(*activePlayback)) {
	now := t.now()
	t.mu.Lock()
	defer t.mu.Unlock()
	for _, entry := range t.byKey {
		if entry.handedOffTo != "" || now.Sub(entry.UpdatedAt) > playbackStaleAfter {
			continue
		}
		visit(entry)
	}
}

func sortedNames(set map[string]bool) []string {
	names := make([]string, 0, len(set))
	for name := range set {
		names = append(names, name)
	}
	sort.Strings(names)
	return names
}

// storageFamily rend le média, ses saisons et ses épisodes : ce qui partirait
// avec lui. Pour un film, ses autres versions aussi : MediaHub le retire par son
// TMDB, et le gestionnaire efface tous les fichiers de ce film.
func storageFamily(id int) (map[int]bool, error) {
	rows, err := database.DB.Query(`SELECT id FROM medias
		WHERE id = ?1 OR parent_id = ?1 OR parent_id IN (SELECT id FROM medias WHERE parent_id = ?1)
			OR (type = 'movie' AND tmdb_id > 0 AND tmdb_id = (SELECT tmdb_id FROM medias WHERE id = ?1 AND type = 'movie'))`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	family := map[int]bool{}
	for rows.Next() {
		var member int
		if err := rows.Scan(&member); err != nil {
			return nil, err
		}
		family[member] = true
	}
	return family, rows.Err()
}
