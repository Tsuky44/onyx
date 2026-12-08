// Package listassistant compose une liste de films et de séries à partir d'une
// phrase : il la confie à un modèle de langage hébergé ailleurs, puis fait
// vérifier chaque titre par TMDB. Voir l'ADR
// 2026-12-07-fytroz-un-assistant-compose-une-liste.
//
// Le modèle ne décide de rien : il propose des titres, et seuls ceux que TMDB
// reconnaît ressortent d'ici. Rien n'est écrit dans une liste par ce paquet.
//
// Il ne lit ni les réglages ni la base des médias : son appelant lui donne le
// fournisseur, la clé et l'accès à TMDB. C'est ce qui laisse config valider un
// fournisseur sans cycle d'imports.
package listassistant

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Provider est un service qui héberge des modèles et parle le protocole
// « chat completions » d'OpenAI. Tous ceux retenus le parlent : un seul client
// les sert.
type Provider struct {
	ID      string
	baseURL string
	// chatPath : le chemin des « chat completions » quand ce n'est pas celui
	// du protocole.
	chatPath string
	// keyless : le service répond sans clé ni compte, et ne sert qu'un modèle
	// qu'il ne laisse pas choisir. Rien ne se règle : c'est ce qui en fait le
	// service d'un serveur neuf.
	keyless bool
	// maxTitles et maxPrompt : ce que le service accepte quand c'est moins que
	// nos propres bornes (0 : les nôtres). maxPrompt compte les octets de tous
	// les messages.
	maxTitles int
	maxPrompt int
	// spacing : l'écart que le service impose entre deux réponses. Une demande
	// partie plus tôt serait refusée et lui compterait quand même : la chaîne
	// passe au suivant (Health.Record).
	spacing time.Duration
	// preferred : les modèles à proposer d'office, du meilleur au repli. Un nom
	// de modèle vit quelques mois (celui que tous les guides citaient pour Groq
	// a été retiré en août 2026) : la liste réelle se lit chez le fournisseur,
	// celle-ci ne fait que choisir dedans.
	preferred []string
	// keep écarte de la liste ce qui n'écrit pas de texte (transcription,
	// images, filtres) ou, chez OpenRouter, ce qui se paie.
	keep func(model string) bool
}

var providers = []Provider{
	{
		// L'API « classique » de Pollinations, lue dans sa documentation
		// (APIDOCS.md du dépôt pollinations/pollinations, décembre 2026) :
		// sans clé, un seul modèle, une réponse toutes les 45 secondes et cent
		// par jour par adresse IP, 16 000 caractères par demande et 1 500
		// jetons par réponse. Au-delà : 402 avec Retry-After.
		ID:       "pollinations",
		baseURL:  "https://text.pollinations.ai",
		chatPath: "/openai",
		keyless:  true,
		// Mesuré le 2026-12-07 : 72 titres font 1 209 jetons, et la réponse
		// est coupée net à 1 500 (ParseDraft garde alors les titres entiers).
		maxTitles: 70,
		// Sous les 16 000 annoncés : l'enveloppe JSON compte aussi.
		maxPrompt: 14000,
		spacing:   45 * time.Second,
		keep:      func(string) bool { return false },
	},
	{
		ID:        "groq",
		baseURL:   "https://api.groq.com/openai/v1",
		preferred: []string{"openai/gpt-oss-120b"},
		keep:      without("whisper", "tts", "guard"),
	},
	{
		ID:        "gemini",
		baseURL:   "https://generativelanguage.googleapis.com/v1beta/openai",
		preferred: []string{"gemini-2.5-flash"},
		keep: func(model string) bool {
			return strings.HasPrefix(model, "gemini-") &&
				without("embedding", "image", "tts", "audio", "live")(model)
		},
	},
	{
		ID:        "openrouter",
		baseURL:   "https://openrouter.ai/api/v1",
		preferred: []string{"openrouter/free"},
		// Un modèle payant choisi par mégarde facturerait le compte : seuls les
		// gratuits se proposent.
		keep: func(model string) bool {
			return model == "openrouter/free" || strings.HasSuffix(model, ":free")
		},
	},
}

func without(words ...string) func(string) bool {
	return func(model string) bool {
		for _, w := range words {
			if strings.Contains(model, w) {
				return false
			}
		}
		return true
	}
}

// DefaultProvider est le fournisseur d'un serveur qui n'a rien choisi : celui
// qui marche sans rien régler.
const DefaultProvider = "pollinations"

// DefaultOrder est le classement d'un serveur qui n'a rien rangé, du meilleur
// au dernier recours (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services) :
// Groq d'abord, rapide et au quota gratuit le plus large ; Gemini ensuite, qui
// connaît bien le cinéma mais compte peu de demandes gratuites par jour ;
// OpenRouter, dont le modèle gratuit change et dont la limite du jour est
// basse ; Pollinations en dernier, sans clé mais lent à reprendre (45 s) et
// borné à 70 titres. Un service sans clé réglée est sauté : un serveur neuf ne
// sert donc que Pollinations.
func DefaultOrder() []string {
	return []string{"groq", "gemini", "openrouter", "pollinations"}
}

