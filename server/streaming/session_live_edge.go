package streaming

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// La playlist d'une session qui ne se fige jamais devant AVPlayer.
//
// Une playlist de session est de type EVENT, sans ENDLIST tant que FFmpeg
// tourne. AVPlayer la traite donc comme du direct : il la relit toutes les
// une à deux secondes et, si elle n'a pas grossi depuis une fois et demie la
// durée cible, abandonne l'élément (CoreMedia -12888, « Playlist File
// unchanged for longer than 1.5 * target duration »). Le moteur de l'app le
// rapporte en `nativeItemFailed`, que le lecteur prend pour un fichier
// indécodable : « La lecture ne démarre pas ».
//
// Le bridage figeait précisément cette playlist. Il arrête FFmpeg (SIGSTOP) à
// 32 s d'avance sur le dernier segment demandé. Tant qu'AVPlayer remplit son
// tampon, il demande chaque segment dès qu'il paraît et l'avance ne se prend
// jamais ; une fois le tampon plein, il ne demande plus rien, FFmpeg s'arrête
// et la playlist ne bouge plus. Observé sur l'Apple TV le 2026-12-08 (Dune,
// 1080p encodé à 1,7×) : l'erreur tombait après six à sept minutes de lecture,
// le temps que le tampon se remplisse à 0,7 s par seconde, et après une minute
// de pause, où il se remplit à 1,7 s par seconde.
//
// D'où la règle : une fois que le lecteur a 32 s d'avance dans ce qu'il voit,
// et tant qu'il relit la playlist, elle lui est servie coupée, et chaque
// segment y paraît quand la durée du précédent s'est écoulée. La playlist
// grossit donc au rythme de la lecture, sans à-coup, quelle que soit la
// vitesse de l'encodeur, et FFmpeg garde sa réserve de 32 s au-delà de ce qui
// est dévoilé. Un lecteur qui lit consomme ce qui paraît, et son avance ne
// grandit pas ; un lecteur en pause la voit grandir d'une seconde par seconde,
// jusqu'à liveMaxAhead.
//
// Pourquoi dévoiler plutôt que tenir FFmpeg au rythme : un encodeur rapide
// écrit plusieurs segments entre deux tics du bridage, une recopie des
// segments de la longueur des GOP de la source. Arrêter et relancer FFmpeg
// donnait des trous de six secondes dans la playlist à 20× ; la durée annoncée
// de chaque segment, elle, est exacte dans les deux cas.

const (
	// livePollWindow est le temps après la dernière lecture de la playlist où
	// un lecteur est encore considéré à l'écoute. AVPlayer la relit toutes les
	// une à deux secondes, en lecture comme en pause.
	livePollWindow = 10 * time.Second
	// liveMaxAhead borne l'avance dévoilée au-delà du dernier segment demandé,
	// en segments : quinze minutes, la pause après laquelle l'app ferme
	// d'elle-même le lecteur (PlayerDozeGuard.longPause, ADR 2026-12-07).
	// Au-delà, la playlist ne bouge plus, comme avant, et c'est au lecteur de
	// rouvrir une session.
	liveMaxAhead = 15 * 60 / segmentDuration
)

// liveEdge est l'état du dévoilement d'une session. Gardé sous s.mu.
type liveEdge struct {
	// polledAt date la dernière lecture d'une playlist de variante.
	polledAt time.Time
	// limited dit que la playlist servie est coupée après shown segments
	// vidéo ; sinon elle est servie entière.
	limited bool
	shown   int
	// pacing dit que shown avance, at date le dernier calcul et credit est
	// le temps écoulé pas encore consommé par un segment dévoilé, en
	// secondes.
	pacing bool
	at     time.Time
	credit float64
	// cache garde les durées lues dans la playlist vidéo, avec la taille et
	// la date du fichier dont elles viennent.
	cache durationCache
}

type durationCache struct {
	size      int64
	mod       time.Time
	durations []float64
}

// durationOf est la durée du segment i, celle que la playlist annonce ou, pour
// un segment qu'elle ne liste pas encore, la durée visée.
func durationOf(durations []float64, i int) float64 {
	if i >= 0 && i < len(durations) && durations[i] > 0 {
		return durations[i]
	}
	return segmentDuration
}

// advance met shown à jour à now. produced est le nombre de segments vidéo
// que la playlist liste, requested le dernier que le lecteur a demandé.
func (e *liveEdge) advance(now time.Time, produced int, durations []float64, requested int) {
	if !e.limited || e.shown > produced {
		e.shown = produced
	}
	ahead := e.shown - 1 - requested
	switch {
	case ahead < segmentsAhead:
		// Le lecteur remplit encore son tampon : tout lui est montré.
		e.limited, e.pacing, e.shown = false, false, produced
	case !e.listening(now) || ahead >= liveMaxAhead:
		// Personne n'écoute, ou le plafond est atteint : la playlist reste où
		// elle est.
		e.limited, e.pacing = true, false
	default:
		if !e.pacing {
			e.pacing, e.at, e.credit = true, now, 0
		}
		e.limited = true
		e.credit += now.Sub(e.at).Seconds()
		e.at = now
		for e.shown < produced && e.credit >= durationOf(durations, e.shown) {
			e.credit -= durationOf(durations, e.shown)
			e.shown++
		}
		// Un encodeur en retard ne se rattrape pas par une rafale de
		// segments : le crédit ne dépasse pas un segment.
		if e.shown == produced && e.credit > segmentDuration {
			e.credit = segmentDuration
		}
	}
}

