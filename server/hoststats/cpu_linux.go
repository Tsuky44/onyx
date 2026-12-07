//go:build linux

package hoststats

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
)

// Dans un conteneur, /proc/stat est celui de l'hôte : c'est bien la machine
// qu'on mesure, transcodages des autres services compris.
func readCPUTimes() (cpuTimes, error) {
	f, err := os.Open("/proc/stat")
	if err != nil {
		return cpuTimes{}, err
	}
	defer f.Close()
	return parseProcStat(f)
}

// parseProcStat lit la ligne « cpu » : user nice system idle iowait irq
// softirq steal [guest guest_nice]. guest est déjà compté dans user : on
// s'arrête à steal pour ne pas le compter deux fois. iowait est du temps où
// le processeur attendait le disque sans rien faire : il va avec idle.
func parseProcStat(r io.Reader) (cpuTimes, error) {
	sc := bufio.NewScanner(r)
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 5 || fields[0] != "cpu" {
			continue
		}
		var t cpuTimes
		for i, raw := range fields[1:] {
			if i >= 8 {
				break
			}
			v, err := strconv.ParseUint(raw, 10, 64)
			if err != nil {
				return cpuTimes{}, fmt.Errorf("hoststats: /proc/stat: %w", err)
			}
			t.total += v
			if i == 3 || i == 4 {
				t.idle += v
			}
		}
		return t, nil
	}
	if err := sc.Err(); err != nil {
		return cpuTimes{}, fmt.Errorf("hoststats: /proc/stat: %w", err)
	}
	return cpuTimes{}, fmt.Errorf("hoststats: /proc/stat: no cpu line")
}
