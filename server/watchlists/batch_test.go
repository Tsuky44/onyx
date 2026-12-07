package watchlists

import (
	"errors"
	"testing"

	"project-player/server/models"
)

// L'ajout groupé et son annulation (ADR
// 2026-12-07-fytroz-un-assistant-compose-une-liste).

func catalogTitle(tmdbID int, title string) BatchTitle {
	return BatchTitle{Catalog: CatalogTitle{MediaType: "movie", TMDBID: tmdbID, Title: title, ReleaseDate: "2008-04-30"}}
}

func sectionOf(t *testing.T, detail models.WatchListDetail, name string) models.WatchListSection {
	t.Helper()
	for _, sec := range detail.Sections {
		if sec.Name == name {
			return sec
		}
	}
	t.Fatalf("pas de catégorie %q dans %+v", name, detail.Sections)
	return models.WatchListSection{}
}

// titlesIn rend les titres d'une catégorie, dans l'ordre choisi.
func titlesIn(detail models.WatchListDetail, sectionID int) []string {
	byPosition := map[int]string{}
	max := 0
	for _, item := range detail.Items {
		if item.SectionID == sectionID {
			byPosition[item.Position] = item.Title
			if item.Position > max {
				max = item.Position
			}
		}
	}
	var out []string
	for p := 1; p <= max; p++ {
		if title, ok := byPosition[p]; ok {
			out = append(out, title)
		}
	}
	return out
}

func TestABatchFillsItsCategoriesInTheOrderGiven(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)

	batch, err := s.AddBatch(alice, list.ID, []BatchSection{
		{Name: "Phase 1", Titles: []BatchTitle{catalogTitle(1726, "Iron Man"), catalogTitle(1724, "L'Incroyable Hulk")}},
		{Name: "Phase 2", Titles: []BatchTitle{catalogTitle(68721, "Iron Man 3")}},
		{Titles: []BatchTitle{{MediaID: 10}}},
	})
	if err != nil {
		t.Fatalf("AddBatch: %v", err)
	}
	if len(batch.ItemIDs) != 4 || len(batch.SectionIDs) != 2 {
		t.Fatalf("créé = %+v, veut 4 titres et 2 catégories", batch)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(detail.Sections) != 2 || detail.Sections[0].Name != "Phase 1" || detail.Sections[1].Name != "Phase 2" {
		t.Fatalf("catégories = %+v", detail.Sections)
	}
	phase1 := titlesIn(detail, sectionOf(t, detail, "Phase 1").ID)
	if len(phase1) != 2 || phase1[0] != "Iron Man" || phase1[1] != "L'Incroyable Hulk" {
		t.Fatalf("Phase 1 = %v, veut l'ordre donné", phase1)
	}
	if loose := titlesIn(detail, 0); len(loose) != 1 || loose[0] != "Matrix" {
		t.Fatalf("hors catégorie = %v, veut la fiche du serveur", loose)
	}
}

// Une catégorie de même nom se réutilise, et un titre que la liste a déjà
// reste où ses auteurs l'ont rangé : seul le nouveau est compté.
func TestABatchKeepsWhatTheListAlreadyHolds(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	existing, err := s.CreateSection(alice, list.ID, "Phase 1")
	if err != nil {
		t.Fatal(err)
	}
	held, err := s.AddCatalogTitle(alice, list.ID, CatalogTitle{MediaType: "movie", TMDBID: 1726, Title: "Iron Man"})
	if err != nil {
		t.Fatal(err)
	}

	batch, err := s.AddBatch(alice, list.ID, []BatchSection{
		{Name: "phase 1", Titles: []BatchTitle{catalogTitle(1726, "Iron Man"), catalogTitle(10138, "Iron Man 2")}},
	})
	if err != nil {
		t.Fatalf("AddBatch: %v", err)
	}
	if len(batch.SectionIDs) != 0 || len(batch.ItemIDs) != 1 || batch.ItemIDs[0] == held.ID {
		t.Fatalf("créé = %+v, veut le seul nouveau titre et aucune catégorie", batch)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got := titlesIn(detail, existing.ID); len(got) != 1 || got[0] != "Iron Man 2" {
		t.Fatalf("Phase 1 = %v, veut le seul nouveau titre", got)
	}
	if loose := titlesIn(detail, 0); len(loose) != 1 || loose[0] != "Iron Man" {
		t.Fatalf("hors catégorie = %v : le titre déjà rangé ne bouge pas", loose)
	}
}

func TestABatchWithARefusedTitleWritesNothing(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)

	_, err := s.AddBatch(alice, list.ID, []BatchSection{
		{Name: "Phase 1", Titles: []BatchTitle{catalogTitle(1726, "Iron Man"), {MediaID: 12}}},
	})
	if !errors.Is(err, ErrInvalid) {
		t.Fatalf("un épisode dans le lot : %v, veut ErrInvalid", err)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(detail.Items) != 0 || len(detail.Sections) != 0 {
		t.Fatalf("la liste a gardé une moitié du lot : %+v %+v", detail.Items, detail.Sections)
	}
}

// Annuler retire ce que le lot avait apporté, et rien d'autre : une catégorie
// où quelqu'un a rangé un titre entre-temps reste.
func TestUndoingABatchRemovesOnlyWhatItBrought(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	batch, err := s.AddBatch(alice, list.ID, []BatchSection{
		{Name: "Phase 1", Titles: []BatchTitle{catalogTitle(1726, "Iron Man")}},
		{Name: "Phase 2", Titles: []BatchTitle{catalogTitle(68721, "Iron Man 3")}},
	})
	if err != nil {
		t.Fatal(err)
	}
	later, err := s.AddServerMedia(alice, list.ID, 10)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.ArrangeItems(alice, list.ID, batch.SectionIDs[1], []int{later.ID}); err != nil {
		t.Fatal(err)
	}

	if err := s.RemoveBatch(alice, list.ID, batch.ItemIDs, batch.SectionIDs); err != nil {
		t.Fatalf("RemoveBatch: %v", err)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(detail.Items) != 1 || detail.Items[0].ID != later.ID {
		t.Fatalf("titres restants = %+v, veut le seul ajouté après", detail.Items)
	}
	if len(detail.Sections) != 1 || detail.Sections[0].Name != "Phase 2" {
		t.Fatalf("catégories restantes = %+v, veut celle qui n'est pas vide", detail.Sections)
	}
}

func TestOnlyWhoFillsAListAddsABatch(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", true)
	lot := []BatchSection{{Titles: []BatchTitle{catalogTitle(1726, "Iron Man")}}}

	if _, err := s.AddBatch(bob, list.ID, lot); !errors.Is(err, ErrNotOwner) {
		t.Fatalf("un lecteur de la liste partagée : %v, veut ErrNotOwner", err)
	}
	if err := s.RemoveBatch(bob, list.ID, []int{1}, nil); !errors.Is(err, ErrNotOwner) {
		t.Fatalf("annulation par un lecteur : %v, veut ErrNotOwner", err)
	}
	if _, err := s.AddBatch(alice, list.ID, nil); !errors.Is(err, ErrInvalid) {
		t.Fatalf("un lot vide : %v, veut ErrInvalid", err)
	}
}
