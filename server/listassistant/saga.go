package listassistant

import (
	"context"
	"fmt"
	"strconv"
	"strings"
)

// Ce qui entoure une saga (ADR
// 2026-12-30-fytroz-la-saga-dans-la-recherche) : TMDB ne range dans une saga
// que ses films ; les séries, dérivés et documentaires du même univers, c'est
// le modèle qui les nomme.

// MaxSagaTitles borne ce que le modèle ajoute à une saga.
const MaxSagaTitles = 24

// SagaBrief est ce que le modèle sait de la saga. Rien du compte ni du serveur.
type SagaBrief struct {
	Name string
	// Films : ceux de la saga, « Titre (année) », à ne pas redonner.
	Films []string
	// Language : la langue des catégories, en toutes lettres (« français »).
	Language string
}

func sagaPrompt(b SagaBrief) string {
	var sb strings.Builder
	sb.WriteString(`Tu complètes une saga de films. On te donne son nom et ses films ; tu cites les autres œuvres du même univers : séries, films dérivés, préquelles ou suites rangées ailleurs, courts métrages, téléfilms, émissions spéciales, documentaires sur la saga.

Réponds uniquement par un objet JSON, sans texte autour, de cette forme :
{"reply": "...", "sections": [{"name": "...", "titles": [{"title": "...", "year": 2016, "type": "movie"}]}]}

- "reply" : une phrase en `)
	sb.WriteString(b.Language)
	sb.WriteString(`, qui dit ce que tu ajoutes, sans énumérer les titres.
- "sections" : quelques catégories au nom court en `)
	sb.WriteString(b.Language)
	sb.WriteString(` (par exemple les films dérivés, les séries, les documentaires), la plus proche de la saga d'abord. Pas de catégorie vide.
- "title" : le titre original ou anglais de l'œuvre. "year" : l'année de sa première sortie. "type" : "movie" pour un film, "tv" pour une série.
- Au plus `)
	sb.WriteString(strconv.Itoa(MaxSagaTitles))
	sb.WriteString(` titres. Peu de titres sûrs valent mieux que beaucoup : ne propose que des œuvres qui existent, et dans le doute, laisse-la de côté.
- Le même univers, pas le même genre : jamais un film qui ressemble à la saga ou qui partage un acteur.
- Ne redonne pas les films de la saga.
- Si rien d'autre n'existe dans cet univers, "sections" est vide et "reply" le dit.
`)
	return sb.String()
}

// sagaMessages compose la demande dans ce que le service accepte.
func (p Provider) sagaMessages(b SagaBrief) []Message {
	films := make([]string, len(b.Films))
	for i, film := range b.Films {
		films[i] = oneLine(film, 200)
	}
	ask := Message{Role: "user", Content: fmt.Sprintf("La saga : « %s ». Ses films : %s.",
		oneLine(b.Name, maxNameRunes*2), strings.Join(films, " ; "))}
	return p.fit([]Message{ask}, func() string { return sagaPrompt(b) }, func() bool { return false })
}

// CompleteSaga demande au modèle ce qui entoure une saga : des catégories de
// titres entiers, MaxSagaTitles au plus.
func (c Client) CompleteSaga(ctx context.Context, brief SagaBrief) (Draft, error) {
	raw, err := c.Complete(ctx, c.Provider.sagaMessages(brief), true)
	if err != nil {
		return Draft{}, err
	}
	draft, err := ParseDraft(raw)
	if err != nil {
		return Draft{}, err
	}
	draft.wholeTitles(MaxSagaTitles)
	return draft, nil
}

// wholeTitles ne garde que des titres entiers (jamais une saison seule), max
// au plus.
func (d *Draft) wholeTitles(max int) {
	for i := range d.Sections {
		titles := d.Sections[i].Titles
		for j := range titles {
			titles[j].Season = 0
		}
		if len(titles) > max {
			titles = titles[:max]
		}
		max -= len(titles)
		d.Sections[i].Titles = titles
	}
}
