package listassistant

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"unicode/utf8"
)

// Les bornes d'une conversation et d'une proposition. Elles protègent le quota
// du fournisseur (une requête coûte ses jetons d'entrée) et celui de TMDB (un
// titre proposé est une recherche).
const (
	// MaxHistory : les derniers tours gardés. Au-delà, les plus anciens
	// tombent : la proposition en cours est dans le dernier tour de
	// l'assistant.
	MaxHistory = 12
	// MaxMessageRunes borne un tour. La proposition renvoyée en contexte fait
	// quelques milliers de signes.
	MaxMessageRunes = 12000
	// MaxUserRunes borne ce qu'une personne tape.
	MaxUserRunes = 600
	// MaxTitles borne une proposition.
	MaxTitles = 80
	// maxSections et maxNameRunes suivent ce qu'une liste accepte.
	maxSections  = 20
	maxNameRunes = 60
	// maxExisting : les titres déjà dans la liste que la consigne cite.
	maxExisting = 300
	maxReply    = 400
)

// Brief est ce que le modèle sait de la liste : son nom, ses catégories et
// ses titres. Rien du compte ni de ce qu'il a regardé.
type Brief struct {
	ListName string
	Sections []string
	// Existing : les titres déjà rangés, « Titre (année) ».
	Existing []string
	// Language : la langue de la réponse, en toutes lettres (« français »).
	Language string
}

// Draft est la proposition du modèle, avant que TMDB n'ait rien vérifié.
type Draft struct {
	Reply    string         `json:"reply"`
	Sections []DraftSection `json:"sections,omitempty"`
	// Titles et Scope : la forme d'une recommandation (recommend.go), sans
	// catégories. ParseDraft range Titles dans une catégorie sans nom.
	Titles []DraftTitle `json:"titles,omitempty"`
	Scope  string       `json:"scope,omitempty"`
}

// DraftSection est une catégorie proposée ; un nom vide range hors catégorie.
type DraftSection struct {
	Name   string       `json:"name"`
	Titles []DraftTitle `json:"titles"`
}

// DraftTitle est un titre proposé : de quoi le retrouver dans TMDB.
type DraftTitle struct {
	Title string `json:"title"`
	Year  year   `json:"year"`
	// Kind : « movie » ou « tv ».
	Kind string `json:"type"`
	// Season : une seule saison de la série ; 0, le titre entier.
	Season season `json:"season,omitempty"`
}

// maxSeason suit ce qu'une liste accepte (watchlists.MaxSeasonNumber) ; le
// paquet ne dépend pas des listes.
const maxSeason = 5000

// season lit un numéro de saison écrit en nombre ou en texte (« 2 »,
// « Season 2 ») : les modèles hésitent là aussi. Ce qui n'en est pas un vaut
// 0, le titre entier.
type season int

func (s *season) UnmarshalJSON(data []byte) error {
	digits := strings.Builder{}
	for _, r := range string(data) {
		if r >= '0' && r <= '9' {
			digits.WriteRune(r)
		} else if digits.Len() > 0 {
			break
		}
	}
	n, err := strconv.Atoi(digits.String())
	if err != nil || n < 1 || n > maxSeason {
		*s = 0
		return nil
	}
	*s = season(n)
	return nil
}

// year lit une année écrite en nombre ou en texte : les modèles hésitent.
type year int

func (y *year) UnmarshalJSON(data []byte) error {
	text := strings.Trim(strings.TrimSpace(string(data)), `"`)
	if len(text) > 4 {
		text = text[:4]
	}
	n, err := strconv.Atoi(text)
	if err != nil || n < 1870 || n > 2100 {
		*y = 0
		return nil
	}
	*y = year(n)
	return nil
}

