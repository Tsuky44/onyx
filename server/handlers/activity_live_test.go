package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"project-player/server/database"
)

func ptr[T any](v T) *T { return &v }

// liveReport est le signal d'un lecteur récent : sa position à la milliseconde,
// son rythme, et le délai avant le prochain.
func liveReport(mediaID int, position time.Duration, rate float64) PlaybackReport {
	return PlaybackReport{
		MediaID:    mediaID,
		Position:   int(position / time.Second),
		Duration:   3000,
		Paused:     rate == 0,
		Event:      "progress",
		PlayMethod: "direct",
		PositionMs: ptr(position.Milliseconds()),
		Rate:       ptr(rate),
		BeatMs:     5000,
	}
}

type livePlayer struct {
	t   *testing.T
	key [32]byte
}

func newLivePlayer(t *testing.T, token string) livePlayer {
	return livePlayer{t: t, key: sessionKey(token)}
}

func (p livePlayer) send(req PlaybackReport) {
	p.t.Helper()
	device := sessionClient{device: "Salon", client: "Windows 1.2.9"}
	if err := playbackActivity.report(p.key, 3, "lea", device, req); err != nil {
		p.t.Fatal(err)
	}
}

func liveRevision() string {
	live, _ := liveActivity(playbackActivity)
	return live.Revision
}

func onlyLive(t *testing.T) NowPlaying {
	t.Helper()
	live, _ := playbackActivity.live()
	if len(live.Sessions) != 1 {
		t.Fatalf("sessions = %d, want 1", len(live.Sessions))
	}
	return live.Sessions[0]
}

// L'écran compte depuis la réception : la position rendue est celle de
// l'instant de la réponse, avancée au rythme annoncé, et l'âge du signal vient
// de la seule horloge du serveur.
func TestActivityLiveCarriesThePositionToTheAnswer(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	cases := []struct {
		name string
		rate float64
		want int64
	}{
		{"lecture", 1, 103_400},
		{"accéléré", 2, 106_800},
		{"ralenti", 0.75, 102_550},
		{"tampon", 0, 100_000},
	}
	for _, c := range cases {
		tv.send(liveReport(fx.movieID, 100*time.Second, c.rate))
		fx.advance(3400 * time.Millisecond)
		got := onlyLive(t)
		if got.AgeMs != 3400 {
			t.Errorf("%s : âge = %d, want 3400", c.name, got.AgeMs)
		}
		if got.Live == nil || got.Live.PositionMs != c.want || got.Live.Rate != c.rate {
			t.Errorf("%s : direct = %+v, want %d", c.name, got.Live, c.want)
		}
		if got.Position != 100 {
			t.Errorf("%s : la position du signal a changé : %d", c.name, got.Position)
		}
	}
}

func TestActivityLiveNeverPassesTheEnd(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 2998*time.Second, 2))
	fx.advance(5 * time.Second)
	if got := onlyLive(t).Live.PositionMs; got != 3_000_000 {
		t.Fatalf("position = %d, want the end", got)
	}
}

// Une pause ne fait pas défiler, quoi que dise le rythme du signal.
func TestActivityLivePausedDoesNotAdvance(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	req := liveReport(fx.movieID, 100*time.Second, 1)
	req.Paused = true
	tv.send(req)
	fx.advance(4 * time.Second)
	if got := onlyLive(t).Live; got.PositionMs != 100_000 || got.Rate != 0 {
		t.Fatalf("direct = %+v", got)
	}
}

