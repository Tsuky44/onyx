package parental

import (
	"errors"
	"reflect"
	"testing"

	"project-player/server/database"
)

// seedFamily ajoute au catalogue un second enfant, un second adulte, et fait de
// « parent » (1) le parent d'« enfant » (2).
func seedFamily(t *testing.T) {
	t.Helper()
	seedCatalogue(t)
	if _, err := database.DB.Exec(`INSERT INTO users (id, username, password_hash, child_max_age) VALUES
		(3, 'cadet', 'x', 10), (4, 'voisin', 'x', 0)`); err != nil {
		t.Fatal(err)
	}
	if err := SetGuardians(2, []int{1}); err != nil {
		t.Fatal(err)
	}
}

func expectVisible(t *testing.T, userID, mediaID int, visible bool) {
	t.Helper()
	limit := limitOf(t, userID)
	got, err := limit.Allows(mediaID)
	if err != nil || got != visible {
		t.Errorf("compte %d, fiche %d : %v, %v, attendu %v", userID, mediaID, got, err, visible)
	}
}

// Un titre ajouté s'ouvre à cet enfant et à lui seul, avec ses épisodes et ses
// autres versions ; repris, il se cache de nouveau.
func TestAParentOpensATitleToTheirChildOnly(t *testing.T) {
	seedFamily(t)
	for _, id := range []int{30, 11, 13} { // une série, un film en deux versions, une vidéo de famille
		if err := AddTitle(1, 2, id); err != nil {
			t.Fatalf("AddTitle(%d) : %v", id, err)
		}
		if err := AddTitle(1, 2, id); err != nil {
			t.Fatalf("ajouter deux fois %d : %v", id, err)
		}
	}
	for _, id := range []int{30, 31, 32, 33, 11, 14, 13} {
		expectVisible(t, 2, id, true)
		expectVisible(t, 3, id, false)
	}
	expectVisible(t, 2, 12, false)
	titles, err := limitOf(t, 2).Titles()
	if err != nil || !titles.Has(30) || !titles.Has(14) || titles.Has(12) {
		t.Errorf("Titles = %+v, %v", titles, err)
	}

	if err := RemoveTitle(1, 2, 30); err != nil {
		t.Fatal(err)
	}
	if err := RemoveTitle(1, 2, 13); err != nil {
		t.Fatal(err)
	}
	expectVisible(t, 2, 32, false)
	expectVisible(t, 2, 13, false)
	expectVisible(t, 2, 11, true)
}

// Un ajout suit le titre, pas le fichier : la fiche corrigée en un autre film
// ne garde pas l'autorisation de l'ancien.
func TestAnAddedTitleDoesNotStickToACorrectedFile(t *testing.T) {
	seedFamily(t)
	if err := AddTitle(1, 2, 12); err != nil {
		t.Fatal(err)
	}
	if err := AddTitle(1, 2, 13); err != nil {
		t.Fatal(err)
	}
	expectVisible(t, 2, 12, true)
	if _, err := database.DB.Exec(`UPDATE medias SET tmdb_id = 694 WHERE id IN (12, 13)`); err != nil {
		t.Fatal(err)
	}
	expectVisible(t, 2, 12, false)
	expectVisible(t, 2, 13, false)
}

func TestOnlyAParentChangesWhatTheChildSees(t *testing.T) {
	seedFamily(t)
	for name, try := range map[string]func() error{
		"un autre adulte":         func() error { return AddTitle(4, 2, 30) },
		"l'enfant d'un autre":     func() error { return AddTitle(1, 3, 30) },
		"l'enfant pour lui-même":  func() error { return AddTitle(2, 2, 30) },
		"un retrait par un tiers": func() error { return RemoveTitle(4, 2, 30) },
	} {
		if err := try(); !errors.Is(err, ErrNotGuardian) {
			t.Errorf("%s : %v", name, err)
		}
	}
	if err := AddTitle(1, 2, 404); !errors.Is(err, ErrNotFound) {
		t.Errorf("fiche inconnue : %v", err)
	}

	for _, bad := range [][]int{{4, 3}, {2}, {404}} {
		if err := SetGuardians(2, bad); !errors.Is(err, ErrBadGuardian) {
			t.Errorf("SetGuardians(%v) : %v", bad, err)
		}
	}
	if err := AddTitle(1, 2, 30); err != nil {
		t.Fatalf("une liste refusée ne change rien : %v", err)
	}

	// Un parent devenu profil enfant n'ouvre plus rien, et un compte qui n'est
	// plus un profil enfant n'a plus rien à recevoir.
	for _, stmt := range []string{
		`UPDATE users SET child_max_age = 12 WHERE id = 1`,
		`UPDATE users SET child_max_age = 0 WHERE id IN (1, 2)`,
	} {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
		if err := AddTitle(1, 2, 11); !errors.Is(err, ErrNotGuardian) {
			t.Errorf("après %q : %v", stmt, err)
		}
	}
}

