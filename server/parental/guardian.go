package parental

import (
	"database/sql"
	"errors"
	"fmt"

	"project-player/server/database"
)

// Le parent d'un profil enfant (ADR 2026-12-18-fytroz-parent-d-un-profil-enfant).
//
// Un administrateur donne un ou plusieurs parents à un profil enfant
// (child_guardians). Un parent ouvre à son enfant un titre que l'âge lui cache,
// ou lui cache un titre de son âge, sans avoir besoin d'aucun droit sur le
// serveur (child_titles). Il ne décide que pour cet enfant : l'âge conseillé,
// qui vaut pour tous ceux du serveur, reste l'affaire de l'administrateur.

var (
	// ErrNotGuardian : ce compte n'est pas un parent de ce profil enfant.
	ErrNotGuardian = errors.New("parental: not a guardian of this child")
	// ErrBadGuardian : un profil enfant, ou un compte qui n'existe pas, ne peut
	// pas être parent.
	ErrBadGuardian = errors.New("parental: this account cannot be a guardian")
)

// ChildAccess est ce qu'un titre est pour un enfant du parent.
type ChildAccess struct {
	ID       int    `json:"id"`
	Username string `json:"username"`
	// Added : un parent le lui a ajouté.
	Added bool `json:"added"`
	// Hidden : un parent le lui a caché.
	Hidden bool `json:"hidden"`
	// SelectionOnly : il ne voit que ce que ses parents lui ajoutent.
	SelectionOnly bool `json:"selection_only"`
	// Visible : il le voit, parce qu'on le lui a ajouté ou que c'est de son âge.
	Visible bool `json:"visible"`
}

// TitleChildren est un titre vu des enfants d'un parent.
type TitleChildren struct {
	// Age est l'âge conseillé retenu, nil quand il est inconnu.
	Age      *int          `json:"age"`
	Children []ChildAccess `json:"children"`
}

// title nomme un film ou une série : par TMDB quand il y est, sinon par sa
// fiche.
type title struct {
	mediaType string
	tmdbID    int
	mediaID   int
}

// titleOf remonte d'une fiche à son film ou à sa série.
func titleOf(mediaID int) (title, error) {
	var t title
	err := database.DB.QueryRow(titleOfMedia+`
		SELECT m.id, m.type, MAX(COALESCE(m.tmdb_id, 0), 0)
		FROM medias m JOIN line ON line.id = m.id
		WHERE m.type IN ('movie', 'show')
		LIMIT 1`, mediaID).Scan(&t.mediaID, &t.mediaType, &t.tmdbID)
	if errors.Is(err, sql.ErrNoRows) {
		return title{}, ErrNotFound
	}
	if err != nil {
		return title{}, fmt.Errorf("load title of media %d: %w", mediaID, err)
	}
	return t, nil
}

// addedSQL est la condition « ce titre a été ajouté à cet enfant ».
func addedSQL(child, alias string) string { return markSQL(child, alias, false) }

// hiddenSQL est la condition « ce titre a été caché à cet enfant ».
func hiddenSQL(child, alias string) string { return markSQL(child, alias, true) }

// markSQL est le choix d'un parent pour ce titre. child est une colonne ou un
// entier, alias la fiche d'un film ou d'une série.
//
// Comme l'âge, un ajout suit l'identité TMDB : il couvre les deux versions d'un
// film, et ne reste pas collé au fichier quand la fiche est corrigée. Ce qui
// était un dessin animé et se révèle un film d'horreur redevient caché. Une
// vidéo que TMDB ne connaît pas se retient par sa fiche.
func markSQL(child, alias string, hidden bool) string {
	return fmt.Sprintf(`EXISTS (
			SELECT 1 FROM child_titles mark
			WHERE mark.child_id = %[1]s AND mark.hidden = %[3]t AND mark.media_type = %[2]s.type
			  AND CASE WHEN COALESCE(%[2]s.tmdb_id, 0) > 0
			           THEN mark.tmdb_id = %[2]s.tmdb_id
			           ELSE mark.media_id = %[2]s.id END)`, child, alias, hidden)
}

