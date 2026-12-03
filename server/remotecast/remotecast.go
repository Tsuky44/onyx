// Package remotecast tient les boîtes de commandes des appareils : un
// téléphone y dépose « lis ceci », « pause », « va là », et l'appareil visé les
// reçoit en attendant sa boîte en long-polling.
//
// Un appareil est une session. « Joignable » se lit sur son attente, comme la
// présence des invitations (ADR-0148) : une app fermée ou en arrière-plan cesse
// d'attendre. Tout vit en mémoire : une commande ne vaut que quelques secondes,
// la rejouer après un redémarrage lancerait un film que plus personne n'attend.
package remotecast

import (
	"context"
	"errors"
	"sync"
	"time"
)

const (
	// Window est la durée maximale d'une attente, sous le délai de réception de
	// 30 s du client de l'app.
	Window = 20 * time.Second
	// staleAfter couvre l'écart entre deux attentes et la reprise après une
	// coupure.
	staleAfter = 30 * time.Second
	// commandLifetime : au-delà, la personne a renoncé ou recommencé.
	commandLifetime = 30 * time.Second
	// maxPending borne ce qu'un appareil qui ne lit plus peut accumuler.
	maxPending = 16
)

// Les actions qu'un appareil sait exécuter.
const (
	ActionPlay   = "play"
	ActionPause  = "pause"
	ActionResume = "resume"
	ActionSeek   = "seek"
	ActionStop   = "stop"
)

var (
	// ErrOffline : l'appareil n'attend plus sa boîte.
	ErrOffline = errors.New("device is not waiting for commands")
	// ErrFlooded : trop de commandes attendent déjà.
	ErrFlooded = errors.New("too many pending commands")
)

// Command est un ordre déposé dans la boîte d'un appareil.
type Command struct {
	Seq      int64
	Action   string
	MediaID  int
	Position int
	From     string
	at       time.Time
}

// Session désigne un appareil : l'empreinte de son jeton.
type Session = [32]byte

type box struct {
	userID  int
	pending []Command
	waiting int
	seen    time.Time
	// Fermé puis remplacé à chaque dépôt : c'est ce qui réveille l'attente.
	changed chan struct{}
}

// Store tient les boîtes de tous les appareils.
type Store struct {
	mu    sync.Mutex
	now   func() time.Time
	seq   int64
	boxes map[Session]*box
}

// New rend un magasin vide.
func New() *Store { return newStore(time.Now) }

func newStore(now func() time.Time) *Store {
	// Les numéros partent de l'heure : un redémarrage du serveur n'en redonne
	// jamais un qu'une app tiendrait déjà pour lu.
	return &Store{now: now, seq: now().UnixMilli(), boxes: make(map[Session]*box)}
}

func (s *Store) boxLocked(key Session, userID int) *box {
	b := s.boxes[key]
	if b == nil || b.userID != userID {
		b = &box{userID: userID, changed: make(chan struct{})}
		s.boxes[key] = b
	}
	return b
}

func (s *Store) reachableLocked(b *box) bool {
	return b.waiting > 0 || s.now().Sub(b.seen) <= staleAfter
}

// Reachable dit si l'appareil recevrait une commande maintenant.
func (s *Store) Reachable(key Session, userID int) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	b := s.boxes[key]
	return b != nil && b.userID == userID && s.reachableLocked(b)
}

// Send dépose une commande et rend son numéro.
func (s *Store) Send(key Session, userID int, cmd Command) (int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b := s.boxes[key]
	if b == nil || b.userID != userID || !s.reachableLocked(b) {
		return 0, ErrOffline
	}
	s.dropExpiredLocked(b)
	// Un nouveau titre rend caducs les ordres qui visaient l'ancien.
	if cmd.Action == ActionPlay {
		b.pending = b.pending[:0]
	}
	if len(b.pending) >= maxPending {
		return 0, ErrFlooded
	}
	s.seq++
	cmd.Seq = s.seq
	cmd.at = s.now()
	b.pending = append(b.pending, cmd)
	close(b.changed)
	b.changed = make(chan struct{})
	return cmd.Seq, nil
}

func (s *Store) dropExpiredLocked(b *box) {
	kept := b.pending[:0]
	for _, c := range b.pending {
		if s.now().Sub(c.at) <= commandLifetime {
			kept = append(kept, c)
		}
	}
	b.pending = kept
}

// takeLocked oublie ce que l'appareil a déjà reçu (jusqu'à since) et rend le
// reste.
func (s *Store) takeLocked(b *box, since int64) []Command {
	s.dropExpiredLocked(b)
	kept := b.pending[:0]
	for _, c := range b.pending {
		if c.Seq > since {
			kept = append(kept, c)
		}
	}
	b.pending = kept
	return append([]Command(nil), kept...)
}

// Wait attend les commandes postérieures à since, [Window] au plus, et tient
// l'appareil pour joignable pendant ce temps. Un appel abandonné par l'app
// (arrière-plan, fermeture) la retire aussitôt de la liste.
func (s *Store) Wait(ctx context.Context, key Session, userID int, since int64) []Command {
	return s.wait(ctx, key, userID, since, Window)
}

func (s *Store) wait(ctx context.Context, key Session, userID int, since int64, window time.Duration) []Command {
	s.mu.Lock()
	b := s.boxLocked(key, userID)
	b.waiting++
	b.seen = s.now()
	out := s.takeLocked(b, since)
	changed := b.changed
	s.mu.Unlock()

	abandoned := false
	if len(out) == 0 {
		timer := time.NewTimer(window)
		select {
		case <-changed:
		case <-timer.C:
		case <-ctx.Done():
			abandoned = true
		}
		timer.Stop()
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	b.waiting--
	if abandoned {
		if b.waiting == 0 {
			b.seen = time.Time{}
		}
		return nil
	}
	b.seen = s.now()
	return s.takeLocked(b, since)
}

// Forget oublie un appareil déconnecté.
func (s *Store) Forget(key Session) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.boxes, key)
}

// Reap oublie les appareils qui n'attendent plus.
func (s *Store) Reap() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for key, b := range s.boxes {
		if !s.reachableLocked(b) {
			delete(s.boxes, key)
		}
	}
}

// Run purge les boîtes abandonnées jusqu'à l'arrêt du serveur.
func (s *Store) Run(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.Reap()
		}
	}
}
