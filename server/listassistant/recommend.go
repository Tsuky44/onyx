package listassistant

import (
	"context"
	"strconv"
	"strings"
)

// Les recommandations : le même modèle, à qui l'on demande quoi regarder
// plutôt que quoi ranger (ADR
// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).

// MaxRecommendations borne une réponse : on choisit dans une trentaine de
// titres, pas dans une saga, et la réponse d'un service sans clé est coupée à
// 1 500 jetons.
const MaxRecommendations = 30

// Les bornes de ce que la consigne cite du compte et du serveur.
const (
	// MaxWatched : assez de titres récents pour cerner des goûts.
	MaxWatched = 40
	// MaxLibrary : les titres du serveur que la consigne peut citer.
	MaxLibrary = 600
)

// RecommendBrief est ce que le modèle sait pour recommander.
type RecommendBrief struct {
	// Language : la langue de la réponse, en toutes lettres (« français »).
	Language string
	// Watched : ce que le compte a regardé récemment, « Titre (année) ». Vide
	// quand il ne veut pas qu'on en tienne compte : rien de lui ne sort alors
	// du serveur.
	Watched []string
	// Library : des titres du serveur, « Titre (année) ». LibraryComplete : ils
	// y sont tous.
	Library         []string
	LibraryComplete bool
	// ServerOnly : la personne s'en tient à ce que le serveur a.
	ServerOnly bool
}

// ServerOnly dit que le modèle a compris une demande bornée au serveur.
func (d Draft) ServerOnly() bool {
	return strings.EqualFold(strings.TrimSpace(d.Scope), "server")
}

func recommendPrompt(b RecommendBrief) string {
	var sb strings.Builder
	sb.WriteString(`Tu recommandes des films et des séries à une personne, d'après ce qu'elle demande : un genre, une humeur, une époque, « comme tel film », ou ses habitudes.

Réponds uniquement par un objet JSON, sans texte autour, de cette forme :
{"reply": "...", "scope": "any", "titles": [{"title": "...", "year": 2008, "type": "movie"}]}

- "reply" : une ou deux phrases en `)
	sb.WriteString(b.Language)
	sb.WriteString(`, qui disent ce que tu proposes et pourquoi, sans énumérer les titres. Un titre cité s'y écrit entre « », jamais entre guillemets droits.
- "title" : le titre original ou anglais de l'œuvre. "year" : l'année de sa première sortie. "type" : "movie" pour un film, "tv" pour une série.
- "scope" : "server" si la personne veut seulement ce qui est sur son serveur (« sur le serveur », « que j'ai déjà », « dans ma bibliothèque »), sinon "any".
- Au plus `)
	sb.WriteString(strconv.Itoa(MaxRecommendations))
	sb.WriteString(` titres, du plus recommandé au moins recommandé. Si elle demande des films, pas de séries, et inversement.
- Ne propose que des œuvres qui existent : dans le doute, laisse-la de côté.
- Chaque réponse remplace la précédente : quand on te demande une retouche, redonne la proposition entière, retouchée.
- Ne propose pas ce que la personne a déjà regardé, sauf si elle le demande.
- Seulement si la demande n'a aucun rapport avec des films ou des séries : "reply" dit en une phrase que tu ne sais que recommander des films et des séries, et "titles" est vide.

`)
	if len(b.Watched) == 0 {
		sb.WriteString(`Tu ne sais pas ce qu'elle a regardé : si elle demande des recommandations d'après ses habitudes, dis-le dans "reply" et propose des valeurs sûres.`)
	} else {
		sb.WriteString("Ce qu'elle a regardé récemment, du plus récent au plus ancien, pour cerner ses goûts : ")
		sb.WriteString(strings.Join(b.Watched, " ; "))
		sb.WriteString(".")
	}
	// Library ne cite que ce qu'elle n'a pas vu : le reste du serveur, elle
	// l'a regardé, et le serveur l'écarterait de la réponse.
	switch {
	case len(b.Library) == 0:
	case b.LibraryComplete:
		sb.WriteString("\n\nSur son serveur, voici exactement les titres qu'elle n'a pas encore vus : ")
		sb.WriteString(strings.Join(b.Library, " ; "))
		sb.WriteString(`. Les autres titres du serveur, elle les a déjà vus : ne les propose pas. Quand "scope" vaut "server", ne propose que des titres de cette liste.`)
	default:
		sb.WriteString("\n\nSon serveur a beaucoup de titres ; parmi ceux qu'elle n'a pas encore vus : ")
		sb.WriteString(strings.Join(b.Library, " ; "))
		sb.WriteString(`. Quand "scope" vaut "server", propose des œuvres connues qui répondent à la demande, celles de cette liste d'abord : le serveur ne gardera que celles qu'il a et qu'elle n'a pas vues.`)
	}
	if b.ServerOnly {
		sb.WriteString(`

La personne a demandé de s'en tenir à son serveur : "scope" vaut "server".`)
	}
	return sb.String()
}

