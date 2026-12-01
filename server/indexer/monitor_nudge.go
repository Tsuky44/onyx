package indexer

import (
	"path/filepath"
	"sync/atomic"
	"time"

	"project-player/server/safego"
)

// Un import annoncé par OnyxHub (ADR-0074).
//
// Radarr et Sonarr préviennent OnyxHub dès qu'un fichier est rangé. Sans ce
// signal, le moniteur ne le voit que par une notification du système de
// fichiers — aveugle sur un partage réseau — ou au prochain passage du poll,
// cinq minutes plus tard par défaut. Le signal ne fait rien de plus que ce que
// le moniteur fait déjà : il avance le moment où il regarde.

// nudgeDelay laisse à Radarr/Sonarr le temps de finir : le webhook part quand
// l'import est décidé, le déplacement ou le lien dur peut suivre de peu.
const nudgeDelay = 15 * time.Second

// settledNudgeDelay : sorraa n'annonce un import qu'une fois le fichier placé
// et vérifié. Attendre quinze secondes de plus retardait d'autant le moment
// où le titre devient lisible ; le moniteur garde de toute façon sa propre
// garde (deux regards à settleTime d'écart qui voient la même taille).
const settledNudgeDelay = 2 * time.Second

// nudgePollGap : une saison importée d'un coup envoie un webhook par épisode ;
// un seul passage du poll les couvre tous.
const nudgePollGap = 30 * time.Second

var lastNudgePoll atomic.Int64

// NudgeLibraryMonitor fait regarder le moniteur sans attendre. path est le
// fichier ou le dossier annoncé, tel que Radarr/Sonarr le voient : quand il est
// dans une bibliothèque (mêmes montages), son dossier est parcouru en
// profondeur ; sinon, seul le poll anticipé le trouvera. Sans moniteur, rien
// ne se passe.
func NudgeLibraryMonitor(paths ...string) {
	nudgeLibraryMonitor(nudgeDelay, paths...)
}

// NudgeSettledImport fait de même pour un import que le compagnon dit fini
// (le fichier est en place, entier) : le moniteur regarde presque tout de
// suite, au lieu de laisser le temps à un déplacement de se terminer.
func NudgeSettledImport(paths ...string) {
	nudgeLibraryMonitor(settledNudgeDelay, paths...)
}

func nudgeLibraryMonitor(delay time.Duration, paths ...string) {
	m := activeMonitor()
	if m == nil {
		return
	}
	for _, path := range paths {
		if path == "" {
			continue
		}
		dir := filepath.Clean(path)
		if filepath.Ext(dir) != "" {
			dir = filepath.Dir(dir)
		}
		if _, _, ok := m.rootFor(dir); ok {
			m.enqueue(dir, true, delay)
		}
	}

	now := time.Now().UnixNano()
	last := lastNudgePoll.Load()
	if now-last < int64(nudgePollGap) || !lastNudgePoll.CompareAndSwap(last, now) {
		return
	}
	go safego.Run("indexer/monitor_nudge.go:poll", func() {
		time.Sleep(delay)
		m.pollOnce()
	})
}
