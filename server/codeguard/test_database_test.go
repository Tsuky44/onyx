package codeguard

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Un test des handlers ouvre sa base par dbtest.Open. Rejouer les migrations
// dans chacun a mené le paquet à la limite de dix minutes de Go sous -race : la
// release 243 y a échoué, sans qu'aucun test ne soit faux.
func TestHandlerTestsCopyTheMigratedDatabase(t *testing.T) {
	files, err := filepath.Glob(filepath.Join("..", "handlers", "*_test.go"))
	if err != nil || len(files) == 0 {
		t.Fatalf("tests des handlers introuvables : %v", err)
	}
	for _, file := range files {
		source, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(source), "database.InitDB(") {
			t.Errorf("%s rejoue toutes les migrations : ouvrez la base avec dbtest.Open(t)", filepath.Base(file))
		}
	}
}
