package parental

import (
	"database/sql"
	"errors"
	"fmt"
	"time"

	"project-player/server/database"
)

// Ce qu'un parent règle et lit sur la page de son enfant (ADR
// 2026-12-18-fytroz-la-page-de-l-enfant). Le temps d'écran est dans
// screen_time.go.

// ErrBadAge : l'âge n'est pas celui d'un profil enfant.
var ErrBadAge = errors.New("parental: not the age of a child profile")

// SetChildView règle ce que l'enfant voit : jusqu'à quel âge, et s'il faut s'en
// tenir à ce que ses parents ont ajouté. Retirer le mode enfant rendrait au
// compte ses droits sur le serveur : cela reste à l'administrateur.
func SetChildView(guardianID, childID, maxAge int, selectionOnly bool) error {
	if err := RequireGuardian(guardianID, childID); err != nil {
		return err
	}
	if maxAge < MinLimit || maxAge > MaxLimit {
		return ErrBadAge
	}
	if _, err := database.DB.Exec(`UPDATE users SET child_max_age = ?, child_selection_only = ? WHERE id = ?`,
		maxAge, selectionOnly, childID); err != nil {
		return fmt.Errorf("set view of child %d: %w", childID, err)
	}
	return nil
}

// Mark est le choix d'un parent pour un titre du serveur.
type Mark struct {
	// MediaID est le film ou la série ; la première de ses versions.
	MediaID int
	Hidden  bool
	// By est le parent qui a choisi, vide si son compte n'existe plus.
	By string
	At time.Time
	// Age est l'âge conseillé, nil quand il est inconnu.
	Age *int
}

// MarksOf rend les titres ajoutés ou cachés à un enfant, le dernier choix
// d'abord. Un titre qui n'est plus sur le serveur n'y est pas : son choix reste
// en base et revient avec lui.
func MarksOf(childID int) ([]Mark, error) {
	// Deux jointures plutôt qu'un CASE, qui se passerait de l'index sur
	// tmdb_id : l'accueil d'un enfant fait cette requête à chaque ouverture.
	rows, err := database.DB.Query(`
		SELECT MIN(m.id), mark.hidden, COALESCE(parent.username, ''), CAST(strftime('%s', mark.added_at) AS INTEGER),
		       `+ageSQL("m")+`
		FROM (
			SELECT t.*, m.id AS found FROM child_titles t
			JOIN medias m ON m.tmdb_id = t.tmdb_id AND m.type = t.media_type
			WHERE t.child_id = ?1 AND t.tmdb_id > 0
			UNION ALL
			SELECT t.*, m.id AS found FROM child_titles t
			JOIN medias m ON m.id = t.media_id AND COALESCE(m.tmdb_id, 0) = 0
			WHERE t.child_id = ?1 AND t.tmdb_id = 0
		) mark
		JOIN medias m ON m.id = mark.found
		LEFT JOIN users parent ON parent.id = mark.added_by
		GROUP BY mark.id
		ORDER BY mark.added_at DESC, mark.id DESC`, childID)
	if err != nil {
		return nil, fmt.Errorf("list marks of child %d: %w", childID, err)
	}
	defer rows.Close()
	var marks []Mark
	for rows.Next() {
		var mark Mark
		var at int64
		var age sql.NullInt64
		if err := rows.Scan(&mark.MediaID, &mark.Hidden, &mark.By, &at, &age); err != nil {
			return nil, fmt.Errorf("scan mark of child %d: %w", childID, err)
		}
		mark.At, mark.Age = time.Unix(at, 0).UTC(), optionalAge(age)
		marks = append(marks, mark)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list marks of child %d: %w", childID, err)
	}
	return marks, nil
}
