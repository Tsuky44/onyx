package watchlists

import (
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"unicode"
	"unicode/utf8"

	"project-player/server/models"
)

// Les catégories d'une liste (« Phase 1 », « Phase 2 ») et l'ordre choisi à la
// main de ses titres. Qui peut remplir la liste la range : son propriétaire et
// les invités qui la remplissent. Voir l'ADR
// 2026-12-06-fytroz-les-listes-se-rangent-par-categories.

// normalizeSectionName retire les blancs autour du nom et refuse un nom vide,
// trop long ou fait de caractères de contrôle.
func normalizeSectionName(name string) (string, error) {
	name = strings.Join(strings.Fields(name), " ")
	if name == "" || utf8.RuneCountInString(name) > MaxSectionNameRunes ||
		strings.IndexFunc(name, func(r rune) bool { return !unicode.IsPrint(r) }) >= 0 {
		return "", ErrInvalid
	}
	return name, nil
}

// sections lit les catégories d'une liste, dans leur ordre.
func (s *Store) sections(q querier, listID int) ([]models.WatchListSection, error) {
	rows, err := q.Query(`
		SELECT id, name, position FROM watch_list_sections
		WHERE list_id = ? ORDER BY position, id`, listID)
	if err != nil {
		return nil, fmt.Errorf("query watch list sections: %w", err)
	}
	defer rows.Close()
	out := []models.WatchListSection{}
	for rows.Next() {
		var sec models.WatchListSection
		if err := rows.Scan(&sec.ID, &sec.Name, &sec.Position); err != nil {
			return nil, fmt.Errorf("scan watch list section: %w", err)
		}
		out = append(out, sec)
	}
	return out, rows.Err()
}

// sectionNameTaken dit si une autre catégorie de la liste porte déjà ce nom,
// sans tenir compte de la casse : « phase 1 » et « Phase 1 » se confondraient
// à l'écran.
func sectionNameTaken(q querier, listID, exceptID int, name string) (bool, error) {
	rows, err := q.Query(`SELECT id, name FROM watch_list_sections WHERE list_id = ?`, listID)
	if err != nil {
		return false, fmt.Errorf("query watch list section names: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var id int
		var other string
		if err := rows.Scan(&id, &other); err != nil {
			return false, fmt.Errorf("scan watch list section name: %w", err)
		}
		// EqualFold et non LOWER() de SQLite, qui ne plie que l'ASCII.
		if id != exceptID && strings.EqualFold(other, name) {
			return true, nil
		}
	}
	return false, rows.Err()
}

// touch date la dernière modification de la liste.
func (s *Store) touch(q querier, listID int) error {
	if _, err := q.Exec(`UPDATE watch_lists SET updated_at = ? WHERE id = ?`, s.nowMillis(), listID); err != nil {
		return fmt.Errorf("touch watch list: %w", err)
	}
	return nil
}

// editing ouvre une transaction sur une liste que le compte peut remplir.
// L'appelant la valide ; le Rollback différé est sans effet ensuite.
func (s *Store) editing(viewerID, listID int) (*sql.Tx, error) {
	tx, err := s.db.Begin()
	if err != nil {
		return nil, fmt.Errorf("edit watch list: begin: %w", err)
	}
	if _, err := s.editableKind(tx, viewerID, listID); err != nil {
		tx.Rollback() //nolint:errcheck // rien n'a été écrit
		return nil, err
	}
	return tx, nil
}

// CreateSection ajoute une catégorie à la fin de la liste.
func (s *Store) CreateSection(viewerID, listID int, name string) (models.WatchListSection, error) {
	name, err := normalizeSectionName(name)
	if err != nil {
		return models.WatchListSection{}, err
	}
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return models.WatchListSection{}, err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	var count, last int
	if err := tx.QueryRow(`
		SELECT COUNT(*), COALESCE(MAX(position), 0) FROM watch_list_sections WHERE list_id = ?`,
		listID).Scan(&count, &last); err != nil {
		return models.WatchListSection{}, fmt.Errorf("count watch list sections: %w", err)
	}
	if count >= MaxSectionsPerList {
		return models.WatchListSection{}, ErrTooMany
	}
	if taken, err := sectionNameTaken(tx, listID, 0, name); err != nil {
		return models.WatchListSection{}, err
	} else if taken {
		return models.WatchListSection{}, ErrDuplicate
	}
	res, err := tx.Exec(`
		INSERT INTO watch_list_sections (list_id, name, position, created_at) VALUES (?, ?, ?, ?)`,
		listID, name, last+1, s.nowMillis())
	if err != nil {
		return models.WatchListSection{}, fmt.Errorf("insert watch list section: %w", err)
	}
	id, err := res.LastInsertId()
	if err != nil {
		return models.WatchListSection{}, fmt.Errorf("watch list section id: %w", err)
	}
	if err := s.touch(tx, listID); err != nil {
		return models.WatchListSection{}, err
	}
	if err := tx.Commit(); err != nil {
		return models.WatchListSection{}, fmt.Errorf("create watch list section: commit: %w", err)
	}
	return models.WatchListSection{ID: int(id), Name: name, Position: last + 1}, nil
}

// RenameSection renomme une catégorie de la liste.
func (s *Store) RenameSection(viewerID, listID, sectionID int, name string) error {
	name, err := normalizeSectionName(name)
	if err != nil {
		return err
	}
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	if taken, err := sectionNameTaken(tx, listID, sectionID, name); err != nil {
		return err
	} else if taken {
		return ErrDuplicate
	}
	res, err := tx.Exec(`UPDATE watch_list_sections SET name = ? WHERE id = ? AND list_id = ?`,
		name, sectionID, listID)
	if err != nil {
		return fmt.Errorf("rename watch list section: %w", err)
	}
	if n, err := res.RowsAffected(); err != nil {
		return fmt.Errorf("rename watch list section: %w", err)
	} else if n == 0 {
		return ErrNotFound
	}
	if err := s.touch(tx, listID); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("rename watch list section: commit: %w", err)
	}
	return nil
}

