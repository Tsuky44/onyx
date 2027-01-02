// Package presence dit qui a Onyx ouvert en ce moment, et garde la trace de
// chaque visite.
//
// sessions.last_seen_at ne peut pas le dire : il ne se réécrit qu'une fois
// toutes les six heures, et une requête de fond (une affiche, un abonnement aux
// notifications, un compte voisin qu'on n'affiche pas) n'est pas une personne
// devant son écran. Ce qui le dit, c'est l'attente de la boîte d'invitations
// (ADR-0148) : toutes les apps la tiennent tant qu'elles sont au premier plan,
// et elles seules. Une lecture compte aussi, qui continue en arrière-plan.
//
// Les présents vivent en mémoire. Chacun tient une ligne de app_visits à jour :
// une visite est finie quand son app n'est plus en mémoire, et sa dernière
// trace dit quand. Aucune colonne « fermée à » ne peut donc rester vide après
// un arrêt brutal du serveur.
package presence

import (
	"context"
	"log"
	"sort"
	"sync"
	"time"
)

const (
	// StaleAfter est le silence au bout duquel l'app n'est plus ouverte : la
	// fenêtre d'une attente (20 s), plus la reprise après une coupure.
	StaleAfter = 45 * time.Second
	// leaveGrace est ce qu'on laisse à une app qui a coupé son attente pour en
	// reprendre une : changer de compte ou de réseau la coupe aussi.
	leaveGrace = 8 * time.Second
	// resumeWindow : rouvrir Onyx dans ce délai continue la visite. Un téléphone
	// verrouillé deux minutes n'est pas une nouvelle connexion.
	resumeWindow = 5 * time.Minute
	// writeEvery espace les écritures d'une visite qui dure. Sous resumeWindow,
	// pour qu'un redémarrage du serveur retrouve les visites en cours.
	writeEvery = 2 * time.Minute
	// sweepEvery est le rythme auquel un départ se constate : personne ne le
	// signale, par définition.
	sweepEvery = 2 * time.Second
	// keepVisits borne le journal.
	keepVisits = 90 * 24 * time.Hour
	purgeEvery = 6 * time.Hour
)

// App est une app ouverte : une session, et ce que son appareil dit de lui.
type App struct {
	Key     [32]byte
	UserID  int
	Device  string
	Client  string
	Address string
	Local   bool
}

// Online est une app ouverte en ce moment, depuis Since.
type Online struct {
	App
	Since   time.Time
	VisitID int64
}

type entry struct {
	App
	since   time.Time
	seen    time.Time
	leaving bool
	visitID int64
	written time.Time
}

func (e *entry) goneAt(now time.Time) bool {
	limit := StaleAfter
	if e.leaving {
		limit = leaveGrace
	}
	return now.Sub(e.seen) >= limit
}

// Store tient les apps ouvertes.
type Store struct {
	mu       sync.Mutex
	now      func() time.Time
	byKey    map[[32]byte]*entry
	revision uint64
	changed  chan struct{}
}

// New rend un registre vide. now est l'horloge, remplacée dans les tests.
func New(now func() time.Time) *Store {
	return &Store{now: now, byKey: make(map[[32]byte]*entry)}
}

// Seen note que cette app est ouverte. La première fois, elle ouvre une visite,
// ou continue celle qu'elle vient de quitter.
func (s *Store) Seen(app App) {
	s.mu.Lock()
	now := s.now()
	if e := s.byKey[app.Key]; e != nil && e.UserID == app.UserID {
		e.seen, e.leaving = now, false
		if e.App != app {
			e.App = app
			s.changedLocked()
		}
		s.mu.Unlock()
		return
	}
	e := &entry{App: app, since: now, seen: now, written: now}
	s.byKey[app.Key] = e
	s.mu.Unlock()

	// La base hors du verrou : une écriture lente ne retient pas les autres.
	visitID, since, err := openVisit(app, now)
	if err != nil {
		log.Printf("Presence: open visit: %v", err)
		since = now
	}
	s.mu.Lock()
	e.visitID, e.since = visitID, since
	s.changedLocked()
	s.mu.Unlock()
}

// Left note que l'app a coupé son attente : elle passe en arrière-plan, se
// ferme, ou en rouvre une aussitôt.
func (s *Store) Left(key [32]byte) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if e := s.byKey[key]; e != nil {
		e.seen, e.leaving = s.now(), true
	}
}

// Drop retire une session fermée, sans attendre son silence.
func (s *Store) Drop(key [32]byte) {
	s.mu.Lock()
	e := s.byKey[key]
	if e != nil {
		delete(s.byKey, key)
		s.changedLocked()
	}
	s.mu.Unlock()
	if e != nil {
		writeVisits([]visitMark{{id: e.visitID, seen: e.seen}})
	}
}

// Online rend les apps ouvertes, la dernière arrivée d'abord.
func (s *Store) Online() []Online {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	out := make([]Online, 0, len(s.byKey))
	for _, e := range s.byKey {
		if !e.goneAt(now) {
			out = append(out, Online{App: e.App, Since: e.since, VisitID: e.visitID})
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if !out[i].Since.Equal(out[j].Since) {
			return out[i].Since.After(out[j].Since)
		}
		return out[i].VisitID > out[j].VisitID
	})
	return out
}

// Revision change à chaque arrivée et à chaque départ.
func (s *Store) Revision() uint64 {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.revision
}

// Changed rend le canal qui se fermera à la prochaine arrivée ou au prochain
// départ. À prendre avant de lire [Store.Revision].
func (s *Store) Changed() <-chan struct{} {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.changed == nil {
		s.changed = make(chan struct{})
	}
	return s.changed
}

func (s *Store) changedLocked() {
	s.revision++
	if s.changed != nil {
		close(s.changed)
		s.changed = nil
	}
}

// Sweep retire les apps parties et tient les visites à jour.
func (s *Store) Sweep() {
	s.mu.Lock()
	now := s.now()
	var marks []visitMark
	gone := false
	for key, e := range s.byKey {
		switch {
		case e.goneAt(now):
			delete(s.byKey, key)
			gone = true
		case now.Sub(e.written) >= writeEvery:
			e.written = now
		default:
			continue
		}
		marks = append(marks, visitMark{id: e.visitID, seen: e.seen})
	}
	if gone {
		s.changedLocked()
	}
	s.mu.Unlock()
	writeVisits(marks)
}

// Run constate les départs et borne le journal, jusqu'à l'annulation de ctx.
func (s *Store) Run(ctx context.Context) {
	sweep := time.NewTicker(sweepEvery)
	defer sweep.Stop()
	purge := time.NewTicker(purgeEvery)
	defer purge.Stop()
	purgeVisits(s.now())
	for {
		select {
		case <-ctx.Done():
			return
		case <-sweep.C:
			s.Sweep()
		case <-purge.C:
			purgeVisits(s.now())
		}
	}
}
