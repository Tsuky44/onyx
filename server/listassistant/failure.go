package listassistant

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"strings"
	"time"
)

// Les échecs d'un fournisseur, nommés par ce qui s'est vraiment passé (ADR
// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause). Avant, tout ce qui
// n'était ni la clé, ni le quota, ni le modèle se disait « le serveur ne joint
// pas ce fournisseur » : un modèle qui mettait plus de 25 s à répondre se
// lisait comme un conteneur sans Internet, alors que Google comptait la
// demande comme réussie.
var (
	// ErrTimeout : le fournisseur n'a pas répondu dans le délai (le nôtre, ou
	// un 408 et un 504 du sien).
	ErrTimeout = errors.New("listassistant: provider too slow")
	// ErrNetwork : la requête n'a pas atteint le fournisseur (DNS, connexion,
	// TLS).
	ErrNetwork = errors.New("listassistant: provider unreachable")
	// ErrDown : le fournisseur répond par une erreur de son côté (5xx).
	ErrDown = errors.New("listassistant: provider failing")
	// ErrRejected : le fournisseur refuse cette demande-là, pour une raison
	// qui n'est ni la clé, ni le quota, ni le modèle (trop longue, filtre,
	// paramètre). Une autre demande peut passer.
	ErrRejected = errors.New("listassistant: request rejected")
)

// Failure est l'échec d'un appel à un fournisseur, avec ce qu'il en a dit.
// Il se reconnaît par sa sorte : errors.Is(err, ErrModel)…
type Failure struct {
	// Kind : un des Err… de ce paquet, ou un QuotaError.
	Kind error
	// Op : la requête, « POST /chat/completions ».
	Op string
	// Status : le code HTTP, 0 quand aucune réponse n'est arrivée.
	Status int
	// Detail : ce que le fournisseur a écrit, sur une ligne et court, ou la
	// cause réseau. Jamais la clé.
	Detail string
}

func (f *Failure) Error() string {
	var sb strings.Builder
	sb.WriteString("listassistant: ")
	if f.Op != "" {
		sb.WriteString(f.Op + ": ")
	}
	if d := f.describe(); d != "" {
		sb.WriteString(d + ": ")
	}
	sb.WriteString(strings.TrimPrefix(f.Kind.Error(), "listassistant: "))
	return sb.String()
}

// Unwrap fait reconnaître la sorte de l'échec.
func (f *Failure) Unwrap() error { return f.Kind }

func (f *Failure) describe() string {
	switch {
	case f.Status != 0 && f.Detail != "":
		return fmt.Sprintf("HTTP %d · %s", f.Status, f.Detail)
	case f.Status != 0:
		return fmt.Sprintf("HTTP %d", f.Status)
	}
	return f.Detail
}

// Describe rend ce qui précise un échec pour une personne : le code HTTP et
// le message du fournisseur, la cause réseau, ou le début d'une réponse
// illisible. Vide quand il n'y a rien de plus à dire que sa sorte.
func Describe(err error) string {
	var f *Failure
	if errors.As(err, &f) {
		return f.describe()
	}
	return ""
}

// Les causes d'un échec, lues telles quelles par l'app.
const (
	CauseNoKey      = "no_key"
	CauseInvalidKey = "invalid_key"
	CauseNeedsKey   = "needs_key"
	CauseQuota      = "quota"
	CauseModel      = "model"
	CauseTimeout    = "timeout"
	CauseNetwork    = "network"
	CauseDown       = "down"
	CauseRejected   = "rejected"
	CauseBadAnswer  = "bad_answer"
	CauseUnknown    = "unknown"
)

// Cause nomme un échec d'un mot.
func Cause(err error) string {
	switch {
	case err == nil:
		return ""
	case errors.Is(err, ErrNeedsKey):
		return CauseNeedsKey
	case errors.Is(err, ErrNoKey):
		return CauseNoKey
	case errors.Is(err, ErrInvalidKey):
		return CauseInvalidKey
	case errors.Is(err, ErrQuota):
		return CauseQuota
	case errors.Is(err, ErrModel):
		return CauseModel
	case errors.Is(err, ErrTimeout), errors.Is(err, context.DeadlineExceeded):
		return CauseTimeout
	case errors.Is(err, ErrNetwork):
		return CauseNetwork
	case errors.Is(err, ErrDown):
		return CauseDown
	case errors.Is(err, ErrRejected):
		return CauseRejected
	case errors.Is(err, ErrBadAnswer):
		return CauseBadAnswer
	}
	return CauseUnknown
}

// maxDetail borne le message d'un fournisseur repris dans une erreur.
const maxDetail = 200

// transportFailure nomme une requête qui n'a pas eu de réponse. L'annulation
// par l'appelant (la personne est partie) reste telle quelle : ce n'est pas
// un échec du fournisseur.
func transportFailure(op string, err error) error {
	cause := withoutURL(err)
	if errors.Is(err, context.Canceled) {
		return fmt.Errorf("listassistant: %s: %w", op, cause)
	}
	var netErr net.Error
	if errors.Is(err, context.DeadlineExceeded) || (errors.As(err, &netErr) && netErr.Timeout()) {
		return &Failure{Kind: ErrTimeout, Op: op}
	}
	return &Failure{Kind: ErrNetwork, Op: op, Detail: oneLine(cause.Error(), maxDetail)}
}

