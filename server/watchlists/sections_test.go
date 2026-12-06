package watchlists

import (
	"errors"
	"reflect"
	"strings"
	"testing"

	"project-player/server/models"
)

func mustSection(t *testing.T, s *Store, viewer, listID int, name string) models.WatchListSection {
	t.Helper()
	sec, err := s.CreateSection(viewer, listID, name)
	if err != nil {
		t.Fatalf("CreateSection %q: %v", name, err)
	}
	return sec
}

func mustCatalog(t *testing.T, s *Store, viewer, listID, tmdbID int, title string) models.WatchListItem {
	t.Helper()
	it, err := s.AddCatalogTitle(viewer, listID, CatalogTitle{MediaType: "movie", TMDBID: tmdbID, Title: title})
	if err != nil {
		t.Fatalf("AddCatalogTitle %q: %v", title, err)
	}
	return it
}

// layout rend la liste telle qu'on la lit : chaque catégorie dans l'ordre,
// puis « hors catégorie », avec ses titres dans l'ordre choisi à la main.
func layout(t *testing.T, s *Store, viewer, listID int) string {
	t.Helper()
	d, err := s.Get(viewer, listID)
	if err != nil {
		t.Fatalf("Get: %v", err)
	}
	titles := func(sectionID int) string {
		var in []models.WatchListItem
		for _, it := range d.Items {
			if it.SectionID == sectionID {
				in = append(in, it)
			}
		}
		for i := range in {
			for j := i + 1; j < len(in); j++ {
				if in[j].Position < in[i].Position {
					in[i], in[j] = in[j], in[i]
				}
			}
		}
		names := make([]string, len(in))
		for i, it := range in {
			names[i] = it.Title
		}
		return strings.Join(names, ",")
	}
	var parts []string
	for _, sec := range d.Sections {
		parts = append(parts, sec.Name+"["+titles(sec.ID)+"]")
	}
	parts = append(parts, "-["+titles(0)+"]")
	return strings.Join(parts, " ")
}

// Une liste se range par catégories : un titre arrive hors catégorie, à la
// fin, et se range dans une catégorie à la suite de ceux qu'elle a déjà.
func TestTitlesAreFiledIntoSectionsInTheChosenOrder(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	a := mustCatalog(t, s, alice, list.ID, 1, "A")
	mustCatalog(t, s, alice, list.ID, 2, "B")
	c := mustCatalog(t, s, alice, list.ID, 3, "C")
	d := mustCatalog(t, s, alice, list.ID, 4, "D")
	if got := layout(t, s, alice, list.ID); got != "-[A,B,C,D]" {
		t.Fatalf("before any section: %s", got)
	}

	one := mustSection(t, s, alice, list.ID, "  Phase   1 ")
	two := mustSection(t, s, alice, list.ID, "Phase 2")
	if one.Name != "Phase 1" || one.Position >= two.Position {
		t.Fatalf("sections = %+v, %+v", one, two)
	}
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{c.ID, a.ID}); err != nil {
		t.Fatalf("arrange: %v", err)
	}
	// N'en nommer qu'une partie range à la fin de la catégorie.
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{d.ID}); err != nil {
		t.Fatalf("append: %v", err)
	}
	if got := layout(t, s, alice, list.ID); got != "Phase 1[C,A,D] Phase 2[] -[B]" {
		t.Fatalf("filed: %s", got)
	}
	// Nommer toute la catégorie la réordonne.
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{d.ID, c.ID, a.ID}); err != nil {
		t.Fatalf("reorder: %v", err)
	}
	if err := s.ArrangeItems(alice, list.ID, two.ID, []int{c.ID}); err != nil {
		t.Fatalf("move: %v", err)
	}
	if got := layout(t, s, alice, list.ID); got != "Phase 1[D,A] Phase 2[C] -[B]" {
		t.Fatalf("moved: %s", got)
	}
	// Un nouveau titre arrive hors catégorie, après ceux qui y sont.
	mustCatalog(t, s, alice, list.ID, 5, "E")
	if got := layout(t, s, alice, list.ID); got != "Phase 1[D,A] Phase 2[C] -[B,E]" {
		t.Fatalf("new title: %s", got)
	}
}

