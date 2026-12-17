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
	ID string
	// label : le nom que lisent les personnes, dans un message d'échec.
	label   string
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
	// reasoningEffort : l'effort de réflexion demandé à un modèle qui réfléchit
	// avant de répondre (vide : celui du fournisseur).
	reasoningEffort string
	// noTemperature : le fournisseur ne veut plus de température. Google la
	// déclare obsolète pour les Gemini 3.5 à 3.8 Flash et tous les Gemini 4
	// (« Remove these parameters from all requests »,
	// aistudio.google.com/docs/whats-new-gemini-3.6, décembre 2026), et ses
	// guides des Gemini 3 voyaient un modèle sous 1.0 boucler : le
	// 2026-12-17, gemini-3.8-flash n'avait pas fini « Réponds OK » en 50 s,
	// avec nos 0.2.
	noTemperature bool
	// maxTokens borne la réponse, réflexion comprise (0 : la borne du
	// fournisseur). Chez Google, 64 000 jetons par défaut : un modèle qui
	// boucle écrivait jusqu'à ce que notre délai tombe, et l'échec se lisait
	// « trop lent » au lieu de « réponse coupée ».
	maxTokens int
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
		label:    "Pollinations",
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
		label:     "Groq",
		baseURL:   "https://api.groq.com/openai/v1",
		preferred: []string{"openai/gpt-oss-120b"},
		keep:      without("whisper", "tts", "guard"),
	},
	{
		ID:        "gemini",
		label:     "Google Gemini",
		baseURL:   "https://generativelanguage.googleapis.com/v1beta/openai",
		preferred: []string{"gemini-2.5-flash"},
		// Les Gemini 3 et 4 réfléchissent toujours, et par défaut longtemps :
		// le 2026-12-17, gemini-4-hydrogen n'avait pas fini « Réponds OK » en
		// 25 s, alors que Google comptait la demande comme réussie. « low »
		// est accepté par les 2.5, 3 et 4 (aistudio.google.com/docs/openai,
		// décembre 2026) ; un modèle qui le refuse reçoit la demande sans lui
		// (Complete).
		reasoningEffort: "low",
		noTemperature:   true,
		// Une liste de vingt titres en JSON tient en un millier de jetons, la
		// réflexion « low » en quelques centaines.
		maxTokens: 4096,
		keep: func(model string) bool {
			return strings.HasPrefix(model, "gemini-") &&
				without("embedding", "image", "tts", "audio", "live")(model)
		},
	},
	{
		ID:        "openrouter",
		label:     "OpenRouter",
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

// Label est le nom du service pour une personne.
func (p Provider) Label() string {
	if p.label == "" {
		return p.ID
	}
	return p.label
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
	op := method + " " + path
	req, err := http.NewRequestWithContext(ctx, method, c.Provider.baseURL+path, reader)
	if err != nil {
		return 0, nil, nil, fmt.Errorf("listassistant: %s: invalid request", op)
	}
	if !c.Provider.keyless {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(c.Key))
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	start := time.Now()
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return 0, nil, nil, waited(transportFailure(op, err), start, "no response")
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxAnswerBytes))
	if err != nil {
		// Le délai tombe souvent ici : les en-têtes arrivent, le corps attend
		// que le modèle ait fini.
		return 0, nil, nil, waited(transportFailure(op, err), start, fmt.Sprintf("HTTP %d received, body unfinished", resp.StatusCode))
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
	if status != http.StatusOK {
		f := c.failure("GET /models", status, header, data)
		switch {
		case status == http.StatusBadRequest:
			// La requête ne porte rien d'autre que la clé : un 400 parle
			// d'elle (c'est la réponse de Gemini à une clé inconnue).
			f.Kind = ErrInvalidKey
		case errors.Is(f.Kind, ErrModel):
			// Aucun modèle n'est demandé ici : un 404 est l'adresse.
			f.Kind = ErrRejected
		}
		return nil, f
	}
	var list struct {
		Data []struct {
			ID string `json:"id"`
		} `json:"data"`
	}
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, &Failure{Kind: ErrBadAnswer, Op: "GET /models", Status: status, Detail: providerDetail(data, c.Key)}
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
	Model           string          `json:"model,omitempty"`
	Messages        []Message       `json:"messages"`
	Temperature     *float64        `json:"temperature,omitempty"`
	MaxTokens       int             `json:"max_tokens,omitempty"`
	ResponseFormat  *responseFormat `json:"response_format,omitempty"`
	ReasoningEffort string          `json:"reasoning_effort,omitempty"`
}