// Keyless dit si le service répond sans clé. Il ne laisse alors pas non plus
// choisir de modèle.
func (p Provider) Keyless() bool { return p.keyless }

// MaxTitles borne une proposition chez ce service.
func (p Provider) MaxTitles() int {
	if p.maxTitles > 0 && p.maxTitles < MaxTitles {
		return p.maxTitles
	}
	return MaxTitles
}

// ParseProvider reconnaît l'identifiant d'un fournisseur.
func ParseProvider(id string) (Provider, bool) {
	for _, p := range providers {
		if p.ID == id {
			return p, true
		}
	}
	return Provider{}, false
}

// PickModel choisit un modèle dans ceux que le fournisseur sert : celui déjà
// réglé s'il existe encore, sinon le premier des préférés. Vide quand aucun ne
// convient : l'administrateur choisit alors lui-même.
func (p Provider) PickModel(available []string, current string) string {
	has := map[string]bool{}
	for _, m := range available {
		has[m] = true
	}
	if has[current] {
		return current
	}
	for _, m := range p.preferred {
		if has[m] {
			return m
		}
	}
	return ""
}

// Les refus d'un fournisseur que l'appelant sait expliquer.
var (
	// ErrNoKey : aucune clé n'est réglée.
	ErrNoKey = errors.New("listassistant: no API key")
	// ErrInvalidKey : le fournisseur refuse la clé.
	ErrInvalidKey = errors.New("listassistant: API key rejected")
	// ErrQuota : le quota du compte chez le fournisseur est atteint.
	ErrQuota = errors.New("listassistant: provider quota reached")
	// ErrModel : le fournisseur ne sert pas, ou plus, ce modèle.
	ErrModel = errors.New("listassistant: model unavailable")
	// ErrBadAnswer : le modèle a répondu autre chose que la proposition
	// attendue.
	ErrBadAnswer = errors.New("listassistant: unusable answer")
	// ErrNeedsKey : un service sans clé refuse la demande anonyme. Son accès
	// libre n'est pas garanti : il a pu fermer.
	ErrNeedsKey = errors.New("listassistant: anonymous access refused")
)

// QuotaError est un ErrQuota dont le service a dit quand réessayer.
type QuotaError struct {
	RetryAfter time.Duration
}

func (e QuotaError) Error() string { return ErrQuota.Error() }

// Unwrap fait reconnaître un QuotaError par errors.Is(err, ErrQuota).
func (e QuotaError) Unwrap() error { return ErrQuota }

// quota lit l'en-tête Retry-After, en secondes ou en date.
func quota(header http.Header) error {
	value := strings.TrimSpace(header.Get("Retry-After"))
	if seconds, err := strconv.Atoi(value); err == nil && seconds > 0 {
		return QuotaError{RetryAfter: time.Duration(seconds) * time.Second}
	}
	if at, err := http.ParseTime(value); err == nil {
		if wait := time.Until(at); wait > 0 {
			return QuotaError{RetryAfter: wait}
		}
	}
	return ErrQuota
}

// refused nomme un 401 ou un 403 : la clé chez un service qui en veut une,
// l'accès anonyme chez un service sans clé.
func (p Provider) refused() error {
	if p.keyless {
		return ErrNeedsKey
	}
	return ErrInvalidKey
}

// Message est un tour de la conversation, au format du protocole.
type Message struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

// Client parle à un fournisseur avec une clé. La clé ne voyage que dans
// l'en-tête d'autorisation : aucune erreur d'ici ne la cite. Un service sans
// clé ne reçoit pas cet en-tête, même si une clé traîne dans les réglages.
type Client struct {
	HTTP     *http.Client
	Provider Provider
	Key      string
	Model    string
}

// maxAnswerBytes borne la réponse lue : une proposition de quatre-vingts
// titres tient en quelques kilo-octets.
const maxAnswerBytes = 1 << 20

func (c Client) do(ctx context.Context, method, path string, body []byte) (int, http.Header, []byte, error) {
	if !c.Provider.keyless && strings.TrimSpace(c.Key) == "" {
		return 0, nil, nil, ErrNoKey
	}
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}
	req, err := http.NewRequestWithContext(ctx, method, c.Provider.baseURL+path, reader)
	if err != nil {
		return 0, nil, nil, fmt.Errorf("listassistant: %s %s: invalid request", method, path)
	}
	if !c.Provider.keyless {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(c.Key))
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return 0, nil, nil, fmt.Errorf("listassistant: %s %s: %w", method, path, withoutURL(err))
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxAnswerBytes))
	if err != nil {
		return 0, nil, nil, fmt.Errorf("listassistant: %s %s: read: %w", method, path, err)
	}
	return resp.StatusCode, resp.Header, data, nil
}

