package listassistant

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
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
	// RestTimeout : le service n'a pas répondu dans le délai.
	RestTimeout = "timeout"
	// RestDown : le service répond par une erreur de son côté (5xx).
	RestDown = "down"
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
	// unreachableRest : un service en panne, injoignable ou trop lent.
	unreachableRest = time.Minute
	// AttemptTimeout borne la réponse d'un service : au-delà, le suivant a
	// encore le temps de répondre dans l'échéance de la demande (75 s). 30 s
	// coupaient un modèle qui réfléchit au milieu d'une recommandation.
	AttemptTimeout = 40 * time.Second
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
	// lastErr : le dernier échec, effacé par une réponse. C'est lui que
	// l'administrateur lit sous le service, avec sa vraie cause.
	lastErr   error
	lastErrAt time.Time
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

// LastFailure rend le dernier échec de ce service et son heure, tant qu'il
// n'a pas répondu depuis.
func (h *Health) LastFailure(c Client) (time.Time, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if e, ok := h.entries[healthKey(c)]; ok {
		return e.lastErrAt, e.lastErr
	}
	return time.Time{}, nil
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
		e.lastErr, e.lastErrAt = nil, time.Time{}
		e.rest = Rest{}
		if c.Provider.spacing > 0 {
			e.rest = Rest{Reason: RestSpacing, Until: now.Add(c.Provider.spacing)}
		}
		return
	}
	e.lastErr, e.lastErrAt = err, now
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
	case errors.Is(err, ErrBadAnswer), errors.Is(err, ErrRejected):
		// Le service répond : une autre demande lui réussira peut-être. Pas
		// de repos, le suivant tente seulement celle-ci.
	case errors.Is(err, ErrTimeout), errors.Is(err, context.DeadlineExceeded):
		e.rest = Rest{Reason: RestTimeout, Until: now.Add(unreachableRest)}
	case errors.Is(err, ErrDown):
		e.rest = Rest{Reason: RestDown, Until: now.Add(unreachableRest)}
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
	// OnFailure, quand il est là, reçoit l'échec de chaque service essayé :
	// sans lui, seul le dernier se lisait, et un relais qui échouait à son
	// tour cachait la panne du premier.
	OnFailure func(Client, error)
}

// Attempt est l'échec d'un service pendant une demande.
type Attempt struct {
	Provider Provider
	Model    string
	Err      error
}

// ChainError dit qu'aucun service n'a répondu, et pourquoi chacun. Il se lit
// comme l'échec du dernier (errors.Is, errors.As) : c'est lui qui décide de
// la réponse, les autres ne servent qu'à l'expliquer.
type ChainError struct {
	Attempts []Attempt
}

func (e *ChainError) Error() string {
	parts := make([]string, 0, len(e.Attempts))
	for _, a := range e.Attempts {
		parts = append(parts, a.Provider.ID+": "+a.Err.Error())
	}
	return strings.Join(parts, "; ")
}

// Unwrap rend l'échec du dernier service essayé.
func (e *ChainError) Unwrap() error { return e.Attempts[len(e.Attempts)-1].Err }

// restFailure nomme un service sauté parce qu'il se repose : son dernier
// échec quand il est connu, sinon la raison de son repos.
func (h *Health) restFailure(c Client, rest Rest) error {
	if _, err := h.LastFailure(c); err != nil {
		return err
	}
	switch rest.Reason {
	case RestRefused:
		return c.Provider.refused()
	case RestModel:
		return ErrModel
	case RestTimeout:
		return ErrTimeout
	case RestDown:
		return ErrDown
	}
	return ErrNetwork
}

// Do passe call au premier service qui n'est pas au repos, puis au suivant
// tant que celui-là échoue. Il rend le service qui a répondu, ou, quand aucun
// n'a répondu, le dernier essayé et son erreur. Quand tous se reposent, il
// rend un QuotaError qui dit quand le premier sera libre, avec ce service.
func (ch Chain) Do(ctx context.Context, call func(context.Context, Client) error) (Client, error) {
	var (
		last     Client
		failed   []Attempt
		resting  []Attempt
		soonest  Client
		soonRest Rest
		soonWait time.Duration
	)
	for _, client := range ch.Clients {
		if ctx.Err() != nil {
			break
		}
		if rest, isResting := ch.Health.Resting(client); isResting {
			wait := rest.Until.Sub(ch.Health.now())
			if soonest.Provider.ID == "" || wait < soonWait {
				soonest, soonRest, soonWait = client, rest, wait
			}
			resting = append(resting, Attempt{Provider: client.Provider, Model: client.Model,
				Err: ch.Health.restFailure(client, rest)})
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
		if ch.OnFailure != nil {
			ch.OnFailure(client, err)
		}
		failed = append(failed, Attempt{Provider: client.Provider, Model: client.Model, Err: err})
		if ctx.Err() != nil {
			// L'échéance de la demande, ou la personne partie : ce n'est pas
			// la faute du service.
			return client, &ChainError{Attempts: failed}
		}
		ch.Health.Record(client, err)
		last = client
	}
	if len(failed) > 0 {
		return last, &ChainError{Attempts: failed}
	}
	if soonest.Provider.ID != "" {
		// Tous se reposent. Un quota ou un espacement se décompte : l'app
		// attend puis renvoie seule. Toute autre raison se dit telle quelle ;
		// avant, elle se disait « quota atteint » elle aussi.
		if soonRest.Reason != RestQuota && soonRest.Reason != RestSpacing {
			return soonest, &ChainError{Attempts: resting}
		}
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
