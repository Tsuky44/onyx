package streaming

import (
	"math"
	"strings"
	"testing"
	"time"
)

// Ces tests simulent une session de bout en bout : un encodeur qui avance à
// speed fois la lecture quand le bridage le laisse tourner (un tic par
// seconde), et un lecteur qui relit la playlist chaque seconde, comme
// AVPlayer. La règle qu'ils protègent est celle d'AVPlayer : une playlist
// EVENT qui ne grossit pas pendant une fois et demie la durée cible fait
// abandonner la lecture (session_live_edge.go).

type edgeSim struct {
	t         *testing.T
	edge      liveEdge
	now       time.Time
	durations []float64 // segments écrits
	gop       float64   // durée de chaque segment
	progress  float64   // secondes de film du segment en cours d'écriture
	running   bool
	requested int     // dernier segment demandé, -1 avant le premier
	playhead  float64 // secondes de film montrées
	buffer    float64 // ce que le lecteur veut d'avance
	shownAt   []time.Time
	shown     int
}

func newEdgeSim(t *testing.T, gop float64) *edgeSim {
	return &edgeSim{
		t: t, now: time.Date(2026, 12, 8, 8, 48, 0, 0, time.UTC),
		gop: gop, requested: -1, buffer: 120, running: true,
	}
}

// visible est ce que le lecteur voit en relisant la playlist à cet instant.
func (s *edgeSim) visible() int {
	s.edge.polledAt = s.now
	s.edge.advance(s.now, len(s.durations), s.durations, s.requested)
	until, cut := s.edge.shownUntil(s.durations)
	if !cut {
		return len(s.durations)
	}
	n := 0
	for start := 0.0; n < len(s.durations) && start < until-0.001; n++ {
		start += s.durations[n]
	}
	return n
}

// run fait avancer la simulation de d par pas d'un quart de seconde.
func (s *edgeSim) run(d time.Duration, speed float64, playing, polling bool) {
	const step = 250 * time.Millisecond
	end := s.now.Add(d)
	for s.now.Before(end) {
		if s.now.Nanosecond() == 0 {
			// Le tic du bridage.
			if !polling {
				s.edge.polledAt = time.Time{}
			}
			s.running = s.edge.encoderRuns(s.now, len(s.durations), s.durations, s.requested)
		}
		if s.running {
			s.progress += step.Seconds() * speed
			for s.progress >= s.gop {
				s.progress -= s.gop
				s.durations = append(s.durations, s.gop)
			}
		}
		if polling && s.now.Nanosecond() == 0 {
			if n := s.visible(); n > s.shown {
				s.shown = n
				s.shownAt = append(s.shownAt, s.now)
			}
		}
		// Le lecteur demande le segment suivant, s'il le voit et le veut.
		for s.requested+1 < s.shown && float64(s.requested+1)*s.gop < s.playhead+s.buffer {
			s.requested++
		}
		if playing {
			s.playhead += step.Seconds()
		}
		s.now = s.now.Add(step)
	}
}

// longestStill est le plus long temps où la playlist vue n'a pas grossi,
// depuis l'instant from.
func (s *edgeSim) longestStill(from time.Time) time.Duration {
	var longest time.Duration
	last := from
	for _, at := range s.shownAt {
		if at.Before(from) {
			continue
		}
		if gap := at.Sub(last); gap > longest {
			longest = gap
		}
		last = at
	}
	if gap := s.now.Sub(last); gap > longest {
		longest = gap
	}
	return longest
}

// staleLimit est le délai qu'AVPlayer accorde à une durée cible de gop
// secondes, moins la seconde que met le lecteur simulé à relire.
func staleLimit(gop float64) time.Duration {
	target := math.Ceil(gop)
	return time.Duration(target*1.5*float64(time.Second)) - time.Second
}

func TestLiveEdge_APlayerWithAFullBufferSeesThePlaylistGrowForAWholeFilm(t *testing.T) {
	// Dune sur l'Apple TV : 1080p encodé à 1,7×, deux heures et demie d'un
	// seul tenant. L'erreur tombait après six à sept minutes.
	sim := newEdgeSim(t, segmentDuration)
	sim.run(150*time.Minute, 1.7, true, true)

	// Les premières minutes, le tampon se remplit : la playlist grossit plus
	// vite que la lecture, aucun risque. C'est après qu'elle se figeait.
	if still := sim.longestStill(sim.now.Add(-140 * time.Minute)); still > staleLimit(segmentDuration) {
		t.Errorf("la playlist est restée %v sans segment neuf en pleine lecture : AVPlayer abandonne", still)
	}
	if ahead := (len(sim.durations) - 1) - sim.requested; ahead >= liveMaxAhead/2 {
		t.Errorf("l'avance a dérivé jusqu'à %d segments en lecture : le plafond finirait par figer la playlist", ahead)
	}
}

func TestLiveEdge_APausedPlayerStillSeesThePlaylistGrowAtPlaybackSpeed(t *testing.T) {
	sim := newEdgeSim(t, segmentDuration)
	sim.run(5*time.Minute, 1.7, true, true)
	before := len(sim.durations)
	pausedAt := sim.now
	sim.run(10*time.Minute, 1.7, false, true)

	if still := sim.longestStill(pausedAt); still > staleLimit(segmentDuration) {
		t.Errorf("en pause, la playlist est restée %v sans segment neuf : AVPlayer abandonne", still)
	}
	// Dix minutes de pause au rythme de la lecture : trois cents segments de
	// plus, pas les cinq cents qu'un encodeur à 1,7× écrirait sans frein.
	if grown := len(sim.durations) - before; grown > 300+2*segmentsAhead {
		t.Errorf("%d segments écrits en dix minutes de pause : l'encodeur n'est plus tenu", grown)
	}
}