// Une app tuée en pleine lecture : le temps s'arrête bien avant la minute au
// bout de laquelle elle quitte la liste, et l'écran l'apprend sans signal.
func TestActivityLiveFreezesASilentPlayer(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	before := liveRevision()
	if _, next := playbackActivity.live(); next != 12*time.Second {
		t.Fatalf("silence attendu dans %v, want 12s", next)
	}

	fx.advance(11 * time.Second)
	if got := onlyLive(t); got.Silent || liveRevision() != before {
		t.Fatalf("dit muet trop tôt : %+v", got)
	}
	fx.advance(time.Second)
	if got := onlyLive(t); !got.Silent || got.Live.PositionMs != 112_000 {
		t.Fatalf("pas muet : %+v %+v", got, got.Live)
	}
	silent := liveRevision()
	if silent == before {
		t.Fatal("le silence n'a pas changé la révision")
	}
	fx.advance(30 * time.Second)
	if got := onlyLive(t); got.Live.PositionMs != 112_000 || liveRevision() != silent {
		t.Fatalf("le temps défile dans le vide : %+v", got.Live)
	}
	// Il reparle : c'est un changement, même à la position attendue.
	tv.send(liveReport(fx.movieID, 112*time.Second, 1))
	if got := onlyLive(t); got.Silent || liveRevision() == silent {
		t.Fatalf("le retour n'a rien changé : %+v", got)
	}
	// Et il quitte la liste au même moment qu'avant.
	fx.advance(playbackStaleAfter + time.Second)
	if live, _ := playbackActivity.live(); len(live.Sessions) != 0 {
		t.Fatalf("sessions = %d, want 0", len(live.Sessions))
	}
}

// Une lecture qui se déroule ne réveille aucun écran ; ce qui la change, si.
func TestActivityLiveRevisionFollowsWhatTheScreenMustLearn(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))

	position := 100 * time.Second
	step := func(d time.Duration) { fx.advance(d); position += d }
	seen := liveRevision()
	same := func(what string) {
		t.Helper()
		if got := liveRevision(); got != seen {
			t.Fatalf("%s a réveillé les écrans", what)
		}
	}
	changed := func(what string) {
		t.Helper()
		got := liveRevision()
		if got == seen {
			t.Fatalf("%s n'a réveillé personne", what)
		}
		seen = got
	}

	for i := 0; i < 4; i++ {
		step(5 * time.Second)
		tv.send(liveReport(fx.movieID, position, 1))
	}
	same("un battement")
	step(5 * time.Second)
	tv.send(liveReport(fx.movieID, position+400*time.Millisecond, 1))
	same("une imprécision du lecteur")

	step(300 * time.Millisecond)
	tv.send(liveReport(fx.movieID, position, 0))
	changed("la pause")
	fx.advance(15 * time.Second)
	tv.send(liveReport(fx.movieID, position, 0))
	same("un battement en pause")
	position += 40 * time.Second
	tv.send(liveReport(fx.movieID, position, 0))
	changed("un saut en pause")
	tv.send(liveReport(fx.movieID, position, 1))
	changed("la reprise")
	tv.send(liveReport(fx.movieID, position, 2))
	changed("la vitesse")
	fx.advance(time.Second)
	position += 2 * time.Second
	tv.send(liveReport(fx.movieID, position, 2))
	same("un battement à deux fois la vitesse")

	jump := onlyLive(t).Live.Jump
	tv.send(liveReport(fx.movieID, position+60*time.Second, 2))
	changed("un saut avant")
	if got := onlyLive(t).Live.Jump; got != jump {
		t.Fatal("un saut avant passe pour un retour en arrière")
	}
	tv.send(liveReport(fx.movieID, position, 2))
	changed("un saut arrière")
	if got := onlyLive(t).Live.Jump; got == jump {
		t.Fatal("un saut arrière passe pour un recalage")
	}

	req := liveReport(fx.movieID, position, 2)
	req.PlayMethod, req.Quality = "transcode", "720p"
	tv.send(req)
	changed("le transcodage")

	tv.send(liveReport(fx.episodeID, 0, 1))
	changed("l'épisode suivant")
	stop := liveReport(fx.episodeID, time.Second, 1)
	stop.Event = "stop"
	tv.send(stop)
	changed("l'arrêt")
}

