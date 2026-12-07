//go:build linux

package hoststats

import (
	"strings"
	"testing"
)

// guest et guest_nice sont déjà dans user : les recompter gonflerait le total.
func TestParseProcStat_StopsAtStealAndCountsIowaitAsIdle(t *testing.T) {
	const stat = "cpu  10 20 30 400 50 6 7 8 900 900\ncpu0 1 2 3 4 5 6 7 8 0 0\n"
	got, err := parseProcStat(strings.NewReader(stat))
	if err != nil {
		t.Fatal(err)
	}
	if got.total != 531 || got.idle != 450 {
		t.Fatalf("parseProcStat = %+v; want total 531, idle 450", got)
	}
}

func TestParseProcStat_FailsWithoutCPULine(t *testing.T) {
	if _, err := parseProcStat(strings.NewReader("intr 1 2 3\n")); err == nil {
		t.Fatal("parseProcStat accepté sans ligne cpu")
	}
}