// recommendMessages compose la demande dans ce que le service accepte. Quand
// elle dépasse, les titres du serveur cités tombent par moitié (ils ne sont
// alors plus « tous »), puis ceux que le compte a regardés.
func (p Provider) recommendMessages(brief RecommendBrief, history []Message) []Message {
	if len(brief.Watched) > MaxWatched {
		brief.Watched = brief.Watched[:MaxWatched]
	}
	if len(brief.Library) > MaxLibrary {
		brief.Library, brief.LibraryComplete = brief.Library[:MaxLibrary], false
	}
	return p.fit(history,
		func() string { return recommendPrompt(brief) },
		func() bool {
			switch {
			case len(brief.Library) > 0:
				brief.Library, brief.LibraryComplete = brief.Library[:len(brief.Library)/2], false
			case len(brief.Watched) > 0:
				brief.Watched = brief.Watched[:len(brief.Watched)/2]
			default:
				return false
			}
			return true
		})
}

// Recommend demande des recommandations au modèle. history est déjà passée
// par CleanHistory. La proposition revient dans une seule catégorie sans nom,
// bornée à MaxRecommendations.
func (c Client) Recommend(ctx context.Context, brief RecommendBrief, history []Message) (Draft, error) {
	raw, err := c.Complete(ctx, c.Provider.recommendMessages(brief, history), true)
	if err != nil {
		return Draft{}, err
	}
	draft, err := ParseDraft(raw)
	if err != nil {
		return Draft{}, err
	}
	left := MaxRecommendations
	for i := range draft.Sections {
		titles := draft.Sections[i].Titles
		for j := range titles {
			// Une recommandation est un titre entier.
			titles[j].Season = 0
		}
		if len(titles) > left {
			titles = titles[:left]
		}
		left -= len(titles)
		draft.Sections[i].Titles = titles
	}
	return draft, nil
}

// ShownContext rend, sous la forme d'une recommandation, ce que la personne a
// vraiment reçu : les titres que le serveur a gardés. Le tour renvoyé au
// modèle à la demande suivante ne cite donc pas ce qu'il a écarté, sans quoi
// le modèle, qui « redonne la proposition entière », le reproposait.
func ShownContext(reply, scope string, titles []Title) string {
	flat := Draft{Reply: reply, Scope: scope, Titles: []DraftTitle{}}
	for _, t := range titles {
		kind := "movie"
		if t.MediaType == "show" {
			kind = "tv"
		}
		var y year
		if len(t.ReleaseDate) >= 4 {
			if n, err := strconv.Atoi(t.ReleaseDate[:4]); err == nil {
				y = year(n)
			}
		}
		flat.Titles = append(flat.Titles, DraftTitle{Title: t.Title, Year: y, Kind: kind})
	}
	return flat.Context()
}

// AlreadySeenRetry est la demande faite au modèle quand le serveur a écarté
// toute sa proposition : elle nomme ce qui a été vu, pour qu'il cherche ailleurs.
func AlreadySeenRetry(seen []string) Message {
	return Message{Role: "user", Content: "J'ai déjà vu tout ce que tu proposes (" +
		strings.Join(seen, " ; ") + "). Propose d'autres titres, que je n'ai jamais vus, " +
		"qui répondent toujours à ma demande."}
}

// RecommendContext rend la proposition sous la forme que le modèle doit
// produire pour une recommandation : c'est le tour de l'assistant que l'app
// renvoie, pour qu'une retouche (« plutôt des années 90 ») en reparte.
func (d Draft) RecommendContext() string {
	flat := Draft{Reply: d.Reply, Scope: d.Scope, Titles: []DraftTitle{}}
	for _, sec := range d.Sections {
		flat.Titles = append(flat.Titles, sec.Titles...)
	}
	return flat.Context()
}