func systemPrompt(b Brief, maxTitles int) string {
	var sb strings.Builder
	// La consigne commence par ce qu'il faut faire. Elle commençait par le
	// refus (« tu ne fais rien d'autre : à toute autre demande… ») : le modèle
	// de Pollinations l'appliquait à tout, « Tous les films Marvel dans
	// l'ordre de sortie » compris. Le refus est maintenant la dernière règle,
	// bornée aux demandes sans rapport.
	sb.WriteString(`Tu composes des listes de films et de séries. La personne décrit ce qu'elle veut dans sa liste (une saga, un réalisateur, un genre, une époque, un classement) et tu proposes les titres qui y répondent.

Réponds uniquement par un objet JSON, sans texte autour, de cette forme :
{"reply": "...", "sections": [{"name": "...", "titles": [{"title": "...", "year": 2008, "type": "movie"}]}]}

- "reply" : une ou deux phrases en `)
	sb.WriteString(b.Language)
	sb.WriteString(`, qui disent ce que tu proposes, sans énumérer les titres.
- "sections" : les catégories demandées, dans l'ordre demandé. Si personne ne demande de catégories, une seule section au "name" vide.
- "title" : le titre original ou anglais de l'œuvre. "year" : l'année de sa première sortie. "type" : "movie" pour un film, "tv" pour une série.
- Une série peut entrer saison par saison : ajoute "season" (un nombre) au titre pour ne proposer que cette saison, par exemple {"title": "Loki", "year": 2021, "type": "tv", "season": 1}. Fais-le quand on te le demande, ou quand l'ordre demandé place une saison entre d'autres titres (une saga où films et saisons s'enchaînent). Sans "season", c'est la série entière.
- Respecte l'ordre demandé (sortie, chronologie de l'histoire, classement).
- Au plus `)
	sb.WriteString(strconv.Itoa(maxTitles))
	sb.WriteString(` titres. Si la demande en compte davantage, donne les premiers dans l'ordre demandé et dis dans "reply" où tu t'arrêtes, pour qu'on puisse te demander la suite.
- Ne propose que des œuvres qui existent : dans le doute, laisse-la de côté.
- Chaque réponse remplace la précédente : quand on te demande une retouche, redonne la proposition entière, retouchée.
- Ne repropose pas un titre déjà dans la liste.
- Seulement si la demande n'a aucun rapport avec des films ou des séries : "reply" dit en une phrase que tu ne sais que composer des listes, et "sections" est vide.

`)
	fmt.Fprintf(&sb, "La liste s'appelle « %s ».", oneLine(b.ListName, maxNameRunes*2))
	if len(b.Sections) > 0 {
		sb.WriteString(" Ses catégories : ")
		sb.WriteString(strings.Join(b.Sections, ", "))
		sb.WriteString(".")
	}
	if len(b.Existing) == 0 {
		sb.WriteString(" Elle est vide.")
	} else {
		existing := b.Existing
		if len(existing) > maxExisting {
			existing = existing[:maxExisting]
		}
		sb.WriteString(" Elle contient déjà : ")
		sb.WriteString(strings.Join(existing, " ; "))
		sb.WriteString(".")
	}
	return sb.String()
}

// oneLine ramène un texte venu d'ailleurs à une ligne bornée : un nom de liste
// ne doit pas pouvoir ajouter de consignes à la suite des nôtres.
func oneLine(text string, max int) string {
	text = strings.Join(strings.Fields(text), " ")
	if utf8.RuneCountInString(text) > max {
		text = string([]rune(text)[:max])
	}
	return text
}

// CleanHistory valide la conversation reçue de l'app : des tours « user » et
// « assistant », le dernier de la personne. Les plus anciens tombent au-delà
// de MaxHistory.
func CleanHistory(history []Message) ([]Message, bool) {
	if len(history) == 0 || len(history) > 4*MaxHistory {
		return nil, false
	}
	out := make([]Message, 0, len(history))
	for _, m := range history {
		content := strings.TrimSpace(m.Content)
		max := MaxMessageRunes
		switch m.Role {
		case "user":
			max = MaxUserRunes
		case "assistant":
		default:
			return nil, false
		}
		if content == "" || utf8.RuneCountInString(content) > max {
			return nil, false
		}
		out = append(out, Message{Role: m.Role, Content: content})
	}
	if out[len(out)-1].Role != "user" {
		return nil, false
	}
	if len(out) > MaxHistory {
		out = out[len(out)-MaxHistory:]
	}
	return out, true
}

// Propose demande une proposition au modèle. history est déjà passée par
// CleanHistory.
func (c Client) Propose(ctx context.Context, brief Brief, history []Message) (Draft, error) {
	raw, err := c.Complete(ctx, c.Provider.messages(brief, history), true)
	if err != nil {
		return Draft{}, err
	}
	return ParseDraft(raw)
}

// messages compose la demande dans ce que le service accepte. Quand elle
// dépasse, les tours les plus anciens tombent d'abord (la proposition en cours
// est dans le dernier tour de l'assistant), puis les titres déjà dans la liste
// que la consigne cite : le serveur écarte de toute façon les doublons à
// l'ajout.
func (p Provider) messages(brief Brief, history []Message) []Message {
	return p.fit(history,
		func() string { return systemPrompt(brief, p.MaxTitles()) },
		func() bool {
			if len(brief.Existing) == 0 {
				return false
			}
			brief.Existing = brief.Existing[:len(brief.Existing)/2]
			return true
		})
}