// Le temps regardé ne dépend pas du nombre de signaux. Arrondi à chaque écart,
// une suite de signaux à 400 ms n'en comptait aucun.
func TestPlaybackActivityWatchedTimeIgnoresTheRhythm(t *testing.T) {
	rhythms := map[string][]time.Duration{
		"battement de 15 s":    {15 * time.Second},
		"battement de 5 s":     {5 * time.Second},
		"signaux à 400 ms":     {400 * time.Millisecond},
		"signaux à 700 ms":     {700 * time.Millisecond},
		"signaux irréguliers":  {300 * time.Millisecond, 4700 * time.Millisecond, 900 * time.Millisecond, 9100 * time.Millisecond},
		"rafale puis silences": {100 * time.Millisecond, 100 * time.Millisecond, 100 * time.Millisecond, 14700 * time.Millisecond},
	}
	for name, gaps := range rhythms {
		t.Run(name, func(t *testing.T) {
			fx := setupActivityTestDB(t)
			tv := newLivePlayer(t, "tv")
			start := liveReport(fx.movieID, 0, 1)
			start.Event = "start"
			tv.send(start)
			const total = 10 * time.Minute
			var played time.Duration
			for i := 0; played < total; i++ {
				gap := min(gaps[i%len(gaps)], total-played)
				fx.advance(gap)
				played += gap
				tv.send(liveReport(fx.movieID, played, 1))
			}
			// Une pause de dix minutes, battue toutes les quinze secondes.
			tv.send(liveReport(fx.movieID, played, 0))
			for i := 0; i < 40; i++ {
				fx.advance(15 * time.Second)
				tv.send(liveReport(fx.movieID, played, 0))
			}
			stop := liveReport(fx.movieID, played, 0)
			stop.Event = "stop"
			tv.send(stop)
			if row := readHistory(t); row.count != 1 || row.watched != 600 {
				t.Fatalf("history = %+v, want one row of 600 s", row)
			}
		})
	}
}

// L'app suspendue reste un trou, pas un film, même avec un battement court.
func TestPlaybackActivityStillSkipsASuspendedApp(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 0, 1))
	fx.advance(40 * time.Second)
	tv.send(liveReport(fx.movieID, 40*time.Second, 1))
	fx.advance(playbackMaxCountedGap + time.Second)
	tv.send(liveReport(fx.movieID, 41*time.Second, 1))
	stop := liveReport(fx.movieID, 41*time.Second, 1)
	stop.Event = "stop"
	tv.send(stop)
	if row := readHistory(t); row.watched != 40 {
		t.Fatalf("watched = %d, want 40", row.watched)
	}
}

// Quarante secondes de chargement ne sont pas une lecture : comptées, elles
// passaient la durée minimale et laissaient une ligne d'historique à un film
// que personne n'a vu.
func TestPlaybackActivityDoesNotCountLoading(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	loading := func(event string) {
		t.Helper()
		req := liveReport(fx.movieID, 0, 0)
		req.Paused, req.Event = false, event
		tv.send(req)
	}
	loading("start")
	for i := 0; i < 8; i++ {
		fx.advance(5 * time.Second)
		loading("progress")
	}
	if got := onlyLive(t); got.Watched != 0 || got.Paused {
		t.Fatalf("en cours = %+v, want 0 s et pas de pause", got)
	}
	loading("stop")
	if row := readHistory(t); row.count != 0 {
		t.Fatalf("history = %+v, want nothing", row)
	}
}

// Le temps écoulé entre deux signaux appartient à ce que disait le premier :
// le signal qui annonce la fin d'un chargement ne le fait pas compter, et celui
// qui en annonce un ne retire pas la lecture d'avant.
func TestPlaybackActivityCountsAroundAStall(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	stalled := liveReport(fx.movieID, 20*time.Second, 0)
	stalled.Paused = false
	tv.send(liveReport(fx.movieID, 0, 1))
	fx.advance(20 * time.Second)
	tv.send(stalled)
	fx.advance(8 * time.Second)
	tv.send(liveReport(fx.movieID, 20*time.Second, 1))
	fx.advance(15 * time.Second)
	tv.send(liveReport(fx.movieID, 35*time.Second, 1))
	if got := onlyLive(t).Watched; got != 35 {
		t.Fatalf("watched = %d, want 35", got)
	}
}

