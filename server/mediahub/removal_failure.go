package mediahub

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptrace"
	"strings"
	"sync/atomic"
)

// Un retrait qui échoue n'est pas toujours un retrait qui n'a pas eu lieu. Le
// gestionnaire efface les fichiers avant de répondre : une réponse qui n'arrive
// pas ne dit rien de ce qui est parti, et « rien n'a été supprimé » mentirait.

// ErrUnconfirmed : le retrait est parti chez le compagnon et on ne sait pas
// comment il a fini.
var ErrUnconfirmed = errors.New("mediahub: removal unconfirmed")

const (
	// ManagerFailed : sorraa ou Radarr/Sonarr n'a pas retiré le titre. Ils
	// effacent les fichiers un par un, et ont pu en effacer.
	ManagerFailed = "manager_failed"
	// ManagerTimeout : le gestionnaire n'a pas répondu à temps, et travaille
	// peut-être encore.
	ManagerTimeout = "manager_timeout"
)

// traceRemoval suit l'envoi d'un retrait : sent dit s'il est parti. Adresse
// muette, TLS refusé, échéance pendant la connexion : rien n'a été écrit, et
// rien n'a pu être retiré.
func traceRemoval(ctx context.Context) (traced context.Context, sent func() bool) {
	var wrote atomic.Bool
	trace := &httptrace.ClientTrace{WroteHeaders: func() { wrote.Store(true) }}
	return httptrace.WithClientTrace(ctx, trace), wrote.Load
}

// removalFailure marque d'ErrUnconfirmed l'échec d'un retrait dont on ignore
// l'issue. sent : la requête est partie.
func removalFailure(err error, sent bool) error {
	if !unconfirmed(err, sent) {
		return err
	}
	return fmt.Errorf("%w: %w", ErrUnconfirmed, err)
}

func unconfirmed(err error, sent bool) bool {
	var refused *StatusError
	if !errors.As(err, &refused) {
		return sent
	}
	message, code, spoken := refused.Refusal()
	switch {
	case spoken && code == ManagerTimeout:
		return true
	case spoken && code == ManagerFailed:
		// Un MediaHub d'avant ManagerTimeout (il répondait 502) dit l'échéance
		// dans sa phrase : « The operation was aborted due to timeout ».
		return refused.Status == http.StatusBadGateway && strings.Contains(strings.ToLower(message), "timeout")
	case spoken && code != "":
		return false
	default:
		// MediaHub met toujours un code : sans lui, c'est la page d'un proxy,
		// ou MediaHub qui a planté en route.
		return refused.Status >= http.StatusInternalServerError && !neverReached(refused.Status) ||
			refused.Status == http.StatusRequestTimeout
	}
}

// neverReached reconnaît les statuts par lesquels Cloudflare dit qu'il n'a pas
// joint le serveur derrière lui : refusé, injoignable, TLS impossible, adresse
// introuvable. 520, 522 et 524 n'en sont pas : la requête a pu passer.
func neverReached(status int) bool {
	switch status {
	case 521, 523, 525, 526, 530:
		return true
	}
	return false
}