// ChildrenForTitle dit, pour chaque enfant de ce parent, s'il voit le titre et
// pourquoi. Sans enfant, la liste est vide.
func ChildrenForTitle(guardianID, mediaID int) (TitleChildren, error) {
	t, err := titleOf(mediaID)
	if err != nil {
		return TitleChildren{}, err
	}
	age, err := AgeOf(t.mediaID)
	if err != nil {
		return TitleChildren{}, err
	}
	out := TitleChildren{Age: age.Effective(), Children: []ChildAccess{}}
	rows, err := database.DB.Query(`
		SELECT child.id, child.username, child.child_max_age, child.child_selection_only,
		       `+addedSQL("child.id", "m")+`, `+hiddenSQL("child.id", "m")+`
		FROM child_guardians g
		JOIN users child ON child.id = g.child_id AND child.child_max_age > 0
		JOIN medias m ON m.id = ?
		WHERE g.guardian_id = ?
		ORDER BY child.username COLLATE NOCASE`, t.mediaID, guardianID)
	if err != nil {
		return TitleChildren{}, fmt.Errorf("list children of guardian %d: %w", guardianID, err)
	}
	defer rows.Close()
	for rows.Next() {
		var child ChildAccess
		var maxAge int
		if err := rows.Scan(&child.ID, &child.Username, &maxAge, &child.SelectionOnly, &child.Added, &child.Hidden); err != nil {
			return TitleChildren{}, fmt.Errorf("scan child of guardian %d: %w", guardianID, err)
		}
		// La même règle que Limit.And, pour une fiche et plusieurs enfants.
		suits := out.Age != nil && *out.Age <= maxAge && !child.Hidden && !child.SelectionOnly
		child.Visible = child.Added || suits
		out.Children = append(out.Children, child)
	}
	if err := rows.Err(); err != nil {
		return TitleChildren{}, fmt.Errorf("list children of guardian %d: %w", guardianID, err)
	}
	return out, nil
}

// RequireGuardian refuse un compte qui n'est pas un parent de cet enfant. Un
// parent devenu lui-même profil enfant ne l'est plus, tant qu'il l'est.
func RequireGuardian(guardianID, childID int) error {
	var ok bool
	err := database.DB.QueryRow(`
		SELECT EXISTS (
			SELECT 1 FROM child_guardians g
			JOIN users child ON child.id = g.child_id AND child.child_max_age > 0
			JOIN users guardian ON guardian.id = g.guardian_id AND guardian.child_max_age = 0
			WHERE g.guardian_id = ? AND g.child_id = ?)`, guardianID, childID).Scan(&ok)
	if err != nil {
		return fmt.Errorf("check guardian %d of child %d: %w", guardianID, childID, err)
	}
	if !ok {
		return ErrNotGuardian
	}
	return nil
}

// AddTitle ouvre un film ou une série à un enfant, quel que soit l'âge
// conseillé. Un épisode ouvre sa série.
func AddTitle(guardianID, childID, mediaID int) error {
	return markTitle(guardianID, childID, mediaID, false)
}

// HideTitle cache un film ou une série à un enfant, même s'il est de son âge ou
// qu'un parent l'avait ajouté. Un épisode cache sa série.
func HideTitle(guardianID, childID, mediaID int) error {
	return markTitle(guardianID, childID, mediaID, true)
}

func markTitle(guardianID, childID, mediaID int, hidden bool) error {
	if err := RequireGuardian(guardianID, childID); err != nil {
		return err
	}
	t, err := titleOf(mediaID)
	if err != nil {
		return err
	}
	// Une fiche n'est retenue que pour un titre hors de TMDB (markSQL).
	media := sql.NullInt64{Int64: int64(t.mediaID), Valid: t.tmdbID == 0}
	// Refaire le même choix ne change ni sa date ni son auteur : « Ajouté pour
	// toi » ne remonte pas un titre que l'enfant a déjà.
	if _, err := database.DB.Exec(`
		INSERT INTO child_titles (child_id, media_type, tmdb_id, media_id, added_by, hidden)
		VALUES (?, ?, ?, ?, ?, ?)
		ON CONFLICT DO UPDATE SET hidden = excluded.hidden, added_by = excluded.added_by, added_at = CURRENT_TIMESTAMP
		WHERE child_titles.hidden <> excluded.hidden`,
		childID, t.mediaType, t.tmdbID, media, guardianID, hidden); err != nil {
		return fmt.Errorf("mark media %d for child %d (hidden %t): %w", mediaID, childID, hidden, err)
	}
	return nil
}

