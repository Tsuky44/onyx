package handlers

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"time"

	"github.com/julienschmidt/httprouter"
)

// « En cours de lecture », en direct.
//
// Le tableau de bord relisait GET /api/admin/activity toutes les cinq secondes
// et affichait la position du dernier signal : le temps restait figé, puis
// sautait. Il tient maintenant une requête ouverte sur
// GET /api/admin/activity/live, qui répond à l'instant où une lecture change
// (début, arrêt, pause, reprise, saut, épisode suivant, vitesse). Entre deux
// réponses il compte lui-même, depuis la réception : la position rendue est
// celle de l'instant de la réponse, avancée ici, et aucune heure d'appareil
// n'est comparée à celle du serveur.
//
// Un signal conforme à ce que le serveur attendait ne réveille personne : une
// lecture qui se déroule ne coûte au tableau de bord qu'une réponse toutes les
// [activityHold].

var (
	// activityHold borne l'attente. Plus court que les vingt secondes de la
	// progression : c'est aussi le délai au bout duquel un écran sans réponse
	// sait qu'il n'est plus relié, et cesse de faire défiler le temps.
	activityHold = 10 * time.Second
)

const (
	// Le battement d'un lecteur qui n'annonce pas le sien (app plus ancienne).
	activityLegacyBeat = 15 * time.Second
	// Un battement annoncé hors de ces bornes est ramené dedans.
	activityMinBeat = 2 * time.Second
	activityMaxBeat = 30 * time.Second
	// Ce qu'un lecteur peut prendre de retard sur son battement avant d'être
	// dit muet : un signal perdu et la lenteur d'un réseau mobile.
	activityBeatGrace = 7 * time.Second
	// En deçà, l'écart entre la position attendue et celle du signal est
	// l'imprécision du lecteur, pas un saut.
	activityDrift = 1500 * time.Millisecond
	// Une position qui recule de plus que cela entre deux signaux est un vrai
	// saut arrière : une lecture, elle, ne recule jamais.
	activityRewind = 500 * time.Millisecond
	// Vitesse au-delà de laquelle un signal n'est pas crédible.
	activityMaxRate = 4.0
	// Aucune lecture ne dure autant. Une valeur reçue est ramenée sous cette
	// borne avant d'être convertie : multipliée d'abord, elle déborderait et
	// une position énorme deviendrait négative.
	activityMaxLength = 1000 * time.Hour
)

// clampedDuration convertit une valeur reçue, bornée avant la multiplication.
func clampedDuration(value int64, unit time.Duration) time.Duration {
	return time.Duration(min(max(0, value), int64(activityMaxLength/unit))) * unit
}

// LivePosition dit où en est une lecture à l'instant de la réponse et comment
// elle avance, pour que l'écran compte seul ensuite.
type LivePosition struct {
	PositionMs int64 `json:"position_ms"`
	// Rate est le rythme de la position : 1 en lecture, 1,25 ou 2 en accéléré,
	// 0 en pause ou pendant que le lecteur remplit son tampon.
	Rate float64 `json:"rate"`
	// Jump change à chaque vrai saut arrière, et à chaque séance : sans lui,
	// l'écran ne saurait pas distinguer un retour voulu d'un recalage, qu'il
	// ne montre pas.
	Jump uint64 `json:"jump"`
}

// ActivityLive est la réponse de GET /api/admin/activity/live.
type ActivityLive struct {
	// Revision est opaque : elle se renvoie telle quelle dans `since`.
	Revision string `json:"revision"`
	// HoldMs est le temps que le serveur peut garder la prochaine requête.
	HoldMs   int64        `json:"hold_ms"`
	Sessions []NowPlaying `json:"sessions"`
	// Online : les apps ouvertes en ce moment, la dernière arrivée d'abord.
	Online []OnlineApp `json:"online"`
}

