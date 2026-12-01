// Package mediahub est le client d'Onyx vers son compagnon de demandes
// (ADR-0089) : MediaHub par son API d'intégration v1, OnyxHub, l'ancien
// compagnon, par ses routes d'origine (ADR-0072 à 0077), ou Overseerr et
// Jellyseerr par l'API de Seerr (ADR-0136). L'appelant ne voit qu'un Client ;
// le dialecte vient du service réglé, ou se reconnaît au premier appel et se
// retient.
package mediahub

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
)

// V1Path est la base de l'API d'intégration v1 de MediaHub.
const V1Path = "/api/integrations/player/v1"

// playerFeatures annonce à MediaHub ce que ce serveur sait lire
// (X-Player-Features, séparé par des virgules) : `request-state` pour
// Availability.RequestState.
const playerFeatures = "request-state"

// maxResponseSize borne ce qu'on lit d'une réponse : une page de demandes
// tient en quelques dizaines de Ko.
const maxResponseSize = 8 << 20

var (
	// ErrNotConfigured : pas d'adresse ou pas de clé dans les réglages.
	ErrNotConfigured = errors.New("mediahub: not configured")
	// ErrUnreachable : l'adresse ne répond pas.
	ErrUnreachable = errors.New("mediahub: unreachable")
	// ErrUnsupported : le compagnon en face (OnyxHub) n'a pas cette fonction.
	ErrUnsupported = errors.New("mediahub: unsupported by this companion")
)

// StatusError est une réponse non 2xx du compagnon. Body est relayé à l'app :
// MediaHub y met { error, code } en français.
type StatusError struct {
	Status int
	Body   []byte
}

func (e *StatusError) Error() string {
	return fmt.Sprintf("mediahub: HTTP %d", e.Status)
}

// Refusal rend ce que le compagnon lui-même a répondu : { error, code }. Faux
// quand le corps n'est pas le sien : la page d'un proxy posé devant lui.
func (e *StatusError) Refusal() (message, code string, ok bool) {
	var body struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}
	if json.Unmarshal(e.Body, &body) != nil || body.Error == "" {
		return "", "", false
	}
	return body.Error, body.Code, true
}

// Account est le compte Onyx au nom duquel un appel est fait. Le zéro est un
// appel du serveur lui-même (disponibilités).
type Account struct {
	ID       int
	Username string
}

// Client parle au compagnon réglé dans Onyx. HTTP choisit l'échéance.
type Client struct {
	BaseURL string
	APIKey  string
	HTTP    *http.Client
	// Service dit quel compagnon est en face. Vide : MediaHub (ou OnyxHub).
	Service Service
	// Language est la langue des titres que le compagnon ne garde pas et va
	// chercher chez TMDB (Seerr), par exemple « fr-FR ». Vide : la sienne.
	Language string
}

func (c Client) base() string { return strings.TrimRight(strings.TrimSpace(c.BaseURL), "/") }
func (c Client) key() string  { return strings.TrimSpace(c.APIKey) }

// Configured dit si l'adresse et la clé sont réglées.
func (c Client) Configured() bool { return c.base() != "" && c.key() != "" }

// do envoie un appel et rend le statut et le corps. Une erreur n'est rendue
// que si l'appel n'a pas abouti.
func (c Client) do(ctx context.Context, method, path string, as Account, query url.Values, body []byte) (int, []byte, error) {
	header := http.Header{}
	header.Set("Authorization", "Bearer "+c.key())
	// Ce que ce serveur sait lire. Sans cette annonce, MediaHub ne dit pas
	// « en attente » d'un titre qui n'a qu'une demande : un Onyx qui ignore
	// requestState en ferait perdre « Lire » à un titre de sa bibliothèque.
	header.Set("X-Player-Features", playerFeatures)
	if as.Username != "" {
		header.Set("X-Player-Username", as.Username)
	}
	// L'id du compte Onyx est le lien stable : MediaHub y rattache le compte
	// connecté avec Onyx (ADR-0090), OnyxHub ses demandes (ADR-0075).
	if as.ID > 0 {
		header.Set("X-Player-Id", strconv.Itoa(as.ID))
	}
	return c.roundTrip(ctx, method, path, header, query, body)
}

// roundTrip est l'aller-retour commun aux dialectes : seuls les en-têtes
// changent de l'un à l'autre.
func (c Client) roundTrip(ctx context.Context, method, path string, header http.Header, query url.Values, body []byte) (int, []byte, error) {
	if !c.Configured() {
		return 0, nil, ErrNotConfigured
	}
	target := c.base() + path
	if len(query) > 0 {
		target += "?" + query.Encode()
	}
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}
	req, err := http.NewRequestWithContext(ctx, method, target, reader)
	if err != nil {
		return 0, nil, fmt.Errorf("mediahub: build %s %s: %w", method, path, err)
	}
	req.Header = header
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return 0, nil, fmt.Errorf("%w: %w", ErrUnreachable, err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(resp.Body, maxResponseSize))
	if err != nil {
		return 0, nil, fmt.Errorf("%w: read body: %w", ErrUnreachable, err)
	}
	return resp.StatusCode, raw, nil
}

// call est do, avec un statut hors 2xx rendu en *StatusError.
func (c Client) call(ctx context.Context, method, path string, as Account, query url.Values, body []byte) ([]byte, error) {
	status, raw, err := c.do(ctx, method, path, as, query, body)
	if err != nil {
		return nil, err
	}
	if status < 200 || status > 299 {
		return nil, &StatusError{Status: status, Body: raw}
	}
	return raw, nil
}
