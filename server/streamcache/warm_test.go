package streamcache

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestReadEdgesStopsAtBothEnds(t *testing.T) {
	for name, c := range map[string]struct{ size, want int64 }{
		"vide":                {0, 0},
		"plus court qu'un":    {10, 10},
		"entre un et deux":    {warmEdge + 5, warmEdge + 5},
		"un film, deux bouts": {5 * warmEdge, 2 * warmEdge},
	} {
		path := filepath.Join(t.TempDir(), "film.mkv")
		if err := os.WriteFile(path, make([]byte, c.size), 0o600); err != nil {
			t.Fatal(err)
		}
		got, err := readEdges(path)
		if err != nil || got != c.want {
			t.Errorf("%s : %d octets lus (%v), attendu %d", name, got, err, c.want)
		}
	}
}

func TestReadEdgesReportsMissingFile(t *testing.T) {
	if _, err := readEdges(filepath.Join(t.TempDir(), "absent.mkv")); err == nil {
		t.Fatal("un fichier absent doit rendre une erreur")
	}
}

func TestClaimSkipsRecentAndFull(t *testing.T) {
	w := newWarmer()
	now := time.Now()
	if !w.claim("a", now) || w.claim("a", now) {
		t.Fatal("un même fichier ne se relit pas dans la foulée")
	}
	if !w.claim("a", now.Add(warmAgain)) {
		t.Fatal("un fichier oublié du cache doit pouvoir se relire")
	}
	for _, path := range []string{"b", "c"} {
		if !w.claim(path, now.Add(warmAgain)) {
			t.Fatalf("%s aurait dû obtenir une place", path)
		}
	}
	if w.claim("d", now.Add(warmAgain)) {
		t.Fatal("au-delà de la borne, rien ne doit partir")
	}
}
