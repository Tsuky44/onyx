package remotecast

import (
	"context"
	"time"
)

// L'état qu'un appareil publie pour sa télécommande : ce qu'il lit, où il en
// est, ce que son lecteur propose (passer l'intro, pistes, question affichée).
//
// C'est le chemin inverse de la boîte d'ordres, sur le même modèle : l'appareil
// publie quand quelque chose change, et la télécommande attend en long-polling
// la version suivante. La position n'est pas republiée chaque seconde : l'état
// dit à quel rythme elle avance, et la télécommande la fait avancer elle-même.
// Le paquet ne lit pas l'état : il le garde tel que le serveur l'a validé.

// published est le dernier état d'une boîte.
type published struct {
	payload []byte
	version int64
	at      time.Time
	// Fermé puis remplacé à chaque publication : réveille les télécommandes.
	changed chan struct{}
}

// Snapshot est l'état d'un appareil tel qu'une télécommande le reçoit.
type Snapshot struct {
	// Version : le numéro à redonner pour attendre la suivante.
	Version int64
	// Payload : l'état publié, nil si l'appareil n'a rien publié.
	Payload []byte
	// Age : depuis quand il a été publié. La télécommande l'ajoute à la
	// position, sans dépendre de l'heure de l'un ou l'autre appareil.
	Age time.Duration
	// Reachable et Shown : voir [Store.Presence]. Un appareil qui affiche une
	// autre personne ne dévoile pas son état : Payload est alors nil.
	Reachable bool
	Shown     bool
}

// Publish remplace l'état d'un appareil et rend son numéro.
func (s *Store) Publish(key Session, userID int, payload []byte) int64 {
	s.mu.Lock()
	defer s.mu.Unlock()
	b := s.boxLocked(key, userID)
	s.seq++
	st := &b.state
	st.payload = append([]byte(nil), payload...)
	st.version = s.seq
	st.at = s.now()
	close(st.changed)
	st.changed = make(chan struct{})
	return st.version
}

// wakeStateLocked réveille les télécommandes sans changer de version : la
// présence de l'appareil a changé (parti, revenu, autre personne à l'écran).
func wakeStateLocked(b *box) {
	close(b.state.changed)
	b.state.changed = make(chan struct{})
}

// WaitState rend l'état d'un appareil dès qu'il est plus récent que since, ou
// que sa présence change, [Window] au plus. since négatif répond tout de
// suite : c'est la première lecture. Un appareil qui n'a jamais attendu sa
// boîte répond aussi tout de suite, et la télécommande espace ses relectures.
func (s *Store) WaitState(ctx context.Context, key Session, userID int, since int64) Snapshot {
	return s.waitState(ctx, key, userID, since, Window)
}

func (s *Store) waitState(ctx context.Context, key Session, userID int, since int64, window time.Duration) Snapshot {
	s.mu.Lock()
	snap, changed := s.snapshotLocked(key, userID)
	s.mu.Unlock()
	if changed == nil || since < 0 || snap.Version > since {
		return snap
	}
	timer := time.NewTimer(window)
	defer timer.Stop()
	select {
	case <-changed:
	case <-timer.C:
	case <-ctx.Done():
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	snap, _ = s.snapshotLocked(key, userID)
	return snap
}

// snapshotLocked rend l'état d'une boîte et le canal de sa prochaine
// publication, nil si la boîte n'existe pas.
func (s *Store) snapshotLocked(key Session, userID int) (Snapshot, <-chan struct{}) {
	b := s.boxes[key]
	if b == nil || b.userID != userID {
		return Snapshot{}, nil
	}
	snap := Snapshot{Version: b.state.version, Reachable: s.reachableLocked(b), Shown: b.shown}
	if snap.Reachable && snap.Shown && b.state.payload != nil {
		snap.Payload = append([]byte(nil), b.state.payload...)
		snap.Age = s.now().Sub(b.state.at)
	}
	return snap, b.state.changed
}