// Une base lente à ouvrir la ligne : rien n'a été regardé pendant ce temps.
func TestPlaybackActivityDoesNotCountTheOpening(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	reads := 0
	playbackActivity.now = func() time.Time {
		reads++
		if reads > 1 {
			return fx.clock.Add(4 * time.Second)
		}
		return fx.clock
	}
	tv.send(liveReport(fx.movieID, 0, 1))
	if got := onlyLive(t).Watched; got != 0 {
		t.Fatalf("watched = %d, want 0", got)
	}
}

// Un appareil qui enchaîne a deux lecteurs un instant. Le dernier battement du
// premier, resté en route, fermait le second et rouvrait le premier.
func TestPlaybackActivityIgnoresTheReplacedPlayer(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	signal := func(play string, mediaID int, event string) {
		t.Helper()
		req := liveReport(mediaID, 10*time.Second, 1)
		req.PlayID, req.Event = play, event
		tv.send(req)
	}
	playing := func(want int) {
		t.Helper()
		if got := onlyLive(t).MediaID; got != want {
			t.Fatalf("en cours = %d, want %d", got, want)
		}
	}
	signal("un", fx.movieID, "start")
	fx.advance(40 * time.Second)
	signal("deux", fx.episodeID, "start")
	before := liveRevision()
	signal("un", fx.movieID, "progress")
	playing(fx.episodeID)
	signal("un", fx.movieID, "stop")
	playing(fx.episodeID)
	if liveRevision() != before {
		t.Fatal("un signal périmé a réveillé les écrans")
	}
	if row := readHistory(t); row.count != 2 || row.watched != 40 {
		t.Fatalf("history = %+v, want both rows and 40 s", row)
	}

	// Le même média rouvert (« Réessayer », relais) : l'arrêt du premier
	// lecteur fermait la séance du second.
	signal("trois", fx.episodeID, "start")
	signal("deux", fx.episodeID, "stop")
	playing(fx.episodeID)
	signal("trois", fx.episodeID, "stop")
	if live, _ := playbackActivity.live(); len(live.Sessions) != 0 {
		t.Fatalf("sessions = %d, want 0 : son propre arrêt compte", len(live.Sessions))
	}
}

// Un lecteur qui parle encore une minute après avoir été remplacé lit vraiment
// (deux onglets d'un même navigateur) : il reprend la place, comme avant.
func TestPlaybackActivityLetsAReplacedPlayerComeBack(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	signal := func(play string, mediaID int) {
		t.Helper()
		req := liveReport(mediaID, 10*time.Second, 1)
		req.PlayID = play
		tv.send(req)
	}
	signal("un", fx.movieID)
	signal("deux", fx.episodeID)
	fx.advance(playbackReplacedWindow - 30*time.Second)
	signal("deux", fx.episodeID)
	fx.advance(30*time.Second + time.Second)
	signal("un", fx.movieID)
	if got := onlyLive(t).MediaID; got != fx.movieID {
		t.Fatalf("en cours = %d, want the first player", got)
	}
}

