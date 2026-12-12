package streaming

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestPressureFor_StopsHoardingBeforeANewSessionWouldBeRefused(t *testing.T) {
	const floor = 1024 << 20
	for _, tt := range []struct {
		freeMB uint64
		want   spacePressure
	}{
		{3072, spaceRoomy}, {1536, spaceRoomy}, {1535, spaceTight}, {1024, spaceTight}, {256, spaceTight}, {255, spaceFull}, {0, spaceFull},
	} {
		if got := pressureFor(tt.freeMB<<20, floor); got != tt.want {
			t.Errorf("%d Mo libres : %v, attendu %v", tt.freeMB, got, tt.want)
		}
	}
	if got := pressureFor(0, 0); got != spaceRoomy {
		t.Errorf("HLS_MIN_FREE_MB=0 retire la garde, donne %v", got)
	}
}

// La panne du 2026-12-12 : un 4K à 40 Mbit/s en pause, dans un espace de 3 Go.
// L'encodeur ne tient que 0,8×, le lecteur relit sa playlist et ne demande plus
// rien : l'avance grandissait jusqu'à remplir l'espace.
func TestPressure_APausedPlayerNeverFillsTheWorkspace(t *testing.T) {
	const (
		total   = uint64(3072) << 20
		floor   = uint64(1024) << 20
		segment = uint64(segmentDuration) * 40_000_000 / 8
	)
	sim := newEdgeSim(t, segmentDuration)
	free := func() uint64 {
		used := uint64(len(sim.durations)) * segment
		if used > total {
			return 0
		}
		return total - used
	}
	for i := 0; i < 15*60; i++ {
		sim.edge.polledAt = sim.now
		run := sim.edge.encoderRuns(sim.now, len(sim.durations), sim.durations, sim.requested)
		if run && pressureFor(free(), floor).allows(len(sim.durations), sim.requested) {
			sim.progress += 0.8
			for sim.progress >= sim.gop {
				sim.progress -= sim.gop
				sim.durations = append(sim.durations, sim.gop)
			}
		}
		sim.now = sim.now.Add(time.Second)
	}
	if free() < floor {
		t.Errorf("il reste %d Mo après un quart d'heure de pause : la reprise serait refusée", free()>>20)
	}
}

// À l'étroit, un film qui se lit garde son avance ; plein, plus rien ne s'écrit.
func TestPressure_APlayingFilmKeepsItsBufferUntilTheDiskIsFull(t *testing.T) {
	if !spaceTight.allows(100, 99) || !spaceTight.allows(100+segmentsAhead-1, 99) {
		t.Error("à l'étroit, le juste-à-temps doit rester")
	}
	if spaceTight.allows(100+segmentsAhead, 99) {
		t.Error("à l'étroit, l'avance d'une pause doit s'arrêter")
	}
	if spaceFull.allows(100, 99) {
		t.Error("plein, FFmpeg écrirait des segments vides")
	}
}

// Une session qui gardait tout (diffusion, vieux client) libère ce qui est lu
// quand la place manque, et seulement alors.
func TestPurgeBehind_UnderPressureFreesWhatWasWatched(t *testing.T) {
	t.Setenv("HLS_RETAIN_MINUTES", "3")
	const written, requested = 200, 180
	newSession := func(p spacePressure) (*TranscodeSession, func() int) {
		s := &TranscodeSession{ID: "cast", TmpDir: t.TempDir(), Variants: 1, lastRequestedSegment: requested, space: p}
		for i := 0; i < written; i++ {
			if err := os.WriteFile(filepath.Join(s.TmpDir, fmt.Sprintf("stream_0_%03d.ts", i)), nil, 0o644); err != nil {
				t.Fatal(err)
			}
		}
		return s, func() int {
			entries, err := os.ReadDir(s.TmpDir)
			if err != nil {
				t.Fatal(err)
			}
			return len(entries)
		}
	}
	for _, tt := range []struct {
		space spacePressure
		kept  int
	}{
		{spaceRoomy, written},
		{spaceTight, written - (requested - 3*60/segmentDuration)},
		{spaceFull, written - (requested - fullRetainSegments)},
	} {
		s, left := newSession(tt.space)
		s.purgeBehind()
		if got := left(); got != tt.kept {
			t.Errorf("pression %v : %d segments gardés, attendu %d", tt.space, got, tt.kept)
		}
	}
}
