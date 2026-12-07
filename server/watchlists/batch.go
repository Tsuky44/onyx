package watchlists

import (
	"errors"
	"fmt"
	"strings"

	"project-player/server/models"
)

// L'ajout groupé : toute une proposition (des catégories et leurs titres)
// entre dans la liste d'un seul geste, et se retire d'un seul geste. Voir
// l'ADR 2026-12-07-fytroz-un-assistant-compose-une-liste.
//
// Une transaction pour le tout : une proposition de vingt titres ne laisse pas
// la liste à moitié remplie quand le dixième est refusé.

// MaxBatchTitles borne un ajout groupé : assez pour une saga entière, pas
// assez pour remplir une liste d'un seul appel.
const MaxBatchTitles = 200

// BatchSection est une catégorie à remplir. Un Name vide range ses titres hors
// catégorie.
type BatchSection struct {
	Name   string
	Titles []BatchTitle
}

// BatchTitle est un titre à ranger : une fiche du serveur (MediaID), sinon un
// titre du catalogue.
type BatchTitle struct {
	MediaID int
	Catalog CatalogTitle
}

// AddBatch range des titres dans une liste que le compte peut remplir, par
// catégories. Une catégorie qui existe déjà (à la casse près) est réutilisée,
// les autres sont créées à la suite. Un titre déjà dans la liste reste où ses
// auteurs l'ont rangé. Le résultat ne nomme que ce que l'appel a créé : c'est
// ce qu'une annulation retire.
func (s *Store) AddBatch(viewerID, listID int, sections []BatchSection) (models.WatchListBatch, error) {
	out := models.WatchListBatch{ItemIDs: []int{}, SectionIDs: []int{}}
	total := 0
	for _, sec := range sections {
		total += len(sec.Titles)
	}
	if total == 0 || total > MaxBatchTitles {
		return out, ErrInvalid
	}
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return out, err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée

	existing, err := s.sections(tx, listID)
	if err != nil {
		return out, err
	}
	count, last := len(existing), 0
	for _, sec := range existing {
		if sec.Position > last {
			last = sec.Position
		}
	}

	for _, sec := range sections {
		if len(sec.Titles) == 0 {
			continue
		}
		sectionID := 0
		if strings.TrimSpace(sec.Name) != "" {
			name, err := normalizeSectionName(sec.Name)
			if err != nil {
				return out, err
			}
			for _, known := range existing {
				// EqualFold et non LOWER() de SQLite, qui ne plie que l'ASCII.
				if strings.EqualFold(known.Name, name) {
					sectionID = known.ID
					break
				}
			}
			if sectionID == 0 {
				if count >= MaxSectionsPerList {
					return out, ErrTooMany
				}
				last++
				res, err := tx.Exec(`
					INSERT INTO watch_list_sections (list_id, name, position, created_at) VALUES (?, ?, ?, ?)`,
					listID, name, last, s.nowMillis())
				if err != nil {
					return out, fmt.Errorf("insert watch list section: %w", err)
				}
				id, err := res.LastInsertId()
				if err != nil {
					return out, fmt.Errorf("watch list section id: %w", err)
				}
				sectionID = int(id)
				count++
				existing = append(existing, models.WatchListSection{ID: sectionID, Name: name, Position: last})
				out.SectionIDs = append(out.SectionIDs, sectionID)
			}
		}

		var fresh []int
		for _, title := range sec.Titles {
			id, snap, err := batchIdentity(tx, title)
			if err != nil {
				return out, err
			}
			itemID, created, err := s.insert(tx, listID, id, snap)
			if err != nil {
				return out, err
			}
			if created {
				fresh = append(fresh, itemID)
			}
		}
		// Hors catégorie, insert a déjà rangé les nouveaux titres à la fin.
		if sectionID > 0 {
			if err := placeItems(tx, listID, sectionID, fresh); err != nil {
				return out, err
			}
		}
		out.ItemIDs = append(out.ItemIDs, fresh...)
	}

	if err := s.touch(tx, listID); err != nil {
		return out, err
	}
	if err := tx.Commit(); err != nil {
		return out, fmt.Errorf("add watch list batch: commit: %w", err)
	}
	return out, nil
}

func batchIdentity(q querier, t BatchTitle) (identity, snapshot, error) {
	if t.MediaID > 0 {
		id, snap, err := mediaIdentity(q, t.MediaID)
		if errors.Is(err, ErrNotFound) {
			// La liste existe ; c'est la fiche qui manque.
			return identity{}, snapshot{}, ErrInvalid
		}
		return id, snap, err
	}
	c, err := normalizeCatalogTitle(t.Catalog)
	if err != nil {
		return identity{}, snapshot{}, err
	}
	poster := ""
	if c.PosterPath != "" {
		poster = tmdbPosterBase + c.PosterPath
	}
	return identity{mediaType: c.MediaType, tmdbID: c.TMDBID},
		snapshot{title: c.Title, posterURL: poster, releaseDate: c.ReleaseDate}, nil
}

// RemoveBatch défait un ajout groupé : les titres nommés quittent la liste, et
// les catégories nommées disparaissent si elles sont vides. Une catégorie où
// quelqu'un a rangé autre chose entre-temps reste : l'annulation ne retire que
// ce que l'ajout avait apporté.
func (s *Store) RemoveBatch(viewerID, listID int, itemIDs, sectionIDs []int) error {
	if len(itemIDs)+len(sectionIDs) == 0 || len(itemIDs) > MaxBatchTitles || len(sectionIDs) > MaxSectionsPerList {
		return ErrInvalid
	}
	tx, err := s.editing(viewerID, listID)
	if err != nil {
		return err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée
	if len(itemIDs) > 0 {
		args := append(intArgs(itemIDs), listID)
		if _, err := tx.Exec(fmt.Sprintf(
			`DELETE FROM watch_list_items WHERE id IN (%s) AND list_id = ?`, placeholders(len(itemIDs))),
			args...); err != nil {
			return fmt.Errorf("delete watch list batch items: %w", err)
		}
	}
	if len(sectionIDs) > 0 {
		args := append(intArgs(sectionIDs), listID)
		if _, err := tx.Exec(fmt.Sprintf(`
			DELETE FROM watch_list_sections
			WHERE id IN (%s) AND list_id = ?
			  AND NOT EXISTS (SELECT 1 FROM watch_list_items i WHERE i.section_id = watch_list_sections.id)`,
			placeholders(len(sectionIDs))), args...); err != nil {
			return fmt.Errorf("delete watch list batch sections: %w", err)
		}
	}
	if err := s.touch(tx, listID); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("remove watch list batch: commit: %w", err)
	}
	return nil
}
