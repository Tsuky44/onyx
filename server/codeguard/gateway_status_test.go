package codeguard

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// gatewayStatus reconnaît un 502 ou un 504 écrit par un handler.
var gatewayStatus = regexp.MustCompile(`http\.Status(BadGateway|GatewayTimeout)\b`)

// gatewayExempt liste les fichiers où ces codes ont leur place.
var gatewayExempt = map[string]string{
	"handlers/downloads_release.go": "un installeur qu'un mandataire télécharge : personne n'en lit le corps",
}

// Un 502 ou un 504 n'arrive pas à l'app : Cloudflare et nginx remplacent son
// corps par leur page d'erreur. « La suppression a échoué » ne disait rien de
// la cause pour cette seule raison. Voir statusDependencyFailed.
func TestNoHandlerAnswersWithAStatusProxiesRewrite(t *testing.T) {
	files, err := filepath.Glob(filepath.Join("..", "handlers", "*.go"))
	if err != nil || len(files) == 0 {
		t.Fatalf("handlers introuvables : %v", err)
	}
	used := map[string]bool{}
	for _, path := range files {
		if strings.HasSuffix(path, "_test.go") {
			continue
		}
		source, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		rel := filepath.ToSlash(strings.TrimPrefix(path, ".."+string(filepath.Separator)))
		if !gatewayStatus.Match(source) {
			continue
		}
		if _, ok := gatewayExempt[rel]; ok {
			used[rel] = true
			continue
		}
		t.Errorf("%s répond 502 ou 504 : un proxy en remplace le corps, et l'app ne reçoit "+
			"jamais l'explication. Utiliser statusDependencyFailed.", rel)
	}
	for rel := range gatewayExempt {
		if !used[rel] {
			t.Errorf("%s ne répond plus ces codes : le retirer de la liste", rel)
		}
	}
}
