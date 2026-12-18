package parental

import (
	"database/sql"
	"errors"
	"fmt"

	"project-player/server/database"
)

// TitleAge est l'âge conseillé d'un titre : celui de TMDB, et celui qu'un
// administrateur a choisi, qui l'emporte. Nil : inconnu, ou pas de choix.
type TitleAge struct {
	TMDB   *int `json:"tmdb_age"`
	Manual *int `json:"manual_age"`
}

// Effective rend l'âge retenu, nil quand il est inconnu.
func (a TitleAge) Effective() *int {
	if a.Manual != nil {
		return a.Manual
	}
	return a.TMDB
}

// AgeOf rend l'âge du film ou de la série d'une fiche ; un épisode ou une
// saison rend celui de sa série.
func AgeOf(mediaID int) (TitleAge, error) {
	var manual, tmdb sql.NullInt64
	err := database.DB.QueryRow(titleOfMedia+`
		SELECT m.manual_age, a.min_age
		FROM medias m
		JOIN line ON line.id = m.id
		LEFT JOIN title_ages a ON a.media_type = m.type AND a.tmdb_id = m.tmdb_id
		WHERE m.type IN ('movie', 'show')
		LIMIT 1`, mediaID).Scan(&manual, &tmdb)
	if errors.Is(err, sql.ErrNoRows) {
		return TitleAge{}, ErrNotFound
	}
	if err != nil {
		return TitleAge{}, fmt.Errorf("load age of media %d: %w", mediaID, err)
	}
	return TitleAge{TMDB: optionalAge(tmdb), Manual: optionalAge(manual)}, nil
}

func optionalAge(v sql.NullInt64) *int {
	if !v.Valid {
		return nil
	}
	age := int(v.Int64)
	return &age
}

// SetManualAge choisit l'âge d'un film ou d'une série, ou rend la main à TMDB
// avec nil. Les autres fiches du même titre (une version 4K, une série
// répartie sur deux dossiers) prennent le même âge : sur l'accueil, elles ne
// font qu'une affiche.
func SetManualAge(titleID int, age *int) error {
	res, err := database.DB.Exec(`
		UPDATE medias SET manual_age = ?
		WHERE type IN ('movie', 'show') AND (id = ? OR (COALESCE(tmdb_id, 0) > 0 AND EXISTS (
			SELECT 1 FROM medias t
			WHERE t.id = ? AND t.type = medias.type AND t.tmdb_id = medias.tmdb_id)))`,
		age, titleID, titleID)
	if err != nil {
		return fmt.Errorf("set age of media %d: %w", titleID, err)
	}
	if n, err := res.RowsAffected(); err != nil {
		return fmt.Errorf("set age of media %d: %w", titleID, err)
	} else if n == 0 {
		return ErrNotFound
	}
	return nil
}
