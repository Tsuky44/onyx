package indexer

import (
	"strconv"

	"project-player/server/database"
	"project-player/server/models"
)

// Deux séries homonymes ("One Piece (1999)", l'anime, et "ONE PIECE (2023)", la
// série live) partagent un titre mais ni leur fiche TMDB ni leur année.
// Les rapprocher sur le seul titre fusionnait les deux dossiers en une fiche de
// treize saisons. Le titre ne suffit donc à rattacher un dossier à une série
// existante que si rien ne les distingue. Voir docs/adr/2026-12-04-fytroz-series-homonymes.md.

// showIdentityYear renvoie l'année qui identifie le dossier : celle de la fiche
// TMDB retenue, sinon celle que porte le nom du dossier, 0 si aucune.
func showIdentityYear(identity IdentityMatch, searchKey string) int {
	if identity.Matched {
		if year := dateYear(identity.ReleaseDate); year > 0 {
			return year
		}
	}
	return ParseReleaseFilename(searchKey, models.TypeShow).Year
}

// dateYear lit l'année d'une date TMDB ("1999-10-20"), 0 si elle est absente.
func dateYear(date string) int {
	if len(date) < 4 {
		return 0
	}
	year, err := strconv.Atoi(date[:4])
	if err != nil {
		return 0
	}
	return year
}

// sameShowIdentity dit si une série déjà en base peut recevoir un dossier de
// même titre. Une fiche TMDB différente ou un écart de plus d'un an (même
// tolérance que l'appariement TMDB, ADR-0002) désignent une autre œuvre ; une
// information absente d'un côté ne départage rien.
func sameShowIdentity(rowTMDBID, rowYear, tmdbID, year int) bool {
	if tmdbID > 0 && rowTMDBID > 0 && rowTMDBID != tmdbID {
		return false
	}
	if year > 0 && rowYear > 0 && absInt(rowYear-year) > 1 {
		return false
	}
	return true
}

// lookupShowIDByTitle cherche une série de même titre compatible avec la fiche
// TMDB et l'année du dossier ; la plus ancienne l'emporte.
func lookupShowIDByTitle(title string, tmdbID, year int) (int, bool) {
	if title == "" {
		return 0, false
	}
	rows, err := database.DB.Query(
		`SELECT id, COALESCE(tmdb_id, 0), COALESCE(release_date, '')
		 FROM medias
		 WHERE type = ? AND LOWER(TRIM(title)) = LOWER(TRIM(?))
		 ORDER BY id ASC`,
		models.TypeShow, title,
	)
	if err != nil {
		return 0, false
	}
	defer rows.Close()
	for rows.Next() {
		var id, rowTMDBID int
		var releaseDate string
		if err := rows.Scan(&id, &rowTMDBID, &releaseDate); err != nil {
			return 0, false
		}
		if sameShowIdentity(rowTMDBID, dateYear(releaseDate), tmdbID, year) {
			return id, true
		}
	}
	return 0, false
}
