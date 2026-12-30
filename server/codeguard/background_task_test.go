package codeguard

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Une tâche qu'un handler laisse derrière lui part par safego.Go : dbtest sait
// alors l'attendre. Lancée par « go safego.Run », elle finissait dans la base du
// test suivant et le faisait échouer une fois sur quelques-unes (release 244).
func TestHandlersLaunchTheirTasksWithSafegoGo(t *testing.T) {
	files, err := filepath.Glob(filepath.Join("..", "handlers", "*.go"))
	if err != nil || len(files) == 0 {
		t.Fatalf("handlers introuvables : %v", err)
	}
	for _, file := range files {
		source, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(source), "go safego.Run(") {
			t.Errorf("%s : remplacez « go safego.Run( » par « safego.Go( », que les tests savent attendre", filepath.Base(file))
		}
	}
}
