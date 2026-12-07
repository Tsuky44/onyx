package watchlists

import (
	"database/sql"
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
	// Season : une saison de la série, fiche du serveur ou titre du catalogue
	// (0 : le titre entier).
	Season int
}

// AddBatch range des titres dans une liste que le compte peut remplir, par
// catégories. Une catégorie qui existe déjà (à la casse près) est réutilisée,
// les autres sont créées à la suite. Un titre déjà dans la liste reste où ses
// auteurs l'ont rangé. Le résultat ne nomme que ce que l'appel a créé : c'est
// ce qu'une annulation retire.
func (s *Store) AddBatch(viewerID, listID int, sections []BatchSection) (models.WatchListBatch, error) {
	return s.addBatch(viewerID, listID, sections, false)
}

// AddBatchReplacing fait de même, et retire de la liste la série entière dont
// le lot range au moins une saison : la série découpée en saisons ne reste pas
// en double à côté d'elles. Le résultat nomme ce qui a été retiré, pour que
// l'annulation le remette. Une série que ce même lot apporte entière reste.
func (s *Store) AddBatchReplacing(viewerID, listID int, sections []BatchSection) (models.WatchListBatch, error) {
	return s.addBatch(viewerID, listID, sections, true)
}

func (s *Store) addBatch(viewerID, listID int, sections []BatchSection, replace bool) (models.WatchListBatch, error) {
	out := models.WatchListBatch{ItemIDs: []int{}, SectionIDs: []int{}}
	// Les séries dont le lot range une saison, dans l'ordre où il les cite.
	var split []identity
	isSplit := map[identity]bool{}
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
			if whole := id.whole(); replace && id.season > 0 && !isSplit[whole] {
				isSplit[whole] = true
				split = append(split, whole)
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

	if out.Replaced, err = s.takeOut(tx, listID, split, out.ItemIDs); err != nil {
		return out, err
	}
	if err := s.touch(tx, listID); err != nil {
		return out, err
	}
	if err := tx.Commit(); err != nil {
		return out, fmt.Errorf("add watch list batch: commit: %w", err)
	}
	return out, nil
}

// whole est le titre entier d'une saison.
func (id identity) whole() identity {
	id.season = 0
	return id
}

// takeOut retire de la liste les séries entières de wholes, sauf celles que le
// lot vient d'y mettre (fresh), et rend de quoi les remettre à leur place.
func (s *Store) takeOut(tx *sql.Tx, listID int, wholes []identity, fresh []int) ([]models.WatchListReplaced, error) {
	isFresh := map[int]bool{}
	for _, id := range fresh {
		isFresh[id] = true
	}
	var out []models.WatchListReplaced
	for _, whole := range wholes {
		itemID, err := findItem(tx, listID, whole)
		if err != nil {
			return nil, err
		}
		if itemID == 0 || isFresh[itemID] {
			continue
		}
		var gone models.WatchListReplaced
		var poster string
		err = tx.QueryRow(`
			SELECT media_type, COALESCE(media_id, 0), tmdb_id, title, poster_url, release_date,
				COALESCE(section_id, 0), position
			FROM watch_list_items WHERE id = ? AND list_id = ?`, itemID, listID).
			Scan(&gone.MediaType, &gone.MediaID, &gone.TMDBID, &gone.Title, &poster, &gone.ReleaseDate,
				&gone.SectionID, &gone.Position)
		if err != nil {
			return nil, fmt.Errorf("read replaced watch list item: %w", err)
		}
		// L'affiche revient sous la forme que l'ajout accepte : le chemin TMDB.
		gone.PosterPath = strings.TrimPrefix(poster, tmdbPosterBase)
		if gone.PosterPath == poster {
			gone.PosterPath = ""
		}
		if _, err := tx.Exec(`DELETE FROM watch_list_items WHERE id = ? AND list_id = ?`, itemID, listID); err != nil {
			return nil, fmt.Errorf("delete replaced watch list item: %w", err)
		}
		out = append(out, gone)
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
		if err != nil {
			return identity{}, snapshot{}, err
		}
		id, err = id.ofSeason(t.Season)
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
	id, err := identity{mediaType: c.MediaType, tmdbID: c.TMDBID}.ofSeason(t.Season)
	return id, snapshot{title: c.Title, posterURL: poster, releaseDate: c.ReleaseDate}, err
}

// RemoveBatch défait un ajout groupé : les titres nommés quittent la liste, et
// les catégories nommées disparaissent si elles sont vides. Une catégorie où
// quelqu'un a rangé autre chose entre-temps reste : l'annulation ne retire que
// ce que l'ajout avait apporté.
func (s *Store) RemoveBatch(viewerID, listID int, itemIDs, sectionIDs []int) error {
	return s.UndoBatch(viewerID, listID, models.WatchListBatch{ItemIDs: itemIDs, SectionIDs: sectionIDs})
}

// UndoBatch défait un ajout groupé, et remet à leur place les séries qu'il
// avait remplacées par leurs saisons. Ce qui revient passe par les mêmes
// contrôles qu'un ajout : le corps de l'annulation vient de l'app.
func (s *Store) UndoBatch(viewerID, listID int, batch models.WatchListBatch) error {
	itemIDs, sectionIDs := batch.ItemIDs, batch.SectionIDs
	if len(itemIDs)+len(sectionIDs)+len(batch.Replaced) == 0 || len(itemIDs) > MaxBatchTitles ||
		len(sectionIDs) > MaxSectionsPerList || len(batch.Replaced) > MaxBatchTitles {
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
	for _, back := range batch.Replaced {
		if err := s.putBack(tx, listID, back); err != nil {
			return err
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

// putBack remet une série remplacée là où elle était : dans sa catégorie si
// elle existe encore, à son rang. Déjà revenue (quelqu'un l'a rajoutée), elle
// reste où elle est.
func (s *Store) putBack(tx *sql.Tx, listID int, back models.WatchListReplaced) error {
	id, snap, err := batchIdentity(tx, BatchTitle{MediaID: back.MediaID, Catalog: CatalogTitle{
		MediaType: back.MediaType, TMDBID: back.TMDBID, Title: back.Title,
		PosterPath: back.PosterPath, ReleaseDate: back.ReleaseDate,
	}})
	if errors.Is(err, ErrInvalid) && back.MediaID > 0 && back.TMDBID > 0 {
		// La fiche a quitté le serveur entre-temps : la série revient comme un
		// titre du catalogue.
		back.MediaID = 0
		return s.putBack(tx, listID, back)
	}
	if err != nil {
		return err
	}
	itemID, created, err := s.insert(tx, listID, id, snap)
	if err != nil || !created || back.Position <= 0 {
		return err
	}
	var section interface{}
	if back.SectionID > 0 {
		var known int
		if err := tx.QueryRow(`SELECT COUNT(*) FROM watch_list_sections WHERE id = ? AND list_id = ?`,
			back.SectionID, listID).Scan(&known); err != nil {
			return fmt.Errorf("find watch list section: %w", err)
		}
		if known > 0 {
			section = back.SectionID
		}
	}
	if _, err := tx.Exec(`UPDATE watch_list_items SET section_id = ?, position = ? WHERE id = ? AND list_id = ?`,
		section, back.Position, itemID, listID); err != nil {
		return fmt.Errorf("place replaced watch list item: %w", err)
	}
	return nil
}
