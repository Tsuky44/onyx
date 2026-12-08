package listassistant

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"sync"
	"time"
)

// La chaîne de services (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services) :
// l'administrateur classe les services du meilleur au dernier recours, et
// chaque demande part chez le premier qui n'est pas au repos. Un service à son
// quota se repose le temps qu'il a dit (Retry-After) ; le suivant prend le
// relais, et le premier reprend sa place dès que son repos finit, sans que
// rien ne le rappelle : chaque demande repart du haut du classement.

// Les raisons d'un repos, lues telles quelles par l'app (état en direct).
const (
	RestQuota       = "quota"
	RestRefused     = "refused"
	RestModel       = "model"
	RestUnreachable = "unreachable"
	// RestSpacing : le service espace lui-même ses réponses (Pollinations) ;
	// le serveur ne lui envoie pas une demande qu'il refuserait, et qui lui
	// compterait quand même.
	RestSpacing = "spacing"
)

const (
	// quotaBaseRest : le repos d'un quota annoncé sans Retry-After, doublé à
	// chaque refus d'affilée jusqu'à quotaMaxRest. Une limite par minute se
	// libère au premier ; une limite du jour finit au plafond.
	quotaBaseRest = time.Minute
	quotaMaxRest  = time.Hour
	// refusedRest : une clé refusée ou un modèle retiré ne se corrigent pas
	// seuls. Le service est sauté sans être rappelé à chaque demande ; une
	// nouvelle clé ou un nouveau modèle n'ont pas cette trace (healthKey).
	refusedRest = 15 * time.Minute
	// unreachableRest : un service en panne ou injoignable.
	unreachableRest = time.Minute
	// AttemptTimeout borne la réponse d'un service : au-delà, le suivant a
	// encore le temps de répondre dans l'échéance de la demande.
	AttemptTimeout = 30 * time.Second
)

// Rest est l'état d'un service au repos.
type Rest struct {
	Reason string
	Until  time.Time
}

type healthEntry struct {
	rest Rest
	// strikes : les quotas d'affilée sans Retry-After.
	strikes  int
	lastUsed time.Time
}

// Health retient, en mémoire, quels services se reposent et jusqu'à quand. Un
// redémarrage l'efface : le premier service est alors réessayé, et dit lui-même
// s'il est encore à son quota.
type Health struct {
	mu      sync.Mutex
	entries map[string]*healthEntry
	now     func() time.Time
}

// NewHealth ouvre un état vide.
func NewHealth() *Health {
	return NewHealthClock(time.Now)
}

// NewHealthClock ouvre un état vide qui lit l'heure dans now : les tests y
// font passer le temps d'un repos sans l'attendre.
func NewHealthClock(now func() time.Time) *Health {
	return &Health{entries: map[string]*healthEntry{}, now: now}
}

// healthKey distingue un service par sa clé et son modèle : changer de clé
// efface son repos, sans que les réglages aient à prévenir cet état. La clé
// n'y est qu'en empreinte.
func healthKey(c Client) string {
	sum := sha256.Sum256([]byte(c.Key))
	return c.Provider.ID + "\x00" + c.Model + "\x00" + hex.EncodeToString(sum[:8])
}

// Now est l'heure de cet état.
func (h *Health) Now() time.Time { return h.now() }

// Resting dit si ce service se repose, et jusqu'à quand.
func (h *Health) Resting(c Client) (Rest, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	e, ok := h.entries[healthKey(c)]
	if !ok || !h.now().Before(e.rest.Until) {
		return Rest{}, false
	}
	return e.rest, true
}

// LastUsed dit quand ce service a répondu pour la dernière fois (zéro :
// jamais depuis le démarrage).
func (h *Health) LastUsed(c Client) time.Time {
	h.mu.Lock()
	defer h.mu.Unlock()
	if e, ok := h.entries[healthKey(c)]; ok {
		return e.lastUsed
	}
	return time.Time{}
}

