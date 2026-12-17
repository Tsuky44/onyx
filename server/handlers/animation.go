package handlers

import (
	"fmt"

	"project-player/server/database"
	"project-player/server/models"
)

// tmdbGenreAnimation est le genre Animation de TMDB. Les films et les séries
// partagent cet identifiant, et tvGenreFold ne le replie pas.
const tmdbGenreAnimation = 16

// markAnimation pose Animation sur les titres du genre TMDB Animation, pour
// le filtre des listes de films et de séries (ADR
// 2026-12-15-tsuky-filtre-animation). Une seule requête pour toute la liste :
// les genres viennent de media_genres, que remplit indexer.RunGenreFiller. Un
// titre dont les genres n'ont pas encore été lus compte comme non animé.
func markAnimation(media []*models.Media) error {
	if len(media) == 0 {
		return nil
	}
	rows, err := database.DB.Query(`SELECT media_id FROM media_genres WHERE genre_id = ?`, tmdbGenreAnimation)
	if err != nil {
		return fmt.Errorf("animation titles: %w", err)
	}
	defer rows.Close()
	animated := map[int]bool{}
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return fmt.Errorf("scan animation title: %w", err)
		}
		animated[id] = true
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("animation titles: %w", err)
	}
	for _, m := range media {
		m.Animation = animated[m.ID]
	}
	return nil
}