func TestLiveEdge_ACopyWithLongGopsIsShownAtItsOwnPace(t *testing.T) {
	// Une recopie : vingt fois la lecture, des segments de la longueur des
	// GOP de la source.
	sim := newEdgeSim(t, 5)
	sim.run(3*time.Minute, 20, true, true)
	pausedAt := sim.now
	sim.run(5*time.Minute, 20, false, true)

	if still := sim.longestStill(pausedAt); still > staleLimit(5) {
		t.Errorf("la playlist est restée %v sans segment neuf", still)
	}
	// Le tampon du lecteur, cinq minutes de pause au rythme de la lecture, et
	// la réserve de l'encodeur : rien de plus, quand une recopie libre aurait
	// écrit tout le film.
	if ahead, most := (len(sim.durations)-1)-sim.requested, int(sim.buffer/5)+5*60/5+segmentsAhead+2; ahead > most {
		t.Errorf("%d segments d'avance après cinq minutes de pause, %d au plus : la recopie n'est plus tenue", ahead, most)
	}
}

func TestLiveEdge_WithoutAListeningPlayerTheThrottleStopsAsBefore(t *testing.T) {
	sim := newEdgeSim(t, segmentDuration)
	sim.run(time.Minute, 1.7, false, false)
	// Personne ne lit ni ne relit : le juste-à-temps d'avant, 32 s d'avance
	// sur le dernier segment demandé (aucun), à un segment près.
	if n := len(sim.durations); n > segmentsAhead+1 {
		t.Errorf("%d segments écrits sans lecteur, %d au plus attendus", n, segmentsAhead+1)
	}

	var edge liveEdge
	now := time.Now()
	edge.polledAt = now.Add(-livePollWindow - time.Second)
	if edge.encoderRuns(now, 2*segmentsAhead, nil, 0) {
		t.Error("une playlist relue il y a plus de livePollWindow ne doit plus faire tourner l'encodeur")
	}
}

func TestLiveEdge_TheCeilingFreezesThePlaylist(t *testing.T) {
	var edge liveEdge
	start := time.Now()
	edge.polledAt = start
	edge.advance(start, liveMaxAhead+10, nil, -1)
	shown := edge.shown
	later := start.Add(time.Minute)
	edge.polledAt = later
	edge.advance(later, liveMaxAhead+40, nil, -1)
	if edge.shown != shown {
		t.Errorf("au plafond, la playlist ne doit plus grossir : %d puis %d segments", shown, edge.shown)
	}
}

func TestLiveEdge_APlayerFillingItsBufferSeesEverything(t *testing.T) {
	var edge liveEdge
	now := time.Now()
	edge.polledAt = now
	edge.advance(now, segmentsAhead, nil, 0)
	if _, cut := edge.shownUntil(nil); cut {
		t.Error("sous 32 s d'avance, la playlist est servie entière")
	}
}

func TestCutPlaylist_KeepsTheSegmentsShownAndDropsTheEnd(t *testing.T) {
	playlist := "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:2\n#EXT-X-PLAYLIST-TYPE:EVENT\n" +
		"#EXT-X-MAP:URI=\"init_0.mp4\"\n" +
		"#EXTINF:2.000000,\nstream_0_000.m4s\n" +
		"#EXTINF:2.000000,\nstream_0_001.m4s\n" +
		"#EXTINF:2.000000,\nstream_0_002.m4s\n" +
		"#EXT-X-ENDLIST\n"

	got := cutPlaylist(playlist, 4)
	if !strings.Contains(got, "stream_0_001.m4s") || strings.Contains(got, "stream_0_002.m4s") {
		t.Errorf("coupe à 4 s : les deux premiers segments seulement\n%s", got)
	}
	if strings.Contains(got, "ENDLIST") {
		t.Error("une playlist coupée n'est pas finie : ENDLIST doit partir")
	}
	if !strings.HasPrefix(got, "#EXTM3U\n") || !strings.Contains(got, "#EXT-X-MAP") {
		t.Errorf("l'en-tête doit rester\n%s", got)
	}
	if whole := cutPlaylist(playlist, 6); whole != playlist {
		t.Errorf("rien à couper : la playlist doit rester identique, ENDLIST compris\n%s", whole)
	}
	if durations := segmentDurations(playlist); len(durations) != 3 || durations[2] != 2 {
		t.Errorf("segmentDurations = %v", durations)
	}
}

func TestIsVariantPlaylist_LeavesTheMasterOut(t *testing.T) {
	for name, want := range map[string]bool{
		"stream_0.m3u8":    true,
		"stream_1.m3u8":    true,
		"master.m3u8":      false,
		"stream_0_004.m4s": false,
		"subs_0.vtt":       false,
	} {
		if got := isVariantPlaylist(name); got != want {
			t.Errorf("isVariantPlaylist(%q) = %v, attendu %v", name, got, want)
		}
	}
}
