package buildinfo

import (
	"os"
	"strings"
	"testing"
)

func TestOnlyKnownTestChannelsAreTestImages(t *testing.T) {
	defer func(old string) { Channel = old }(Channel)
	for channel, want := range map[string]bool{
		"beta":    true,
		"other":   true,
		"release": false,
		"":        false,
		// Un canal que personne n'a prévu ne doit pas ouvrir les préversions à
		// un serveur de production.
		"stable": false,
	} {
		Channel = channel
		if got := TestImage(); got != want {
			t.Errorf("TestImage() on channel %q = %v, want %v", channel, got, want)
		}
	}
}

// Le compilateur ignore sans rien dire un `-X` vers une variable qui n'existe
// pas, et Docker un argument que personne ne lit : un maillon perdu ferait
// retomber les serveurs de test sur la dernière version stable, en silence.
func TestTheImageIsToldItsChannel(t *testing.T) {
	for path, needles := range map[string][]string{
		"../Dockerfile": {
			"ARG CHANNEL=",
			"-X project-player/server/buildinfo.Channel=${CHANNEL}",
			"-X project-player/server/buildinfo.Version=${VERSION}",
		},
		"../../.github/workflows/server.yml": {
			"CHANNEL=${{ steps.meta.outputs.channel }}",
			`CHANNEL="release"`, `CHANNEL="beta"`, `CHANNEL="other"`,
		},
	} {
		raw, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		for _, needle := range needles {
			if !strings.Contains(string(raw), needle) {
				t.Errorf("%s ne contient plus %q", path, needle)
			}
		}
	}
}