// temperature : basse, une liste ne s'invente pas.
var temperature = 0.2

type responseFormat struct {
	Type string `json:"type"`
}

// Complete envoie la conversation et rend le texte de la réponse. asJSON
// demande au fournisseur de garantir un objet JSON, et un service qui
// réfléchit reçoit l'effort qui lui convient ; un modèle qui ne connaît pas
// l'un ou l'autre refuse la requête (400), elle repart alors sans eux : la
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
		req.Model = c.Model
		if !c.Provider.noTemperature {
			req.Temperature = &temperature
		}
		req.ReasoningEffort = c.Provider.reasoningEffort
		req.MaxTokens = c.Provider.maxTokens
	}
	if asJSON {
		req.ResponseFormat = &responseFormat{Type: "json_object"}
	}
	op := "POST " + path
	retriedDown := false
	for {
		body, err := json.Marshal(req)
		if err != nil {
			return "", fmt.Errorf("listassistant: encode request: %w", err)
		}
		status, header, data, err := c.do(ctx, http.MethodPost, path, body)
		if err != nil {
			return "", err
		}
		if status == http.StatusOK {
			return c.readAnswer(op, header, data)
		}
		f := c.failure(op, status, header, data)
		if status == http.StatusBadRequest && errors.Is(f, ErrRejected) &&
			(req.ResponseFormat != nil || req.ReasoningEffort != "") {
			req.ResponseFormat, req.ReasoningEffort = nil, ""
			continue
		}
		// Un modèle surchargé (Gemini, le 2026-12-17 : 503 « This model is
		// currently experiencing high demand ») se réessaie une fois après une
		// courte pause : Google dit ces pics passagers et conseille de
		// réessayer un 5xx. Pas un service sans clé, à qui chaque requête
		// compte, même refusée.
		if errors.Is(f, ErrDown) && !retriedDown && !c.Provider.keyless {
			retriedDown = true
			select {
			case <-time.After(downRetryAfter):
				continue
			case <-ctx.Done():
				return "", f
			}
		}
		return "", f
	}
}

// downRetryAfter : la pause avant de réessayer un fournisseur surchargé. Une
// variable pour que les tests ne l'attendent pas.
var downRetryAfter = 3 * time.Second

// readAnswer lit le texte d'un 200. Certains fournisseurs (OpenRouter, quand
// le modèle derrière lui échoue) rendent une erreur avec ce code : elle se
// nomme comme si elle était arrivée avec le sien.
func (c Client) readAnswer(op string, header http.Header, data []byte) (string, error) {
	var answer struct {
		Choices []struct {
			Message struct {
				Content string `json:"content"`
			} `json:"message"`
			FinishReason string `json:"finish_reason"`
		} `json:"choices"`
		Error *struct {
			Code json.RawMessage `json:"code"`
		} `json:"error"`
	}
	if err := json.Unmarshal(data, &answer); err != nil {
		return "", &Failure{Kind: ErrBadAnswer, Op: op, Status: http.StatusOK,
			Detail: strconv.Quote(oneLine(string(data), maxDetail))}
	}
	if len(answer.Choices) == 0 {
		if answer.Error != nil {
			if code, err := strconv.Atoi(strings.Trim(string(answer.Error.Code), `"`)); err == nil && code >= 400 {
				return "", c.failure(op, code, header, data)
			}
		}
		detail := providerDetail(data, c.Key)
		if detail == "" {
			detail = "no choices"
		}
		return "", &Failure{Kind: ErrBadAnswer, Op: op, Status: http.StatusOK, Detail: detail}
	}
	choice := answer.Choices[0]
	if strings.TrimSpace(choice.Message.Content) == "" {
		// Vu quand un modèle qui réfléchit épuise ses jetons avant d'écrire,
		// ou quand un filtre coupe la réponse : finish_reason le dit.
		return "", &Failure{Kind: ErrBadAnswer, Op: op, Status: http.StatusOK,
			Detail: "empty answer, finish_reason=" + choice.FinishReason}
	}
	return choice.Message.Content, nil
}
