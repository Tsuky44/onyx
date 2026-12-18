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
// sans avoir besoin d'aucun droit sur le serveur, et peut le lui reprendre
// (child_titles). Il n'ouvre que le titre, à cet enfant : l'âge conseillé, qui
// vaut pour tous les enfants du serveur, reste l'affaire de l'administrateur.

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

// addedSQL est la condition « ce titre a été ajouté à cet enfant ». child est
// une colonne ou un entier, alias la fiche d'un film ou d'une série.
//
// Comme l'âge, un ajout suit l'identité TMDB : il couvre les deux versions d'un
// film, et ne reste pas collé au fichier quand la fiche est corrigée. Ce qui
// était un dessin animé et se révèle un film d'horreur redevient caché. Une
// vidéo que TMDB ne connaît pas se retient par sa fiche.
func addedSQL(child, alias string) string {
	return fmt.Sprintf(`EXISTS (
			SELECT 1 FROM child_titles added
			WHERE added.child_id = %[1]s AND added.media_type = %[2]s.type
			  AND CASE WHEN COALESCE(%[2]s.tmdb_id, 0) > 0
			           THEN added.tmdb_id = %[2]s.tmdb_id
			           ELSE added.media_id = %[2]s.id END)`, child, alias)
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
		SELECT child.id, child.username, child.child_max_age, `+addedSQL("child.id", "m")+`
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
		if err := rows.Scan(&child.ID, &child.Username, &maxAge, &child.Added); err != nil {
			return TitleChildren{}, fmt.Errorf("scan child of guardian %d: %w", guardianID, err)
		}
		child.Visible = child.Added || (out.Age != nil && *out.Age <= maxAge)
		out.Children = append(out.Children, child)
	}
	if err := rows.Err(); err != nil {
		return TitleChildren{}, fmt.Errorf("list children of guardian %d: %w", guardianID, err)
	}
	return out, nil
}

// requireGuardian refuse un compte qui n'est pas un parent de cet enfant. Un
// parent devenu lui-même profil enfant ne l'est plus, tant qu'il l'est.
func requireGuardian(guardianID, childID int) error {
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
	if err := requireGuardian(guardianID, childID); err != nil {
		return err
	}
	t, err := titleOf(mediaID)
	if err != nil {
		return err
	}
	// Une fiche n'est retenue que pour un titre hors de TMDB (addedSQL).
	media := sql.NullInt64{Int64: int64(t.mediaID), Valid: t.tmdbID == 0}
	if _, err := database.DB.Exec(`
		INSERT OR IGNORE INTO child_titles (child_id, media_type, tmdb_id, media_id, added_by)
		VALUES (?, ?, ?, ?, ?)`, childID, t.mediaType, t.tmdbID, media, guardianID); err != nil {
		return fmt.Errorf("add media %d to child %d: %w", mediaID, childID, err)
	}
	return nil
}

// RemoveTitle reprend un titre ajouté, par ce parent ou par un autre. L'enfant
// le voit encore s'il est de son âge.
func RemoveTitle(guardianID, childID, mediaID int) error {
	if err := requireGuardian(guardianID, childID); err != nil {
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

// AddedFor rend les profils enfants à qui ce titre a été ajouté. L'app les garde
// avec un fichier téléchargé, qu'elle filtre seule hors ligne.
func AddedFor(mediaID int) ([]int, error) {
	t, err := titleOf(mediaID)
	if err != nil {
		return nil, err
	}
	rows, err := database.DB.Query(`
		SELECT child.id FROM users child
		JOIN medias m ON m.id = ?
		WHERE child.child_max_age > 0 AND `+addedSQL("child.id", "m")+`
		ORDER BY child.id`, t.mediaID)
	if err != nil {
		return nil, fmt.Errorf("list children given media %d: %w", mediaID, err)
	}
	defer rows.Close()
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan child given media %d: %w", mediaID, err)
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list children given media %d: %w", mediaID, err)
	}
	return ids, nil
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