// Une valeur énorme débordait en devenant une durée : la position repassait
// par un nombre négatif, et le battement par zéro.
func TestActivityLiveBoundsWhatItReceives(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	const huge = int64(1) << 62
	req := liveReport(fx.movieID, 0, 1)
	req.Duration, req.PositionMs, req.BeatMs = 0, ptr(huge), huge
	tv.send(req)
	if got := onlyLive(t).Live.PositionMs; got != activityMaxLength.Milliseconds() {
		t.Errorf("position = %d, want the bound", got)
	}
	fx.advance(activityMaxBeat + activityBeatGrace - time.Second)
	if onlyLive(t).Silent {
		t.Error("le battement énorme n'a pas été ramené à la borne")
	}

	// En secondes : dix milliards deviennent négatifs en débordant, et cette
	// durée-ci se replie sur trois dixièmes de seconde.
	for name, c := range map[string]struct {
		sent PlaybackReport
		want time.Duration
	}{
		"position en secondes": {PlaybackReport{MediaID: fx.movieID, Position: 10_000_000_000}, activityMaxLength},
		"durée":                {PlaybackReport{MediaID: fx.movieID, Position: 100, Duration: 18_446_744_074}, 100 * time.Second},
		"position négative":    {PlaybackReport{MediaID: fx.movieID, PositionMs: ptr(-huge), Rate: ptr(1.0)}, 0},
	} {
		playbackActivity.dropSession(tv.key)
		tv.send(c.sent)
		playbackActivity.mu.Lock()
		got := playbackActivity.byKey[tv.key].positionAt(fx.clock)
		playbackActivity.mu.Unlock()
		if got != c.want {
			t.Errorf("%s : position = %v, want %v", name, got, c.want)
		}
	}
}

// La base n'écrit pas trois fois plus parce que les signaux sont trois fois
// plus fréquents ; une pause, elle, s'écrit tout de suite.
func TestPlaybackActivityWritesHistoryAtItsOwnRhythm(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	start := liveReport(fx.movieID, 0, 1)
	start.Event = "start"
	tv.send(start)
	row := func() (watched, position int) {
		t.Helper()
		if err := database.DB.QueryRow(`SELECT watched_seconds, position_seconds FROM playback_history`).
			Scan(&watched, &position); err != nil {
			t.Fatal(err)
		}
		return
	}
	for i := 1; i <= 2; i++ {
		fx.advance(5 * time.Second)
		tv.send(liveReport(fx.movieID, time.Duration(i)*5*time.Second, 1))
	}
	if watched, _ := row(); watched != 0 {
		t.Fatalf("écrite avant l'heure : %d", watched)
	}
	fx.advance(5 * time.Second)
	tv.send(liveReport(fx.movieID, 15*time.Second, 1))
	if watched, position := row(); watched != 15 || position != 15 {
		t.Fatalf("ligne = %d s regardées à %d, want 15 et 15", watched, position)
	}
	fx.advance(2 * time.Second)
	tv.send(liveReport(fx.movieID, 17*time.Second, 0))
	if watched, position := row(); watched != 17 || position != 17 {
		t.Fatalf("pause non écrite : %d s à %d", watched, position)
	}
}

// Le journal part avant le signal d'arrêt : en enchaînant, l'arrêt de
// l'épisode quitté arrive derrière le début du suivant. Il effaçait celui-ci
// du tableau de bord et jetait sa ligne d'historique.
func TestPlaybackActivityLateStopLeavesTheNextEpisode(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 0, 1))
	for i := 1; i <= 4; i++ {
		fx.advance(15 * time.Second)
		tv.send(liveReport(fx.movieID, time.Duration(i)*15*time.Second, 1))
	}
	next := liveReport(fx.episodeID, 0, 1)
	next.Event = "start"
	tv.send(next)
	fx.advance(300 * time.Millisecond)
	late := liveReport(fx.movieID, 60*time.Second, 1)
	late.Event = "stop"
	tv.send(late)

	if got := onlyLive(t); got.MediaID != fx.episodeID {
		t.Fatalf("en cours = %+v, want the next episode", got)
	}
	if row := readHistory(t); row.count != 2 || row.watched != 60 {
		t.Fatalf("history = %+v, want both rows and 60 s", row)
	}
}