// DeleteSection supprime une catégorie. Ses titres restent dans la liste, hors
// catégorie, à la suite de ceux qui y étaient déjà et dans l'ordre qu'ils
// avaient.
func (s *Store) DeleteSection(viewerID, listID, sectionID int) error {
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	var exists int
	err = tx.QueryRow(`SELECT 1 FROM watch_list_sections WHERE id = ? AND list_id = ?`,
		sectionID, listID).Scan(&exists)
	if errors.Is(err, sql.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return fmt.Errorf("load watch list section: %w", err)
	}
	freed, err := itemIDsOf(tx, `
		SELECT id FROM watch_list_items WHERE list_id = ? AND section_id = ?
		ORDER BY position, id`, listID, sectionID)
	if err != nil {
		return err
	}
	if err := placeItems(tx, listID, 0, freed); err != nil {
		return err
	}
	if _, err := tx.Exec(`DELETE FROM watch_list_sections WHERE id = ?`, sectionID); err != nil {
		return fmt.Errorf("delete watch list section: %w", err)
	}
	if err := s.touch(tx, listID); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("delete watch list section: commit: %w", err)
	}
	return nil
}

// OrderSections range les catégories dans l'ordre donné. Celles que l'appel ne
// nomme pas (un autre appareil vient d'en créer une) gardent leur ordre, à la
// suite ; un identifiant qui n'est pas une catégorie de la liste est refusé.
func (s *Store) OrderSections(viewerID, listID int, sectionIDs []int) error {
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	current, err := s.sections(tx, listID)
	if err != nil {
		return err
	}
	known := map[int]bool{}
	for _, sec := range current {
		known[sec.ID] = true
	}
	named := map[int]bool{}
	order := make([]int, 0, len(current))
	for _, id := range sectionIDs {
		if !known[id] || named[id] {
			return ErrInvalid
		}
		named[id] = true
		order = append(order, id)
	}
	for _, sec := range current {
		if !named[sec.ID] {
			order = append(order, sec.ID)
		}
	}
	for i, id := range order {
		if _, err := tx.Exec(`UPDATE watch_list_sections SET position = ? WHERE id = ?`, i+1, id); err != nil {
			return fmt.Errorf("order watch list sections: %w", err)
		}
	}
	if err := s.touch(tx, listID); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("order watch list sections: commit: %w", err)
	}
	return nil
}

// ArrangeItems range des titres dans une catégorie (0 : hors catégorie), dans
// l'ordre donné. Les titres que la catégorie avait déjà et que l'appel ne
// nomme pas restent devant, dans leur ordre : nommer toute la catégorie la
// réordonne, n'en nommer qu'une partie range ces titres à la fin.
func (s *Store) ArrangeItems(viewerID, listID, sectionID int, itemIDs []int) error {
	if sectionID < 0 || len(itemIDs) == 0 || len(itemIDs) > MaxItemsPerList {
		return ErrInvalid
	}
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	if sectionID > 0 {
		var exists int
		err := tx.QueryRow(`SELECT 1 FROM watch_list_sections WHERE id = ? AND list_id = ?`,
			sectionID, listID).Scan(&exists)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return fmt.Errorf("load watch list section: %w", err)
		}
	}
	inList, err := itemIDsOf(tx, `SELECT id FROM watch_list_items WHERE list_id = ?`, listID)
	if err != nil {
		return err
	}
	known := map[int]bool{}
	for _, id := range inList {
		known[id] = true
	}
	named := map[int]bool{}
	for _, id := range itemIDs {
		if !known[id] || named[id] {
			return ErrInvalid
		}
		named[id] = true
	}
	if err := placeItems(tx, listID, sectionID, itemIDs); err != nil {
		return err
	}
	if err := s.touch(tx, listID); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("arrange watch list items: commit: %w", err)
	}
	return nil
}

// placeItems range moved dans la catégorie (0 : hors catégorie), à la suite
// des titres qu'elle garde, puis renumérote toute la catégorie à partir de 1.
func placeItems(tx *sql.Tx, listID, sectionID int, moved []int) error {
	if len(moved) == 0 {
		return nil
	}
	kept, err := itemIDsOf(tx, `
		SELECT id FROM watch_list_items
		WHERE list_id = ? AND COALESCE(section_id, 0) = ?
		ORDER BY position, id`, listID, sectionID)
	if err != nil {
		return err
	}
	isMoved := map[int]bool{}
	for _, id := range moved {
		isMoved[id] = true
	}
	order := make([]int, 0, len(kept)+len(moved))
	for _, id := range kept {
		if !isMoved[id] {
			order = append(order, id)
		}
	}
	order = append(order, moved...)
	var section interface{}
	if sectionID > 0 {
		section = sectionID
	}
	for i, id := range order {
		if _, err := tx.Exec(`
			UPDATE watch_list_items SET section_id = ?, position = ? WHERE id = ? AND list_id = ?`,
			section, i+1, id, listID); err != nil {
			return fmt.Errorf("place watch list item: %w", err)
		}
	}
	return nil
}

// itemIDsOf lit une colonne d'identifiants.
func itemIDsOf(q querier, query string, args ...interface{}) ([]int, error) {
	rows, err := q.Query(query, args...)
	if err != nil {
		return nil, fmt.Errorf("query watch list item ids: %w", err)
	}
	defer rows.Close()
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan watch list item id: %w", err)
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}