// Supprimer une catégorie ne retire rien de la liste : ses titres repassent
// hors catégorie, dans l'ordre qu'ils avaient.
func TestDeletingASectionKeepsItsTitlesInTheList(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	a := mustCatalog(t, s, alice, list.ID, 1, "A")
	b := mustCatalog(t, s, alice, list.ID, 2, "B")
	mustCatalog(t, s, alice, list.ID, 3, "C")
	one := mustSection(t, s, alice, list.ID, "Phase 1")
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{b.ID, a.ID}); err != nil {
		t.Fatal(err)
	}
	if err := s.DeleteSection(alice, list.ID, one.ID); err != nil {
		t.Fatalf("DeleteSection: %v", err)
	}
	if got := layout(t, s, alice, list.ID); got != "-[C,B,A]" {
		t.Fatalf("after delete: %s", got)
	}
	if err := s.DeleteSection(alice, list.ID, one.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("delete twice: %v, want ErrNotFound", err)
	}
}

func sectionNames(t *testing.T, s *Store, viewer, listID int) []string {
	t.Helper()
	d, err := s.Get(viewer, listID)
	if err != nil {
		t.Fatalf("Get: %v", err)
	}
	names := []string{}
	for _, sec := range d.Sections {
		names = append(names, sec.Name)
	}
	return names
}

// Les catégories se rangent comme on veut ; celle qu'un autre appareil vient
// de créer, et que l'appel ne nomme pas, reste à la suite.
func TestSectionsAreReorderedAndRenamed(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	one := mustSection(t, s, alice, list.ID, "Phase 1")
	two := mustSection(t, s, alice, list.ID, "Phase 2")
	three := mustSection(t, s, alice, list.ID, "Phase 3")

	if err := s.OrderSections(alice, list.ID, []int{three.ID, one.ID}); err != nil {
		t.Fatalf("OrderSections: %v", err)
	}
	if got := sectionNames(t, s, alice, list.ID); !reflect.DeepEqual(got, []string{"Phase 3", "Phase 1", "Phase 2"}) {
		t.Fatalf("order = %v", got)
	}
	if err := s.RenameSection(alice, list.ID, two.ID, "Saga de l'infini"); err != nil {
		t.Fatalf("RenameSection: %v", err)
	}
	if got := sectionNames(t, s, alice, list.ID); got[2] != "Saga de l'infini" {
		t.Fatalf("renamed = %v", got)
	}

	for name, err := range map[string]error{
		"same name, other case":   s.RenameSection(alice, list.ID, two.ID, "phase 1"),
		"create an existing name": errOnly(s.CreateSection(alice, list.ID, "PHASE 3")),
	} {
		if !errors.Is(err, ErrDuplicate) {
			t.Errorf("%s: %v, want ErrDuplicate", name, err)
		}
	}
	// Se renommer soi-même à l'identique n'est pas un doublon.
	if err := s.RenameSection(alice, list.ID, one.ID, "Phase 1"); err != nil {
		t.Errorf("rename to its own name: %v", err)
	}
	for name, err := range map[string]error{
		"empty name":            errOnly(s.CreateSection(alice, list.ID, "   ")),
		"too long":              errOnly(s.CreateSection(alice, list.ID, strings.Repeat("é", MaxSectionNameRunes+1))),
		"unknown section order": s.OrderSections(alice, list.ID, []int{one.ID, 9999}),
		"section named twice":   s.OrderSections(alice, list.ID, []int{one.ID, one.ID}),
		"no item":               s.ArrangeItems(alice, list.ID, one.ID, nil),
		"item of no list":       s.ArrangeItems(alice, list.ID, one.ID, []int{9999}),
	} {
		if !errors.Is(err, ErrInvalid) {
			t.Errorf("%s: %v, want ErrInvalid", name, err)
		}
	}
	if err := s.RenameSection(alice, list.ID, 9999, "X"); !errors.Is(err, ErrNotFound) {
		t.Errorf("rename unknown: %v, want ErrNotFound", err)
	}
}

func errOnly(_ models.WatchListSection, err error) error { return err }

// Une catégorie d'une autre liste ne reçoit pas les titres de celle-ci, et un
// titre d'une autre liste ne se range pas ici.
func TestArrangingStaysInsideTheList(t *testing.T) {
	s := newTestStore(t)
	marvel := mustCreate(t, s, alice, "Marvel", false)
	other := mustCreate(t, s, alice, "Autre", false)
	a := mustCatalog(t, s, alice, marvel.ID, 1, "A")
	x := mustCatalog(t, s, alice, other.ID, 2, "X")
	elsewhere := mustSection(t, s, alice, other.ID, "Ailleurs")
	here := mustSection(t, s, alice, marvel.ID, "Ici")

	if err := s.ArrangeItems(alice, marvel.ID, elsewhere.ID, []int{a.ID}); !errors.Is(err, ErrNotFound) {
		t.Errorf("section of another list: %v, want ErrNotFound", err)
	}
	if err := s.ArrangeItems(alice, marvel.ID, here.ID, []int{x.ID}); !errors.Is(err, ErrInvalid) {
		t.Errorf("item of another list: %v, want ErrInvalid", err)
	}
	if err := s.RenameSection(alice, marvel.ID, elsewhere.ID, "Volée"); !errors.Is(err, ErrNotFound) {
		t.Errorf("rename through another list: %v, want ErrNotFound", err)
	}
}

