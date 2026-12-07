package hoststats

import (
	"errors"
	"testing"
	"time"
)

func TestUsage_CountsBusyShareBetweenTwoReadings(t *testing.T) {
	got, ok := usage(cpuTimes{idle: 100, total: 200}, cpuTimes{idle: 130, total: 300})
	if !ok || got != 0.7 {
		t.Fatalf("usage = %v, %v; want 0.7, true", got, ok)
	}
}

func TestUsage_RefusesCountersThatDidNotMoveOrWentBack(t *testing.T) {
	for name, cur := range map[string]cpuTimes{
		"immobile":     {idle: 100, total: 200},
		"remis à zéro": {idle: 5, total: 10},
		"idle > total": {idle: 400, total: 250},
	} {
		if _, ok := usage(cpuTimes{idle: 100, total: 200}, cur); ok {
			t.Errorf("%s: usage accepté", name)
		}
	}
}

// Deux questions rapprochées reprennent la même mesure : un delta de
// quelques millisecondes ne dit rien de la charge.
func TestCPUUsage_FirstCallSamplesTwiceThenReusesRecentMeasure(t *testing.T) {
	saved := cpu.read
	savedSleep := cpu.sleep
	t.Cleanup(func() {
		cpu.read, cpu.sleep = saved, savedSleep
		cpu.last, cpu.lastAt, cpu.fraction, cpu.known = cpuTimes{}, time.Time{}, 0, false
	})
	cpu.last, cpu.lastAt, cpu.fraction, cpu.known = cpuTimes{}, time.Time{}, 0, false

	readings := []cpuTimes{{idle: 0, total: 0}, {idle: 50, total: 200}}
	reads := 0
	cpu.read = func() (cpuTimes, error) {
		if reads >= len(readings) {
			return cpuTimes{}, errors.New("plus de relevé")
		}
		reads++
		return readings[reads-1], nil
	}
	slept := time.Duration(0)
	cpu.sleep = func(d time.Duration) { slept += d }

	got, ok := CPUUsage()
	if !ok || got != 0.75 || slept != firstWindow {
		t.Fatalf("premier appel = %v, %v (attente %v); want 0.75, true, %v", got, ok, slept, firstWindow)
	}
	again, ok := CPUUsage()
	if !ok || again != 0.75 || reads != 2 {
		t.Fatalf("second appel = %v, %v après %d relevés; want la mesure reprise", again, ok, reads)
	}
}

func TestDisk_UsedFractionCountsRootReserveAsUsed(t *testing.T) {
	d := Disk{TotalBytes: 1000, FreeBytes: 250}
	if got := d.UsedFraction(); got != 0.75 {
		t.Fatalf("UsedFraction = %v; want 0.75", got)
	}
	if got := (Disk{}).UsedFraction(); got != 0 {
		t.Fatalf("disque vide = %v; want 0", got)
	}
}

func TestVolumes_GroupsFoldersOfTheSameDiskAndSkipsMissingOnes(t *testing.T) {
	a, b := t.TempDir(), t.TempDir()
	vols := Volumes([]string{a, "/ce/dossier/n/existe/pas", b})
	if len(vols) != 1 {
		t.Fatalf("Volumes = %d disques; want 1 (deux dossiers temporaires, un disque)", len(vols))
	}
	if got := vols[0].Paths; len(got) != 2 || got[0] != a || got[1] != b {
		t.Fatalf("Paths = %v; want [%s %s]", got, a, b)
	}
	if vols[0].TotalBytes == 0 || vols[0].FreeBytes > vols[0].TotalBytes {
		t.Fatalf("disque incohérent : %+v", vols[0].Disk)
	}
}