func (e *liveEdge) listening(now time.Time) bool {
	return !e.polledAt.IsZero() && now.Sub(e.polledAt) <= livePollWindow
}

// encoderRuns dit si FFmpeg doit tourner à now, avec produced segments écrits.
//
// Sans lecteur à l'écoute, c'est le juste-à-temps d'avant : 32 s d'avance sur
// le dernier segment demandé. Avec, la réserve se compte au-delà de ce qui est
// dévoilé, pour que le prochain segment à montrer soit toujours écrit.
func (e *liveEdge) encoderRuns(now time.Time, produced int, durations []float64, requested int) bool {
	listed := produced
	if durations != nil && len(durations) < listed {
		listed = len(durations)
	}
	e.advance(now, listed, durations, requested)
	if e.limited && e.listening(now) {
		return produced-e.shown < segmentsAhead
	}
	return (produced-1)-requested < segmentsAhead
}

// shownUntil est la fin, en secondes depuis le début de la session, de ce qui
// est dévoilé ; ok est faux quand la playlist est servie entière.
func (e *liveEdge) shownUntil(durations []float64) (until float64, ok bool) {
	if !e.limited || e.shown <= 0 {
		return 0, false
	}
	for i := 0; i < e.shown; i++ {
		until += durationOf(durations, i)
	}
	return until, true
}

// NotePlaylistPoll enregistre une lecture d'une playlist de variante.
func (s *TranscodeSession) NotePlaylistPoll() {
	s.mu.Lock()
	s.edge.polledAt = time.Now()
	s.lastAccess = s.edge.polledAt
	s.mu.Unlock()
}

// LiveEdgePlaylist rend la playlist de variante telle qu'un lecteur doit la
// voir à cet instant : entière, ou coupée à ce qui est dévoilé.
func (s *TranscodeSession) LiveEdgePlaylist(playlist string) string {
	durations := s.videoDurations()
	s.mu.Lock()
	s.edge.advance(time.Now(), len(durations), durations, s.lastRequestedSegment)
	until, cut := s.edge.shownUntil(durations)
	s.mu.Unlock()
	if !cut {
		return playlist
	}
	return cutPlaylist(playlist, until)
}

// videoDurations lit les durées des segments de la playlist vidéo, relues
// seulement quand le fichier a changé. FFmpeg la réécrit en entier à chaque
// segment (temp_file) : la lecture voit toujours un fichier complet.
func (s *TranscodeSession) videoDurations() []float64 {
	if s.TmpDir == "" {
		return nil
	}
	path := filepath.Join(s.TmpDir, "stream_0.m3u8")
	info, err := os.Stat(path)
	if err != nil {
		return nil
	}
	s.mu.Lock()
	cached := s.edge.cache
	s.mu.Unlock()
	if cached.size == info.Size() && cached.mod.Equal(info.ModTime()) {
		return cached.durations
	}
	data, err := os.ReadFile(path)
	if err != nil {
		// Réécrite entre le stat et la lecture : la prochaine lecture la
		// trouvera. Les durées d'avant restent justes pour ce qu'elles listent.
		return cached.durations
	}
	durations := segmentDurations(string(data))
	s.mu.Lock()
	s.edge.cache = durationCache{size: info.Size(), mod: info.ModTime(), durations: durations}
	s.mu.Unlock()
	return durations
}

// segmentDurations rend la durée annoncée (#EXTINF) de chaque segment.
func segmentDurations(playlist string) []float64 {
	var durations []float64
	for _, line := range strings.Split(playlist, "\n") {
		rest, ok := strings.CutPrefix(strings.TrimSpace(line), "#EXTINF:")
		if !ok {
			continue
		}
		value, _, _ := strings.Cut(rest, ",")
		d, err := strconv.ParseFloat(strings.TrimSpace(value), 64)
		if err != nil {
			d = 0 // durationOf retombe sur la durée visée
		}
		durations = append(durations, d)
	}
	return durations
}

// cutPlaylist garde les segments qui commencent avant until secondes, et tout
// ce qui les précède. Un segment coupé emporte ce qui suit, ENDLIST compris :
// une playlist coupée n'est pas finie.
//
// La coupe se fait au temps et non au rang : les pistes audio ont leurs
// propres segments, de deux secondes, quand la vidéo recopiée suit les GOP de
// la source.
func cutPlaylist(playlist string, until float64) string {
	const epsilon = 0.001
	var b strings.Builder
	var block strings.Builder
	start, duration := 0.0, 0.0
	for _, line := range strings.SplitAfter(playlist, "\n") {
		trimmed := strings.TrimSpace(line)
		if rest, ok := strings.CutPrefix(trimmed, "#EXTINF:"); ok {
			value, _, _ := strings.Cut(rest, ",")
			duration, _ = strconv.ParseFloat(strings.TrimSpace(value), 64)
		}
		block.WriteString(line)
		if trimmed == "" || strings.HasPrefix(trimmed, "#") {
			continue
		}
		// Une URI ferme le segment.
		if start >= until-epsilon {
			return b.String()
		}
		b.WriteString(block.String())
		block.Reset()
		start += duration
		duration = 0
	}
	// Rien n'a été coupé : la fin (ENDLIST) reste.
	b.WriteString(block.String())
	return b.String()
}

// isVariantPlaylist dit si filename est une playlist qu'un lecteur relit pour
// suivre l'encodage : la vidéo et les pistes audio, pas la playlist maîtresse,
// rendue de mémoire et lue une fois.
func isVariantPlaylist(filename string) bool {
	return strings.HasSuffix(strings.ToLower(filename), ".m3u8") && filename != "master.m3u8"
}