func TestAParentReadsWhyAChildSeesATitle(t *testing.T) {
	seedFamily(t)
	if err := SetGuardians(3, []int{1, 4, 1}); err != nil {
		t.Fatal(err)
	}
	if err := AddTitle(1, 2, 30); err != nil {
		t.Fatal(err)
	}
	if err := HideTitle(1, 3, 10); err != nil {
		t.Fatal(err)
	}
	age := func(n int) *int { return &n }
	for mediaID, want := range map[int]TitleChildren{
		32: {Age: age(18), Children: []ChildAccess{{ID: 3, Username: "cadet"}, {ID: 2, Username: "enfant", Added: true, Visible: true}}},
		10: {Age: age(0), Children: []ChildAccess{{ID: 3, Username: "cadet", Hidden: true}, {ID: 2, Username: "enfant", Visible: true}}},
		20: {Age: age(0), Children: []ChildAccess{{ID: 3, Username: "cadet", Visible: true}, {ID: 2, Username: "enfant", Visible: true}}},
		12: {Children: []ChildAccess{{ID: 3, Username: "cadet"}, {ID: 2, Username: "enfant"}}},
	} {
		got, err := ChildrenForTitle(1, mediaID)
		if err != nil || !reflect.DeepEqual(got, want) {
			t.Errorf("fiche %d : %+v, %v, attendu %+v", mediaID, got, err, want)
		}
	}
	if got, err := ChildrenForTitle(2, 30); err != nil || len(got.Children) != 0 {
		t.Errorf("sans enfant : %+v, %v", got, err)
	}

	for mediaID, want := range map[int][2][]int{32: {{2}, nil}, 10: {nil, {3}}, 20: {nil, nil}} {
		added, hidden, err := ChildrenMarking(mediaID)
		if err != nil || !reflect.DeepEqual([2][]int{added, hidden}, want) {
			t.Errorf("ChildrenMarking(%d) = %v, %v, %v, attendu %v", mediaID, added, hidden, err, want)
		}
	}
}

// Cacher l'emporte sur l'âge, pour cet enfant seulement, avec les épisodes et
// les autres versions. Ajouter puis cacher ne laisse que le dernier choix.
func TestAParentHidesATitleOfTheirChildsAge(t *testing.T) {
	seedFamily(t)
	for _, id := range []int{10, 22} {
		if err := HideTitle(1, 2, id); err != nil {
			t.Fatalf("HideTitle(%d) : %v", id, err)
		}
	}
	for _, id := range []int{10, 20, 21, 22} {
		expectVisible(t, 2, id, false)
		expectVisible(t, 3, id, true)
	}
	if titles, err := limitOf(t, 2).Titles(); err != nil || titles.Has(10) || titles.Has(20) {
		t.Errorf("Titles = %+v, %v", titles, err)
	}

	for _, step := range []struct {
		change  func(guardianID, childID, mediaID int) error
		visible bool
	}{{AddTitle, true}, {HideTitle, false}, {RemoveTitle, true}} {
		if err := step.change(1, 2, 10); err != nil {
			t.Fatal(err)
		}
		expectVisible(t, 2, 10, step.visible)
	}
	if err := HideTitle(4, 2, 10); !errors.Is(err, ErrNotGuardian) {
		t.Errorf("caché par un tiers : %v", err)
	}
}

// « Sélection seulement » : l'âge ne compte plus, seuls les ajouts se voient.
func TestSelectionOnlyShowsNothingButTheAddedTitles(t *testing.T) {
	seedFamily(t)
	if err := AddTitle(1, 2, 30); err != nil {
		t.Fatal(err)
	}
	if err := SetChildView(1, 2, 10, true); err != nil {
		t.Fatal(err)
	}
	expectVisible(t, 2, 32, true)
	for _, id := range []int{10, 20, 22, 11} {
		expectVisible(t, 2, id, false)
	}
	if got, err := ChildrenForTitle(1, 10); err != nil || got.Children[0].Visible || !got.Children[0].SelectionOnly {
		t.Errorf("un titre de son âge hors de la sélection : %+v, %v", got, err)
	}
	if err := SetChildView(1, 2, 12, false); err != nil {
		t.Fatal(err)
	}
	expectVisible(t, 2, 10, true)

	for name, err := range map[string]error{
		"par un tiers":          SetChildView(4, 2, 12, false),
		"par l'enfant lui-même": SetChildView(2, 2, 17, false),
	} {
		if !errors.Is(err, ErrNotGuardian) {
			t.Errorf("%s : %v", name, err)
		}
	}
	// Rendre un compte ordinaire lui rendrait ses droits : pas un parent.
	if err := SetChildView(1, 2, 0, false); !errors.Is(err, ErrBadAge) {
		t.Errorf("âge 0 : %v", err)
	}
}

// Effacer un compte ou une fiche emporte ses lignes, et l'ajout d'un parent
// parti reste à l'enfant.
func TestDeletingAccountsAndFilesLeavesNoTrace(t *testing.T) {
	seedFamily(t)
	for _, id := range []int{30, 13} {
		if err := AddTitle(1, 2, id); err != nil {
			t.Fatal(err)
		}
	}
	count := func(table string) int {
		t.Helper()
		var n int
		if err := database.DB.QueryRow(`SELECT COUNT(*) FROM ` + table).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	exec := func(stmt string) {
		t.Helper()
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	exec(`DELETE FROM users WHERE id = 1`)
	if count("child_guardians") != 0 || count("child_titles") != 2 {
		t.Errorf("après le départ du parent : %d parents, %d titres", count("child_guardians"), count("child_titles"))
	}
	expectVisible(t, 2, 30, true)
	exec(`DELETE FROM medias WHERE id = 13`)
	if count("child_titles") != 1 {
		t.Errorf("la vidéo effacée laisse %d titres", count("child_titles"))
	}
	exec(`DELETE FROM users WHERE id = 2`)
	if count("child_titles") != 0 {
		t.Errorf("le compte effacé laisse %d titres", count("child_titles"))
	}
}
