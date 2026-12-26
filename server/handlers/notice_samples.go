package handlers

import (
	"fmt"
	"log"

	"project-player/server/database"
	"project-player/server/models"
	"project-player/server/notify"
	"project-player/server/parental"
)

// sampleTitles rend les titres des exemples : les derniers arrivés que ce compte
// a le droit de voir, avec leur vraie affiche. Un titre inventé n'en a pas, et la
// notification d'essai arrivait sans image. Il ne reste que faute de mieux.
func sampleTitles(userID int) notify.SampleTitles {
	titles := notify.InventedTitles()
	films, shows, err := newestWithPoster(userID)
	if err != nil {
		// Un exemple sans affiche vaut mieux que pas d'exemple.
		log.Printf("sampleTitles: %v", err)
		return titles
	}
	if len(films) > 0 {
		titles.Film = films[0]
	}
	if len(films) > 1 {
		titles.OtherFilm = films[1]
	}
	if len(shows) > 0 {
		titles.Show = shows[0]
	}
	return titles
}

func newestWithPoster(userID int) (films, shows []notify.Title, err error) {
	limit, err := parental.LimitOf(userID)
	if err != nil {
		return nil, nil, err
	}
	if films, err = newestTitles(models.TypeMovie, "movie", limit, 2); err != nil {
		return nil, nil, err
	}
	shows, err = newestTitles(models.TypeShow, "tv", limit, 1)
	return films, shows, err
}

func newestTitles(kind models.MediaType, mediaType string, limit parental.Limit, count int) ([]notify.Title, error) {
	// Un film en deux fichiers est un seul film : le numéro TMDB d'abord.
	rows, err := database.DB.Query(`SELECT m.title, m.tmdb_id, m.poster_url, MAX(m.created_at) AS arrived FROM medias m
		WHERE m.type = ? AND m.tmdb_id > 0 AND m.poster_url LIKE 'https://image.tmdb.org/t/p/%'`+limit.And("m")+`
		GROUP BY m.tmdb_id ORDER BY arrived DESC, m.id DESC LIMIT ?`, kind, count)
	if err != nil {
		return nil, fmt.Errorf("list newest %s: %w", kind, err)
	}
	defer rows.Close()
	var titles []notify.Title
	for rows.Next() {
		title := notify.Title{MediaType: mediaType}
		var poster string
		var arrived any
		if err := rows.Scan(&title.Name, &title.TMDBID, &poster, &arrived); err != nil {
			return nil, fmt.Errorf("scan newest %s: %w", kind, err)
		}
		title.PosterPath = tmdbPosterPath(poster)
		titles = append(titles, title)
	}
	return titles, rows.Err()
}
