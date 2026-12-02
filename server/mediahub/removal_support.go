package mediahub

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"slices"
)

// RemovalBlock dit pourquoi le compagnon ne retirera aucun titre de son
// gestionnaire.
type RemovalBlock int

const (
	// RemovalPossible : il le fera, ou on ne sait pas ; l'essai le dira.
	RemovalPossible RemovalBlock = iota
	// RemovalMissing : ce MediaHub n'a pas la route du retrait.
	RemovalMissing
	// RemovalUnsupported : OnyxHub, qui n'a pas de retrait.
	RemovalUnsupported
	// RemovalKeyMissing : une adresse est réglée, sans clé d'intégration.
	RemovalKeyMissing
	// RemovalKeyRefused : MediaHub refuse la clé d'intégration.
	RemovalKeyRefused
	// RemovalForbidden : le compte n'a pas le droit de supprimer des médias.
	RemovalForbidden
)

// RemovalSupport est ce que le compagnon sait faire d'un titre qu'on supprime.
type RemovalSupport struct {
	Block RemovalBlock
	// Version du MediaHub qui a répondu ; vide quand il ne la dit pas.
	Version string
	// KeepsTracking : il sait oublier les demandes sans retirer le titre
	// (ForgetRequests).
	KeepsTracking bool
}

const (
	// removalsFeature est la fonction du ping qui annonce ForgetMedia.
	removalsFeature = "library-removals"
	// keepTrackingFeature est celle qui annonce ForgetRequests.
	keepTrackingFeature = "removal-keep-tracking"
)

// RemovalSupport dit, sans rien toucher, si un retrait a une chance d'aboutir.
// Dans le doute (compagnon muet, réponse d'un proxy), rien n'est bloqué : le
// retrait lui-même reste l'arbitre. La case du suivi, elle, ne s'offre que si
// MediaHub l'annonce.
func (c Client) RemovalSupport(ctx context.Context, as Account) RemovalSupport {
	if c.base() != "" && c.key() == "" {
		return RemovalSupport{Block: RemovalKeyMissing}
	}
	dialect, err := c.dialect(ctx)
	switch {
	case err != nil:
		return RemovalSupport{}
	case dialect == DialectOnyxHub && c.answersAsOnyxHub(ctx):
		return RemovalSupport{Block: RemovalUnsupported}
	case dialect != DialectV1:
		return RemovalSupport{}
	}

	ping, err := c.Ping(ctx, as)
	if err != nil {
		var refused *StatusError
		if errors.As(err, &refused) && refused.Status == http.StatusUnauthorized {
			if _, _, spoken := refused.Refusal(); spoken {
				return RemovalSupport{Block: RemovalKeyRefused}
			}
		}
		return RemovalSupport{}
	}
	support := RemovalSupport{Version: ping.Version, KeepsTracking: slices.Contains(ping.Features, keepTrackingFeature)}
	switch {
	case !slices.Contains(ping.Features, removalsFeature) && c.lacksRemovals(ctx, as):
		support.Block = RemovalMissing
	case ping.User != nil && ping.User.Can.DeleteMedia != nil && !*ping.User.Can.DeleteMedia:
		support.Block = RemovalForbidden
	}
	return support
}

// answersAsOnyxHub vérifie que c'est bien OnyxHub. Le dialecte se déduit d'un
// 404 et se garde dix minutes : le temps qu'un MediaHub redémarre derrière son
// proxy suffisait à griser la page sans raison.
func (c Client) answersAsOnyxHub(ctx context.Context) bool {
	status, raw, err := c.do(ctx, http.MethodGet, "/api/integration/ping", Account{}, nil, nil)
	var ping struct {
		Status string `json:"status"`
	}
	return err == nil && status == http.StatusOK && json.Unmarshal(raw, &ping) == nil && ping.Status == "ok"
}

// lacksRemovals demande la route du retrait en GET, qui n'efface rien : un
// MediaHub qui l'a répond 405 (elle ne connaît que POST), un MediaHub sans elle
// 404. Le ping ne suffit pas : la route a existé avant d'y être annoncée.
func (c Client) lacksRemovals(ctx context.Context, as Account) bool {
	status, _, err := c.do(ctx, http.MethodGet, V1Path+"/library/removals", as, nil, nil)
	return err == nil && status == http.StatusNotFound
}