// waited dit, pour un délai dépassé, combien de temps le fournisseur a eu et
// où il en était : rien reçu (file d'attente chez lui) ou une réponse
// commencée (un modèle qui écrit trop longtemps). En anglais, comme les
// détails des fournisseurs qu'il côtoie. Sans ça, le 2026-12-17,
// « trop lent » ne disait pas laquelle des deux pannes chercher.
func waited(err error, start time.Time, stage string) error {
	var f *Failure
	if errors.As(err, &f) && f.Kind == ErrTimeout && f.Detail == "" {
		f.Detail = fmt.Sprintf("%s after %d s", stage, int(time.Since(start).Round(time.Second)/time.Second))
	}
	return err
}

// failure nomme une réponse qui n'est pas un 200. Un 400 ne parle du modèle
// que si le fournisseur le dit en toutes lettres : avant, le seul mot
// « model » dans le corps suffisait, et Pollinations, dont les erreurs citent
// leur modèle, se retrouvait « Modèle refusé » alors qu'il n'en laisse pas
// choisir.
func (c Client) failure(op string, status int, header http.Header, body []byte) *Failure {
	f := &Failure{Op: op, Status: status, Detail: providerDetail(body, c.Key)}
	lower := strings.ToLower(f.Detail + " " + oneLine(string(body), 2000))
	switch {
	case status == http.StatusUnauthorized, status == http.StatusForbidden:
		f.Kind = c.Provider.refused()
	// 402 : la réponse de Pollinations au-delà de ses limites.
	case status == http.StatusTooManyRequests, status == http.StatusPaymentRequired:
		f.Kind = quota(header)
	case status == http.StatusRequestTimeout, status == http.StatusGatewayTimeout:
		f.Kind = ErrTimeout
	case status >= 500:
		f.Kind = ErrDown
	// Un service sans clé choisit seul son modèle : s'il ne le trouve plus,
	// c'est sa panne, pas un réglage. Le 2026-12-17, Pollinations rendait
	// 400 « Invalid model or alias: "openai/gpt-6-luna:classic" » à toute
	// demande, même minuscule, même avec le modèle de sa propre liste
	// (openai-fast) : en panne, il se repose au lieu de recevoir chaque
	// demande.
	case c.Provider.keyless && modelMissing(lower):
		f.Kind = ErrDown
	case c.Provider.keyless:
		// Ni clé ni modèle à revoir : la demande elle-même est refusée.
		f.Kind = ErrRejected
	case status == http.StatusNotFound, status == http.StatusBadRequest && modelMissing(lower):
		f.Kind = ErrModel
	// Gemini répond 400 « API key not valid » à une clé inconnue.
	case status == http.StatusBadRequest && strings.Contains(lower, "api key"):
		f.Kind = ErrInvalidKey
	default:
		f.Kind = ErrRejected
	}
	return f
}

// modelMissing dit qu'un message d'erreur parle d'un modèle inconnu, retiré
// ou non servi.
func modelMissing(lower string) bool {
	if !strings.Contains(lower, "model") {
		return false
	}
	for _, w := range []string{"not found", "not_found", "does not exist", "doesn't exist",
		"unknown", "not supported", "unsupported", "no longer", "decommissioned",
		"deprecated", "invalid model", "not available", "unavailable"} {
		if strings.Contains(lower, w) {
			return true
		}
	}
	return false
}

// providerDetail lit le message d'une erreur de fournisseur, sous les formes
// rencontrées : {"error":{"message":…}} (OpenAI, Groq, OpenRouter, Gemini),
// [{"error":{…}}] (Gemini, parfois), {"error":"…"} et {"message":…}
// (Pollinations), ou un texte brut. Une page HTML ne dit rien d'utile. La clé
// n'en sort jamais, même si un fournisseur la recopiait.
func providerDetail(body []byte, key string) string {
	text := strings.TrimSpace(string(body))
	if text == "" || strings.HasPrefix(text, "<") {
		return ""
	}
	if msg := jsonMessage(body); msg != "" {
		text = msg
	} else if strings.HasPrefix(text, "{") || strings.HasPrefix(text, "[") {
		// Un objet sans message lisible : son texte brut en dit peu.
		return ""
	}
	if k := strings.TrimSpace(key); k != "" {
		text = strings.ReplaceAll(text, k, "…")
	}
	return oneLine(text, maxDetail)
}

func jsonMessage(body []byte) string {
	var list []json.RawMessage
	if json.Unmarshal(body, &list) == nil && len(list) > 0 {
		return jsonMessage(list[0])
	}
	var obj map[string]json.RawMessage
	if json.Unmarshal(body, &obj) != nil {
		return ""
	}
	for _, field := range []string{"error", "message", "detail", "details"} {
		raw, ok := obj[field]
		if !ok {
			continue
		}
		var s string
		if json.Unmarshal(raw, &s) == nil && strings.TrimSpace(s) != "" {
			return s
		}
		if msg := jsonMessage(raw); msg != "" {
			return msg
		}
	}
	return ""
}
