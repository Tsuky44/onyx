package streamcache

import (
	"io"
	"log"
	"os"
	"sync"
	"time"

	"project-player/server/safego"
)

const (
	// warmEdge est ce qui se lit à chaque bout du fichier. Le début porte
	// l'en-tête et les pistes, la fin l'index d'un Matroska ou d'un MP4 qui le
	// range là : tout lecteur les demande avant la première image.
	warmEdge = 2 << 20
	// warmAgain évite de relire un fichier que le système garde encore en
	// mémoire quand un lecteur redemande un ticket.
	warmAgain = time.Minute
	// warmParallel borne les lectures en route : un partage réseau qui ne
	// répond plus retient sa goroutine, pas davantage.
	warmParallel = 4
)

type warmer struct {
	mu     sync.Mutex
	recent map[string]time.Time
	slots  chan struct{}
}

var fileWarmer = newWarmer()

func newWarmer() *warmer {
	return &warmer{
		recent: make(map[string]time.Time),
		slots:  make(chan struct{}, warmParallel),
	}
}

// Warm lit en arrière-plan les deux bouts d'un fichier sur le point d'être lu.
//
// Un disque en veille ou un partage réseau met plusieurs secondes à rendre ses
// premiers octets. Appelé quand le ticket de lecture est délivré, il les rend
// pendant que l'app finit de se préparer, et le moteur les trouve dans le cache
// du système. Ne bloque jamais ; un échec se journalise, la lecture dira le
// sien elle-même.
func Warm(path string) {
	if !fileWarmer.claim(path, time.Now()) {
		return
	}
	go safego.Run("préchargement avant lecture", func() {
		defer func() { <-fileWarmer.slots }()
		if _, err := readEdges(path); err != nil {
			log.Printf("streamcache: préchargement impossible: %v", err)
		}
	})
}

// claim réserve une place pour path ; faux s'il vient d'être lu ou si toutes
// les places sont prises. Qui obtient vrai rend la place.
func (w *warmer) claim(path string, now time.Time) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	for known, at := range w.recent {
		if now.Sub(at) >= warmAgain {
			delete(w.recent, known)
		}
	}
	if _, ok := w.recent[path]; ok {
		return false
	}
	select {
	case w.slots <- struct{}{}:
		w.recent[path] = now
		return true
	default:
		return false
	}
}

// readEdges lit le début puis la fin de path et rend le nombre d'octets lus.
func readEdges(path string) (int64, error) {
	file, err := os.Open(path)
	if err != nil {
		return 0, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return 0, err
	}
	size := info.Size()
	read, err := io.Copy(io.Discard, io.NewSectionReader(file, 0, min(size, warmEdge)))
	if err != nil || size <= warmEdge {
		return read, err
	}
	from := max(size-warmEdge, warmEdge)
	tail, err := io.Copy(io.Discard, io.NewSectionReader(file, from, size-from))
	return read + tail, err
}