// pace est ce qu'un lecteur annonce de son avancée. Vide pour une app d'avant :
// sa position n'est alors pas avancée entre deux signaux, plutôt que d'inventer
// un temps qui défile derrière une pause qu'elle n'a pas encore dite.
type pace struct {
	known    bool
	position time.Duration
	rate     float64
	beat     time.Duration
}

func paceOf(req PlaybackReport) pace {
	if req.PositionMs == nil || req.Rate == nil {
		return pace{position: clampedDuration(int64(req.Position), time.Second), beat: activityLegacyBeat}
	}
	p := pace{
		known:    true,
		position: clampedDuration(*req.PositionMs, time.Millisecond),
		rate:     min(max(0, *req.Rate), activityMaxRate),
		beat:     activityLegacyBeat,
	}
	if req.Paused {
		p.rate = 0
	}
	if req.BeatMs > 0 {
		beat := clampedDuration(req.BeatMs, time.Millisecond)
		p.beat = min(max(beat, activityMinBeat), activityMaxBeat)
	}
	return p
}

// silentAfter est l'âge du dernier signal au-delà duquel le lecteur n'a plus
// donné signe de vie. Il reste listé jusqu'à [playbackStaleAfter].
func (e *activePlayback) silentAfter() time.Duration {
	if e.pace.beat <= 0 {
		return activityLegacyBeat + activityBeatGrace
	}
	return e.pace.beat + activityBeatGrace
}

func (e *activePlayback) silentAt(now time.Time) bool {
	return now.Sub(e.UpdatedAt) >= e.silentAfter()
}

// positionAt avance la position du dernier signal jusqu'à now. Elle s'arrête
// quand le lecteur devient muet : une app tuée ne défile pas dans le vide.
func (e *activePlayback) positionAt(now time.Time) time.Duration {
	age := min(max(0, now.Sub(e.UpdatedAt)), e.silentAfter())
	position := e.pace.position + time.Duration(float64(age)*e.pace.rate)
	if length := clampedDuration(int64(e.Duration), time.Second); length > 0 {
		position = min(position, length)
	}
	return position
}

// describe est ce qu'on montre d'une lecture à l'instant now.
func (e *activePlayback) describe(now time.Time) NowPlaying {
	item := e.NowPlaying
	item.UpdatedAt = item.UpdatedAt.UTC()
	item.AgeMs = max(0, now.Sub(e.UpdatedAt)).Milliseconds()
	item.Silent = e.silentAt(now)
	if e.pace.known {
		item.Live = &LivePosition{
			PositionMs: e.positionAt(now).Milliseconds(),
			Rate:       e.pace.rate,
			Jump:       e.jump,
		}
	}
	return item
}

// movePaceLocked enregistre l'avancée annoncée par un signal et dit si un
// écran qui comptait depuis le précédent, et en est donc à expected, doit
// l'apprendre. t.mu est tenu.
func (t *playbackTracker) movePaceLocked(entry *activePlayback, next pace, expected time.Duration) bool {
	last := entry.pace
	wasSilent := entry.toldSilent
	entry.pace = next
	entry.toldSilent = false

	if !next.known {
		// Une app d'avant ne dit que sa position : chacune se montre.
		return last.known || last.position != next.position || wasSilent
	}
	if last.known && last.position-next.position > activityRewind {
		t.jumps++
		entry.jump = t.jumps
		return true
	}
	drift := next.position - expected
	return wasSilent || !last.known || last.rate != next.rate ||
		drift > activityDrift || drift < -activityDrift
}

// changedLocked réveille les tableaux de bord. t.mu est tenu.
func (t *playbackTracker) changedLocked() {
	t.revision++
	if t.changed != nil {
		close(t.changed)
		t.changed = nil
	}
}

// waitForChange rend le canal qui se fermera au prochain changement. Un seul
// pour tous les écrans en attente : ils repartent d'un coup, sans liste
// d'abonnés à tenir, et rien n'existe quand personne ne regarde.
func (t *playbackTracker) waitForChange() <-chan struct{} {
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.changed == nil {
		t.changed = make(chan struct{})
	}
	return t.changed
}