// Record retient l'issue d'une demande à ce service.
func (h *Health) Record(c Client, err error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	key := healthKey(c)
	e := h.entries[key]
	if e == nil {
		e = &healthEntry{}
		h.entries[key] = e
	}
	now := h.now()
	if err == nil {
		e.strikes = 0
		e.lastUsed = now
		e.rest = Rest{}
		if c.Provider.spacing > 0 {
			e.rest = Rest{Reason: RestSpacing, Until: now.Add(c.Provider.spacing)}
		}
		return
	}
	var quota QuotaError
	switch {
	case errors.As(err, &quota) && quota.RetryAfter > 0:
		e.strikes = 0
		e.rest = Rest{Reason: RestQuota, Until: now.Add(quota.RetryAfter)}
	case errors.Is(err, ErrQuota):
		e.strikes++
		wait := quotaBaseRest << (e.strikes - 1)
		if e.strikes > 7 || wait > quotaMaxRest {
			wait = quotaMaxRest
		}
		e.rest = Rest{Reason: RestQuota, Until: now.Add(wait)}
	case errors.Is(err, ErrInvalidKey), errors.Is(err, ErrNoKey), errors.Is(err, ErrNeedsKey):
		e.rest = Rest{Reason: RestRefused, Until: now.Add(refusedRest)}
	case errors.Is(err, ErrModel):
		e.rest = Rest{Reason: RestModel, Until: now.Add(refusedRest)}
	case errors.Is(err, ErrBadAnswer):
		// Le service répond : une autre demande lui réussira peut-être. Pas
		// de repos, le suivant tente seulement celle-ci.
	default:
		e.rest = Rest{Reason: RestUnreachable, Until: now.Add(unreachableRest)}
	}
}

// Chain essaie les services dans l'ordre du classement.
type Chain struct {
	Clients []Client
	Health  *Health
	// OnAttempt, quand il est là, compte chaque demande qui part chez un
	// service, même refusée : c'est ce que son quota compte.
	OnAttempt func(Client)
	// OnAnswer, quand il est là, compte la réponse du service qui a servi la
	// demande : le total de chaque modèle.
	OnAnswer func(Client)
}

// Do passe call au premier service qui n'est pas au repos, puis au suivant
// tant que celui-là échoue. Il rend le service qui a répondu, ou, quand aucun
// n'a répondu, le dernier essayé et son erreur. Quand tous se reposent, il
// rend un QuotaError qui dit quand le premier sera libre, avec ce service.
func (ch Chain) Do(ctx context.Context, call func(context.Context, Client) error) (Client, error) {
	var (
		last     Client
		lastErr  error
		soonest  Client
		soonWait time.Duration
	)
	for _, client := range ch.Clients {
		if ctx.Err() != nil {
			break
		}
		if rest, resting := ch.Health.Resting(client); resting {
			wait := rest.Until.Sub(ch.Health.now())
			if soonest.Provider.ID == "" || wait < soonWait {
				soonest, soonWait = client, wait
			}
			continue
		}
		if ch.OnAttempt != nil {
			ch.OnAttempt(client)
		}
		attempt, cancel := context.WithTimeout(ctx, AttemptTimeout)
		err := call(attempt, client)
		cancel()
		if err == nil {
			ch.Health.Record(client, nil)
			if ch.OnAnswer != nil {
				ch.OnAnswer(client)
			}
			return client, nil
		}
		if ctx.Err() != nil {
			// L'échéance de la demande, ou la personne partie : ce n'est pas
			// la faute du service.
			return client, err
		}
		ch.Health.Record(client, err)
		last, lastErr = client, err
	}
	if lastErr != nil {
		return last, lastErr
	}
	if soonest.Provider.ID != "" {
		if soonWait < time.Second {
			soonWait = time.Second
		}
		return soonest, QuotaError{RetryAfter: soonWait}
	}
	if err := ctx.Err(); err != nil {
		return Client{}, err
	}
	return Client{}, ErrNoKey
}