// RemoveTitle efface le choix d'un parent, celui-ci ou un autre : un titre
// ajouté ou caché redevient l'affaire de son âge.
func RemoveTitle(guardianID, childID, mediaID int) error {
	if err := RequireGuardian(guardianID, childID); err != nil {
		return err
	}
	t, err := titleOf(mediaID)
	if err != nil {
		return err
	}
	if _, err := database.DB.Exec(`
		DELETE FROM child_titles
		WHERE child_id = ? AND media_type = ?
		  AND CASE WHEN ? > 0 THEN tmdb_id = ? ELSE media_id = ? END`,
		childID, t.mediaType, t.tmdbID, t.tmdbID, t.mediaID); err != nil {
		return fmt.Errorf("remove media %d from child %d: %w", mediaID, childID, err)
	}
	return nil
}

// ChildrenMarking rend les profils enfants à qui ce titre a été ajouté, et ceux
// à qui il a été caché. L'app les garde avec un fichier téléchargé, qu'elle
// filtre seule hors ligne.
func ChildrenMarking(mediaID int) (added, hidden []int, err error) {
	t, err := titleOf(mediaID)
	if err != nil {
		return nil, nil, err
	}
	rows, err := database.DB.Query(`
		SELECT child.id, `+hiddenSQL("child.id", "m")+` FROM users child
		JOIN medias m ON m.id = ?
		WHERE child.child_max_age > 0 AND (`+addedSQL("child.id", "m")+` OR `+hiddenSQL("child.id", "m")+`)
		ORDER BY child.id`, t.mediaID)
	if err != nil {
		return nil, nil, fmt.Errorf("list children marking media %d: %w", mediaID, err)
	}
	defer rows.Close()
	for rows.Next() {
		var id int
		var isHidden bool
		if err := rows.Scan(&id, &isHidden); err != nil {
			return nil, nil, fmt.Errorf("scan child marking media %d: %w", mediaID, err)
		}
		if isHidden {
			hidden = append(hidden, id)
		} else {
			added = append(added, id)
		}
	}
	if err := rows.Err(); err != nil {
		return nil, nil, fmt.Errorf("list children marking media %d: %w", mediaID, err)
	}
	return added, hidden, nil
}

// SetGuardians remplace les parents d'un profil enfant. Ce qu'un parent retiré
// avait ajouté reste : l'enfant ne perd pas sa série parce que la liste change.
func SetGuardians(childID int, guardianIDs []int) error {
	tx, err := database.DB.Begin()
	if err != nil {
		return fmt.Errorf("set guardians of child %d: %w", childID, err)
	}
	defer tx.Rollback()
	if _, err := tx.Exec(`DELETE FROM child_guardians WHERE child_id = ?`, childID); err != nil {
		return fmt.Errorf("clear guardians of child %d: %w", childID, err)
	}
	for _, id := range guardianIDs {
		var adult bool
		if err := tx.QueryRow(`SELECT EXISTS (
			SELECT 1 FROM users WHERE id = ? AND child_max_age = 0)`, id).Scan(&adult); err != nil {
			return fmt.Errorf("check guardian %d: %w", id, err)
		}
		if !adult {
			return ErrBadGuardian
		}
		if _, err := tx.Exec(`INSERT OR IGNORE INTO child_guardians (child_id, guardian_id) VALUES (?, ?)`,
			childID, id); err != nil {
			return fmt.Errorf("add guardian %d to child %d: %w", id, childID, err)
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("set guardians of child %d: %w", childID, err)
	}
	return nil
}