// live rend les lectures et leur révision, et dans combien de temps la
// prochaine deviendra muette (zéro : aucune). Devenir muet est un changement
// que personne ne signale, par définition : c'est ici qu'il se constate.
func (t *playbackTracker) live() (ActivityLive, time.Duration) {
	t.mu.Lock()
	defer t.mu.Unlock()
	now := t.now()
	var next time.Duration
	for _, entry := range t.byKey {
		if entry.toldSilent {
			continue
		}
		if entry.silentAt(now) {
			entry.toldSilent = true
			t.changedLocked()
			continue
		}
		if left := entry.silentAfter() - now.Sub(entry.UpdatedAt); next == 0 || left < next {
			next = left
		}
	}
	return ActivityLive{
		// Le démarrage accompagne le compteur : celui d'un serveur redémarré
		// pourrait retomber sur le numéro qu'un écran attendait.
		Revision: fmt.Sprintf("%x.%d", serverStartedAt.UnixNano(), t.revision),
		HoldMs:   activityHold.Milliseconds(),
		Sessions: t.listLocked(now),
	}, next
}

// GetActivityLive rend les lectures en cours dès qu'elles changent
// (GET /api/admin/activity/live?since=…, manage_users).
//
// Une app qui s'ouvre ou se ferme compte comme un changement : l'écran suit les
// deux par la même requête.
//
// Sans `since`, répond tout de suite. Avec, attend que la révision s'en écarte,
// au plus [activityHold], puis répond la même : l'écran y recale ses positions
// et sait qu'il est toujours relié.
func GetActivityLive(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	viewer := sessionKey(bearerToken(r))
	since := r.URL.Query().Get("since")
	deadline := time.NewTimer(activityHold)
	defer deadline.Stop()

	tracker := playbackActivity
	for {
		// Le canal est pris avant la lecture : un changement qui tombe entre
		// les deux le ferme, et l'attente repart aussitôt au lieu de le rater.
		changed, moved := tracker.waitForChange(), appsOnline.Changed()
		live, silentIn := liveActivity(tracker)
		if since == "" || live.Revision != since {
			writeActivityLive(w, live, viewer)
			return
		}
		var silent <-chan time.Time
		var silentTimer *time.Timer
		if silentIn > 0 && silentIn < activityHold {
			silentTimer = time.NewTimer(silentIn)
			silent = silentTimer.C
		}
		expired := false
		select {
		case <-changed:
		case <-moved:
		case <-silent:
		case <-deadline.C:
			expired = true
		case <-ProgressWatchers.closing:
			expired = true
		case <-r.Context().Done():
		}
		if silentTimer != nil {
			silentTimer.Stop()
		}
		if r.Context().Err() != nil {
			return
		}
		if expired {
			live, _ = liveActivity(tracker)
			writeActivityLive(w, live, viewer)
			return
		}
	}
}

// liveActivity rend les lectures sous une révision qui suit aussi les arrivées
// et les départs. Les apps ouvertes se lisent à l'écriture de la réponse : une
// arrivée entre les deux change la révision, et l'écran la redemande aussitôt.
func liveActivity(tracker *playbackTracker) (ActivityLive, time.Duration) {
	live, silentIn := tracker.live()
	live.Revision += "." + strconv.FormatUint(appsOnline.Revision(), 10)
	return live, silentIn
}

func writeActivityLive(w http.ResponseWriter, live ActivityLive, viewer [32]byte) {
	online, err := onlineApps(viewer)
	if err != nil {
		// Les lectures, elles, sont justes : l'écran les garde en direct.
		log.Printf("GetActivityLive: %v", err)
		online = []OnlineApp{}
	}
	live.Online = online
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(live)
}