// withoutURL rend la cause d'une erreur de net/http sans l'adresse qu'elle
// cite : le journal n'a pas à dire chez quel fournisseur va chaque phrase.
func withoutURL(err error) error {
	var urlErr *url.Error
	if errors.As(err, &urlErr) {
		return urlErr.Err
	}
	return err
}

// Models lit les modèles que le fournisseur sert à cette clé, triés, sans ceux
// qui n'écrivent pas de texte. Un service sans clé n'en laisse choisir aucun :
// la liste est vide, sans requête.
func (c Client) Models(ctx context.Context) ([]string, error) {
	if c.Provider.keyless {
		return []string{}, nil
	}
	status, header, data, err := c.do(ctx, http.MethodGet, "/models", nil)
	if err != nil {
		return nil, err
	}
	switch {
	case status == http.StatusOK:
	case status == http.StatusBadRequest, status == http.StatusUnauthorized, status == http.StatusForbidden:
		// La requête ne porte rien d'autre que la clé : un 400 parle d'elle
		// (c'est la réponse de Gemini à une clé inconnue).
		return nil, ErrInvalidKey
	case status == http.StatusTooManyRequests:
		return nil, quota(header)
	default:
		return nil, fmt.Errorf("listassistant: GET /models: HTTP %d", status)
	}
	var list struct {
		Data []struct {
			ID string `json:"id"`
		} `json:"data"`
	}
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, fmt.Errorf("listassistant: GET /models: %w", err)
	}
	seen := map[string]bool{}
	var out []string
	for _, m := range list.Data {
		// Gemini préfixe ses modèles de « models/ », qu'il n'attend pas en
		// retour.
		id := strings.TrimPrefix(strings.TrimSpace(m.ID), "models/")
		if id == "" || seen[id] || !c.Provider.keep(id) {
			continue
		}
		seen[id] = true
		out = append(out, id)
	}
	sort.Strings(out)
	return out, nil
}

type completionRequest struct {
	Model          string          `json:"model,omitempty"`
	Messages       []Message       `json:"messages"`
	Temperature    *float64        `json:"temperature,omitempty"`
	ResponseFormat *responseFormat `json:"response_format,omitempty"`
}

// temperature : basse, une liste ne s'invente pas.
var temperature = 0.2

type responseFormat struct {
	Type string `json:"type"`
}

// Complete envoie la conversation et rend le texte de la réponse. asJSON
// demande au fournisseur de garantir un objet JSON ; un modèle qui ne connaît
// pas ce mode refuse la requête (400), elle repart alors sans lui : la
// consigne suffit à la plupart, et la lecture de la réponse tolère le reste.
//
// Un service sans clé ne reçoit que les messages : il n'a qu'un modèle, ignore
// la température, et chaque requête lui compte, même refusée. Rien de ce qui
// pourrait la faire refuser ne part donc.
func (c Client) Complete(ctx context.Context, messages []Message, asJSON bool) (string, error) {
	req := completionRequest{Messages: messages}
	path := "/chat/completions"
	if c.Provider.chatPath != "" {
		path = c.Provider.chatPath
	}
	if c.Provider.keyless {
		asJSON = false
	} else {
		if strings.TrimSpace(c.Model) == "" {
			return "", ErrModel
		}
		req.Model, req.Temperature = c.Model, &temperature
	}
	if asJSON {
		req.ResponseFormat = &responseFormat{Type: "json_object"}
	}
	body, err := json.Marshal(req)
	if err != nil {
		return "", fmt.Errorf("listassistant: encode request: %w", err)
	}
	status, header, data, err := c.do(ctx, http.MethodPost, path, body)
	if err != nil {
		return "", err
	}
	switch {
	case status == http.StatusOK:
	case status == http.StatusUnauthorized, status == http.StatusForbidden:
		return "", c.Provider.refused()
	// 402 : la réponse de Pollinations au-delà de ses limites.
	case status == http.StatusTooManyRequests, status == http.StatusPaymentRequired:
		return "", quota(header)
	case status == http.StatusNotFound:
		return "", ErrModel
	case status == http.StatusBadRequest && asJSON:
		return c.Complete(ctx, messages, false)
	case status == http.StatusBadRequest && bytes.Contains(bytes.ToLower(data), []byte("model")):
		return "", ErrModel
	default:
		return "", fmt.Errorf("listassistant: POST %s: HTTP %d", path, status)
	}
	var answer struct {
		Choices []struct {
			Message struct {
				Content string `json:"content"`
			} `json:"message"`
		} `json:"choices"`
	}
	if err := json.Unmarshal(data, &answer); err != nil || len(answer.Choices) == 0 {
		return "", ErrBadAnswer
	}
	return answer.Choices[0].Message.Content, nil
}