// Une app d'avant ne dit pas comment elle avance : rien n'est inventé entre
// deux de ses signaux, et chaque position qu'elle donne se montre.
func TestActivityLiveDoesNotInventTimeForAnOlderPlayer(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	old := func(position int) PlaybackReport {
		return PlaybackReport{MediaID: fx.movieID, Position: position, Duration: 3000, PlayMethod: "direct"}
	}
	empty := liveRevision()
	tv.send(old(0))
	if liveRevision() == empty {
		t.Fatal("le début d'une app d'avant ne s'est pas montré")
	}
	fx.advance(15 * time.Second)
	if got := onlyLive(t); got.Live != nil || got.Position != 0 || got.Silent {
		t.Fatalf("en cours = %+v", got)
	}
	before := liveRevision()
	tv.send(old(15))
	if got := onlyLive(t); got.Position != 15 || liveRevision() == before {
		t.Fatalf("le battement ne s'est pas montré : %+v", got)
	}
	// Son battement est de quinze secondes : elle n'est pas muette avant.
	fx.advance(21 * time.Second)
	if got := onlyLive(t); got.Silent {
		t.Fatal("dite muette entre deux battements")
	}
	fx.advance(time.Second)
	if got := onlyLive(t); !got.Silent {
		t.Fatal("jamais dite muette")
	}
}

// La reprise sur un autre appareil part de la vraie position : au rythme du
// lecteur, et sans le temps que son tampon l'a fait attendre.
func TestRemotePlaybackFollowsTheAnnouncedPace(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	position := func() int {
		t.Helper()
		plays := playbackActivity.othersFor(sessionKey("phone"), 3)
		if len(plays) != 1 {
			t.Fatalf("plays = %d, want 1", len(plays))
		}
		return plays[0].Position
	}
	tv.send(liveReport(fx.movieID, 100*time.Second, 2))
	fx.advance(4 * time.Second)
	if got := position(); got != 108 {
		t.Errorf("à deux fois la vitesse : %d, want 108", got)
	}
	stalled := liveReport(fx.movieID, 108*time.Second, 0)
	stalled.Paused = false
	tv.send(stalled)
	fx.advance(4 * time.Second)
	if got := position(); got != 108 {
		t.Errorf("tampon vide : %d, want 108", got)
	}
	// Une app d'avant est avancée comme avant.
	tv.send(PlaybackReport{MediaID: fx.movieID, Position: 200, Duration: 3000})
	fx.advance(10 * time.Second)
	if got := position(); got != 210 {
		t.Errorf("app d'avant : %d, want 210", got)
	}
}

// Une pause laissée quinze minutes n'est plus proposée aux autres appareils :
// la télé éteinte sur une Fire TV en pause ne doit pas faire « Reprendre depuis
// Fire TV » des heures plus tard. Relancer la lecture la propose de nouveau.
func TestRemotePlaybackForgetsALongPause(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	offered := func() bool {
		return len(playbackActivity.othersFor(sessionKey("phone"), 3)) == 1
	}
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	fx.advance(5 * time.Second)
	paused := liveReport(fx.movieID, 105*time.Second, 0)
	// La pause bat toutes les quinze secondes, comme un lecteur oublié.
	beatFor := func(span time.Duration) {
		for elapsed := time.Duration(0); elapsed < span; elapsed += 15 * time.Second {
			tv.send(paused)
			fx.advance(15 * time.Second)
		}
		tv.send(paused)
	}
	beatFor(remotePauseForgottenAfter - time.Minute)
	if !offered() {
		t.Fatal("une pause de quatorze minutes n'est plus proposée")
	}
	beatFor(time.Minute)
	if offered() {
		t.Fatal("une pause de quinze minutes est encore proposée")
	}
	tv.send(liveReport(fx.movieID, 105*time.Second, 1))
	if !offered() {
		t.Fatal("la lecture relancée n'est pas proposée")
	}
}

// pollActivityLive ouvre l'attente d'un tableau de bord et rend le canal où
// tombera sa réponse.
func pollActivityLive(ctx context.Context, since string) <-chan ActivityLive {
	answered := make(chan ActivityLive, 1)
	go func() {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/api/admin/activity/live?since="+since, nil)
		GetActivityLive(rec, req.WithContext(ctx), nil, 1)
		var live ActivityLive
		if json.Unmarshal(rec.Body.Bytes(), &live) == nil {
			answered <- live
		}
	}()
	return answered
}