// Qui peut remplir la liste la range : le propriétaire et l'invité qui la
// remplit. Celui qui la voit seulement, ou qui lit une liste partagée, non ;
// une liste privée ne se devine pas.
func TestOnlyThoseWhoFillAListArrangeIt(t *testing.T) {
	s := newTeamStore(t)
	list := mustCreate(t, s, alice, "Marvel", true)
	private := mustCreate(t, s, alice, "Secret", false)
	a := mustCatalog(t, s, alice, list.ID, 1, "A")
	one := mustSection(t, s, alice, list.ID, "Phase 1")

	writes := func(viewer, listID int) map[string]error {
		return map[string]error{
			"create":  errOnly(s.CreateSection(viewer, listID, "Nouvelle")),
			"rename":  s.RenameSection(viewer, listID, one.ID, "Autre"),
			"order":   s.OrderSections(viewer, listID, []int{one.ID}),
			"arrange": s.ArrangeItems(viewer, listID, one.ID, []int{a.ID}),
			"delete":  s.DeleteSection(viewer, listID, one.ID),
		}
	}
	for name, err := range writes(bob, list.ID) {
		if !errors.Is(err, ErrNotOwner) {
			t.Errorf("reader of a shared list, %s: %v, want ErrNotOwner", name, err)
		}
	}
	for name, err := range writes(bob, private.ID) {
		if !errors.Is(err, ErrNotFound) {
			t.Errorf("private list, %s: %v, want ErrNotFound", name, err)
		}
	}
	mustInviteAs(t, s, alice, list.ID, bob, models.WatchListRoleViewer)
	for name, err := range writes(bob, list.ID) {
		if !errors.Is(err, ErrNotOwner) {
			t.Errorf("viewer, %s: %v, want ErrNotOwner", name, err)
		}
	}
	mustInviteAs(t, s, alice, list.ID, bob, models.WatchListRoleEditor)
	if err := s.ArrangeItems(bob, list.ID, one.ID, []int{a.ID}); err != nil {
		t.Errorf("editor arranges: %v", err)
	}
	if _, err := s.CreateSection(bob, list.ID, "Phase 2"); err != nil {
		t.Errorf("editor creates: %v", err)
	}
	if got := layout(t, s, alice, list.ID); got != "Phase 1[A] Phase 2[] -[]" {
		t.Errorf("after the editor: %s", got)
	}
}

func TestSectionsAreBounded(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Marvel", false)
	for i := 0; i < MaxSectionsPerList; i++ {
		mustSection(t, s, alice, list.ID, strings.Repeat("x", i+1))
	}
	if _, err := s.CreateSection(alice, list.ID, "De trop"); !errors.Is(err, ErrTooMany) {
		t.Fatalf("one section too many: %v, want ErrTooMany", err)
	}
}

// Le prochain titre suit l'ordre de la liste : ses catégories dans leur ordre,
// puis les titres hors catégorie.
func TestNextTitleFollowsTheSectionsAndTheChosenOrder(t *testing.T) {
	s := newTestStore(t)
	list := mustCreate(t, s, alice, "Ce soir", false)
	var ids = map[int]int{}
	for _, media := range []int{10, 11} {
		it, err := s.AddServerMedia(alice, list.ID, media)
		if err != nil {
			t.Fatalf("add %d: %v", media, err)
		}
		ids[media] = it.ID
	}
	if _, _, _, next := listByID(t, s, alice, list.ID); next != 10 {
		t.Fatalf("order of addition: next=%d, want 10", next)
	}
	one := mustSection(t, s, alice, list.ID, "Phase 1")
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{ids[11]}); err != nil {
		t.Fatal(err)
	}
	if _, _, _, next := listByID(t, s, alice, list.ID); next != 11 {
		t.Fatalf("a filed title comes first: next=%d, want 11", next)
	}
	if err := s.ArrangeItems(alice, list.ID, one.ID, []int{ids[10], ids[11]}); err != nil {
		t.Fatal(err)
	}
	if _, _, _, next := listByID(t, s, alice, list.ID); next != 10 {
		t.Fatalf("chosen order: next=%d, want 10", next)
	}
}
