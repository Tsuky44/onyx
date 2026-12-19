package parental

import (
	"errors"
	"path/filepath"
	"testing"

	"project-player/server/database"
)

func openDB(t *testing.T, statements ...string) {
	t.Helper()
	if _, err := database.InitDB(filepath.Join(t.TempDir(), "parental.db")); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() { database.DB.Close() })
	for _, stmt := range statements {
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatalf("%s: %v", stmt, err)
		}
	}
}

func seedCatalogue(t *testing.T) {
	t.Helper()
	openDB(t,
		`INSERT INTO users (id, username, password_hash, child_max_age) VALUES (1, 'parent', 'x', 0), (2, 'enfant', 'x', 10)`,
		`INSERT INTO medias (id, type, title, tmdb_id) VALUES
			(10, 'movie', 'Totoro', 8392), (11, 'movie', 'Alien', 348), (12, 'movie', 'Inconnu', 999),
			(13, 'movie', 'Vacances', 0), (14, 'movie', 'Alien 4K', 348), (20, 'show', 'Bluey', 82728), (30, 'show', 'Dexter', 1405)`,
		`INSERT INTO medias (id, type, title, parent_id) VALUES (21, 'season', 'S1', 20), (31, 'season', 'S1', 30)`,
		`INSERT INTO medias (id, type, title, parent_id) VALUES (22, 'episode', 'E1', 21), (32, 'episode', 'E1', 31), (33, 'episode', 'sans saison', 30)`,
		`INSERT INTO title_ages (media_type, tmdb_id, min_age) VALUES
			('movie', 8392, 0), ('movie', 348, 16), ('movie', 999, NULL), ('show', 82728, 0), ('show', 1405, 18),
			('show', 348, 0)`)
}

func limitOf(t *testing.T, userID int) Limit {
	t.Helper()
	limit, err := LimitOf(userID)
	if err != nil {
		t.Fatal(err)
	}
	return limit
}

func TestAChildSeesOnlyTitlesKnownToSuitTheirAge(t *testing.T) {
	seedCatalogue(t)
	child, parent := limitOf(t, 2), limitOf(t, 1)
	titles, err := child.Titles()
	if err != nil {
		t.Fatal(err)
	}
	want := map[int]bool{10: true, 11: false, 12: false, 13: false, 20: true, 21: true, 22: true, 30: false, 31: false, 32: false, 33: false, 404: false}
	for id, visible := range want {
		if got, err := child.Allows(id); err != nil || got != visible {
			t.Errorf("enfant, fiche %d : %v, %v, attendu %v", id, got, err, visible)
		}
		if id%10 == 0 && id < 40 && titles.Has(id) != visible {
			t.Errorf("Titles().Has(%d) = %v, attendu %v", id, titles.Has(id), visible)
		}
		if got, err := parent.Allows(id); err != nil || !got {
			t.Errorf("un compte ordinaire n'est pas limité : fiche %d %v, %v", id, got, err)
		}
	}
	if parent.And("m") != "" {
		t.Errorf("la requête d'un compte ordinaire ne doit pas changer : %q", parent.And("m"))
	}
}

func TestAManualAgeWinsAndCoversEveryCopyOfTheTitle(t *testing.T) {
	seedCatalogue(t)
	child := limitOf(t, 2)
	set := func(id int, age *int) {
		t.Helper()
		if err := SetManualAge(id, age); err != nil {
			t.Fatal(err)
		}
	}
	expect := func(id int, visible bool) {
		t.Helper()
		if got, err := child.Allows(id); err != nil || got != visible {
			t.Fatalf("fiche %d : %v, %v, attendu %v", id, got, err, visible)
		}
	}
	zero, adult := 0, 18

	set(11, &zero)
	expect(11, true)
	expect(14, true) // l'autre version du même film
	set(13, &zero)
	expect(13, true)  // une vidéo de famille, sans fiche TMDB
	expect(12, false) // et elle seule
	set(20, &adult)
	expect(22, false) // l'épisode suit sa série

	age, err := AgeOf(22)
	if err != nil || age.Manual == nil || *age.Manual != 18 || age.TMDB == nil || *age.TMDB != 0 || *age.Effective() != 18 {
		t.Fatalf("âge de l'épisode = %+v, %v", age, err)
	}
	set(20, nil)
	expect(22, true)
	if err := SetManualAge(21, &zero); !errors.Is(err, ErrNotFound) {
		t.Fatalf("une saison n'a pas d'âge à elle : %v", err)
	}
}

// Ne pas savoir lire la limite ne veut pas dire « pas de limite ».
func TestAnUnknownAccountIsAnErrorNotAFreePass(t *testing.T) {
	seedCatalogue(t)
	if _, err := LimitOf(404); !errors.Is(err, ErrNotFound) {
		t.Fatalf("err = %v", err)
	}
	if limit := limitOf(t, 0); limit.Restricted() {
		t.Fatal("l'appel de MediaHub sans compte n'est pas limité")
	}
}
