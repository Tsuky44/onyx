package streaming

import (
	"log"

	"project-player/server/hoststats"
)

// La place qui reste dans l'espace de travail, pendant la lecture.
//
// HLS_MIN_FREE_MB n'était regardé qu'à l'ouverture d'une session. Une fois
// ouverte, rien ne l'arrêtait : en pause, un lecteur qui relit sa playlist
// laisse l'encodeur prendre jusqu'à quinze minutes d'avance
// (session_live_edge.go), soit 4,5 Go à 40 Mbit/s. Le 2026-12-12, une session a
// rempli ainsi un espace de 3 Go : FFmpeg a continué en écrivant des segments
// et des playlists vides, et la lecture ne pouvait plus reprendre.
//
// Voir l'ADR 2026-12-12-fytroz-une-lecture-ne-sature-plus-le-serveur.

// spacePressure dit à quel point la place manque.
type spacePressure int

const (
	// spaceRoomy : rien à changer.
	spaceRoomy spacePressure = iota
	// spaceTight : l'avance au-delà du juste-à-temps s'arrête, et une session
	// qui gardait tout ne garde plus que la fenêtre de retainSeconds.
	spaceTight
	// spaceFull : plus rien ne s'écrit, et il ne reste derrière la lecture que
	// fullRetainSegments.
	spaceFull
)

// fullRetainSegments est ce qui reste derrière le dernier segment demandé quand
// l'espace est plein : une minute, le temps que le lecteur relise ce que son
// tampon a déjà pris.
const fullRetainSegments = 60 / segmentDuration

// pressureFor classe free selon floor, l'espace exigé pour ouvrir une session
// (minFreeBytes). L'avance d'une pause s'arrête avant ce seuil, à une fois et
// demie : sinon un lecteur en pause ferait refuser la session qu'il rouvre
// lui-même pour reprendre. L'arrêt complet vient au quart, assez tôt pour que
// le segment en cours d'écriture tienne encore. floor à 0 retire la garde.
func pressureFor(free, floor uint64) spacePressure {
	switch {
	case floor == 0:
		return spaceRoomy
	case free < floor/4:
		return spaceFull
	case free < floor+floor/2:
		return spaceTight
	}
	return spaceRoomy
}

// workspacePressure lit la place du disque qui porte dir. Illisible, elle ne
// bride rien : c'est le comportement d'avant.
func workspacePressure(dir string) spacePressure {
	floor := minFreeBytes()
	if floor == 0 || dir == "" {
		return spaceRoomy
	}
	free, err := hoststats.FreeBytes(dir)
	if err != nil {
		return spaceRoomy
	}
	return pressureFor(free, floor)
}

// allows dit si l'encodeur peut tourner, avec produced segments écrits et
// requested le dernier demandé. À l'étroit, il garde le juste-à-temps : un film
// qui se lit a toujours ses 32 s d'avance, seule la pause perd les siennes.
func (p spacePressure) allows(produced, requested int) bool {
	switch p {
	case spaceFull:
		return false
	case spaceTight:
		return (produced-1)-requested < segmentsAhead
	}
	return true
}

// retain est ce qu'une session garde derrière la lecture, en segments, pour
// asked demandé à l'ouverture (0 : tout).
func (p spacePressure) retain(asked int) int {
	switch p {
	case spaceFull:
		if asked <= 0 || asked > fullRetainSegments {
			return fullRetainSegments
		}
	case spaceTight:
		if asked <= 0 {
			return retainSeconds() / segmentDuration
		}
	}
	return asked
}

// noteSpace retient la place du moment, et la journalise quand elle empire.
func (s *TranscodeSession) noteSpace(p spacePressure) {
	s.mu.Lock()
	before := s.space
	s.space = p
	s.mu.Unlock()
	if p <= before {
		return
	}
	if p == spaceFull {
		log.Printf("Session %s: espace de travail plein, l'encodeur s'arrête jusqu'à ce que la lecture en libère", s.ID)
		return
	}
	log.Printf("Session %s: espace de travail à l'étroit, l'avance revient à %d s", s.ID, segmentsAhead*segmentDuration)
}