func withActivityHold(t *testing.T, hold time.Duration) {
	t.Helper()
	before := activityHold
	activityHold = hold
	t.Cleanup(func() { activityHold = before })
}

func TestActivityLiveAnswersAtTheChange(t *testing.T) {
	fx := setupActivityTestDB(t)
	withActivityHold(t, time.Minute)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))

	first := <-pollActivityLive(ctx, "")
	if len(first.Sessions) != 1 || first.HoldMs != 60_000 {
		t.Fatalf("première réponse = %+v", first)
	}
	waiting := pollActivityLive(ctx, first.Revision)
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	select {
	case live := <-waiting:
		t.Fatalf("réveillé par un simple battement : %+v", live)
	case <-time.After(150 * time.Millisecond):
	}
	tv.send(liveReport(fx.movieID, 100*time.Second, 0))
	select {
	case live := <-waiting:
		if live.Revision == first.Revision || !live.Sessions[0].Paused {
			t.Fatalf("réponse = %+v", live)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("la pause n'a réveillé personne")
	}
}

// Un lecteur qui se tait n'envoie rien pour le dire : l'attente se réveille
// d'elle-même à l'heure où il aurait dû parler.
func TestActivityLiveWakesUpForTheSilence(t *testing.T) {
	fx := setupActivityTestDB(t)
	withActivityHold(t, time.Minute)
	playbackActivity.now = time.Now
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	playbackActivity.mu.Lock()
	entry := playbackActivity.byKey[tv.key]
	entry.UpdatedAt = entry.UpdatedAt.Add(100*time.Millisecond - entry.silentAfter())
	playbackActivity.mu.Unlock()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	select {
	case live := <-pollActivityLive(ctx, liveRevision()):
		if len(live.Sessions) != 1 || !live.Sessions[0].Silent {
			t.Fatalf("réponse = %+v", live)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("le silence n'a réveillé personne")
	}
}

// Ce qui quitte la liste sans signal d'arrêt se montre aussi : un appareil
// déconnecté, une lecture muette que le balayage ferme.
func TestActivityLiveRevisionFollowsWhatLeavesTheList(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	before := liveRevision()
	playbackActivity.dropSession(tv.key)
	if liveRevision() == before {
		t.Fatal("un appareil déconnecté n'a réveillé personne")
	}

	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	fx.advance(playbackStaleAfter + time.Second)
	before = liveRevision()
	playbackActivity.reap()
	if liveRevision() == before {
		t.Fatal("le balayage n'a réveillé personne")
	}
	before = liveRevision()
	playbackActivity.reap()
	playbackActivity.dropSession(tv.key)
	if liveRevision() != before {
		t.Fatal("rien n'a quitté la liste, et les écrans ont été réveillés")
	}
}

func TestActivityLiveGivesTheHandBackAtTheEndOfItsWindow(t *testing.T) {
	fx := setupActivityTestDB(t)
	withActivityHold(t, 30*time.Millisecond)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 100*time.Second, 1))
	since := liveRevision()
	select {
	case live := <-pollActivityLive(context.Background(), since):
		if live.Revision != since || len(live.Sessions) != 1 {
			t.Fatalf("réponse = %+v", live)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("l'attente ne s'est jamais refermée")
	}
}

// Sans personne qui attend, un changement n'ouvre aucun canal : le tableau de
// bord fermé ne coûte rien au serveur.
func TestActivityLiveKeepsNothingWhenNobodyWatches(t *testing.T) {
	fx := setupActivityTestDB(t)
	tv := newLivePlayer(t, "tv")
	tv.send(liveReport(fx.movieID, 0, 1))
	tv.send(liveReport(fx.movieID, 0, 0))
	if playbackActivity.changed != nil {
		t.Fatal("un canal d'attente existe sans écran")
	}
}
