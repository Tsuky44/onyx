package hoststats

import (
	"sync"
	"time"
)

// cpuTimes : les compteurs cumulés depuis le démarrage de la machine, tous
// processeurs confondus, dans l'unité de la plateforme.
type cpuTimes struct {
	idle  uint64
	total uint64
}

// usage : la part de temps où les processeurs ont travaillé entre deux
// relevés, entre 0 et 1. Faux si les compteurs n'ont pas avancé (ou ont été
// remis à zéro) : il n'y a rien à mesurer.
func usage(prev, cur cpuTimes) (float64, bool) {
	if cur.total <= prev.total || cur.idle < prev.idle {
		return 0, false
	}
	total := cur.total - prev.total
	idle := cur.idle - prev.idle
	if idle > total {
		return 0, false
	}
	return float64(total-idle) / float64(total), true
}

// Le premier relevé n'a rien à quoi se comparer : on en prend un second un
// quart de seconde plus tard. Ensuite, la mesure couvre l'intervalle depuis la
// question précédente — 15 s au rythme du tableau de bord —, une moyenne
// plus juste qu'un instantané, et rien ne tourne en fond entre deux questions.
const (
	firstWindow = 250 * time.Millisecond
	minWindow   = time.Second
)

var cpu = struct {
	sync.Mutex
	last     cpuTimes
	lastAt   time.Time
	fraction float64
	known    bool
	read     func() (cpuTimes, error)
	sleep    func(time.Duration)
}{read: readCPUTimes, sleep: time.Sleep}

// CPUUsage rend l'occupation de la machine entière (pas seulement d'Onyx),
// entre 0 et 1. Faux quand la plateforme ne la donne pas.
func CPUUsage() (float64, bool) {
	cpu.Lock()
	defer cpu.Unlock()

	// Deux admins qui regardent en même temps : la seconde question, trop
	// proche, reprend la mesure de la première au lieu d'un delta minuscule.
	if cpu.known && time.Since(cpu.lastAt) < minWindow {
		return cpu.fraction, true
	}
	cur, err := cpu.read()
	if err != nil {
		return 0, false
	}
	if cpu.lastAt.IsZero() {
		cpu.sleep(firstWindow)
		prev := cur
		if cur, err = cpu.read(); err != nil {
			return 0, false
		}
		cpu.last = prev
	}
	fraction, ok := usage(cpu.last, cur)
	cpu.last, cpu.lastAt = cur, time.Now()
	if !ok {
		return cpu.fraction, cpu.known
	}
	cpu.fraction, cpu.known = fraction, true
	return fraction, true
}