// fit compose une demande (la consigne de system, puis history) dans ce que
// le service accepte : les tours les plus anciens tombent d'abord, puis
// shrink raccourcit la consigne tant qu'il le peut.
func (p Provider) fit(history []Message, system func() string, shrink func() bool) []Message {
	build := func() ([]Message, int) {
		out := append([]Message{{Role: "system", Content: system()}}, history...)
		size := 0
		for _, m := range out {
			size += len(m.Content)
		}
		return out, size
	}
	out, size := build()
	if p.maxPrompt <= 0 {
		return out
	}
	for size > p.maxPrompt && len(history) > 1 {
		history = history[1:]
		out, size = build()
	}
	for size > p.maxPrompt && shrink() {
		out, size = build()
	}
	return out
}

// ParseDraft lit la réponse du modèle. Elle tolère ce que les modèles ajoutent
// malgré la consigne (une clôture de code, une phrase avant l'objet) et
// ramène la proposition dans ses bornes.
func ParseDraft(raw string) (Draft, error) {
	start, end := strings.Index(raw, "{"), strings.LastIndex(raw, "}")
	if start < 0 || end <= start {
		return Draft{}, ErrBadAnswer
	}
	var draft Draft
	if err := json.Unmarshal([]byte(raw[start:end+1]), &draft); err != nil {
		var ok bool
		if draft, ok = cutShort(raw[start : end+1]); !ok {
			return Draft{}, ErrBadAnswer
		}
	}
	draft.Reply = oneLine(draft.Reply, maxReply)
	if len(draft.Titles) > 0 {
		draft.Sections = append(draft.Sections, DraftSection{Titles: draft.Titles})
		draft.Titles = nil
	}

	seen := map[string]bool{}
	total := 0
	sections := make([]DraftSection, 0, len(draft.Sections))
	for _, sec := range draft.Sections {
		if len(sections) == maxSections {
			break
		}
		clean := DraftSection{Name: oneLine(sec.Name, maxNameRunes), Titles: []DraftTitle{}}
		for _, t := range sec.Titles {
			if total == MaxTitles {
				break
			}
			t.Title = oneLine(t.Title, 200)
			t.Kind = draftKind(t.Kind)
			if t.Kind != "tv" {
				// Un film n'a pas de saison, quoi qu'en dise le modèle.
				t.Season = 0
			}
			key := t.Kind + "|" + strings.ToLower(t.Title) + "|" + strconv.Itoa(int(t.Year)) + "|" + strconv.Itoa(int(t.Season))
			if t.Title == "" || seen[key] {
				continue
			}
			seen[key] = true
			total++
			clean.Titles = append(clean.Titles, t)
		}
		if len(clean.Titles) > 0 {
			sections = append(sections, clean)
		}
	}
	draft.Sections = sections
	if draft.Reply == "" && total == 0 {
		return Draft{}, ErrBadAnswer
	}
	return draft, nil
}

// cutShort lit une réponse que le service a coupée à sa limite de taille (vu
// chez Pollinations : 200, « finish_reason: length », l'objet s'arrête au
// milieu d'un titre). object finit par la dernière accolade fermante reçue,
// donc par le dernier titre entier, ou par une catégorie entière : il ne
// manque que ce qui referme la liste. Les titres complets valent mieux qu'un
// « reformulez ».
func cutShort(object string) (Draft, bool) {
	for _, closing := range []string{"]}]}", "]}"} {
		var draft Draft
		if json.Unmarshal([]byte(object+closing), &draft) == nil {
			return draft, true
		}
	}
	return Draft{}, false
}

func draftKind(kind string) string {
	switch strings.ToLower(strings.TrimSpace(kind)) {
	case "tv", "show", "series", "serie", "série":
		return "tv"
	}
	return "movie"
}

// Context rend la proposition sous la forme que le modèle doit produire : c'est
// ce que l'app renvoie comme tour de l'assistant, pour qu'une retouche (« dans
// l'ordre de l'histoire plutôt ») parte de la proposition en cours.
func (d Draft) Context() string {
	data, err := json.Marshal(d)
	if err != nil {
		return d.Reply
	}
	return string(data)
}
