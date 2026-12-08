package episodeorder

import "strings"

// Le rangement des fichiers dit l'ordre que la bibliothèque suit (ADR
// 2026-12-08-tsuky-la-bibliotheque-suit-le-rangement-des-fichiers). Des
// fichiers Blue Box S02E01 à S02E09 n'existent pas dans la diffusion TMDB, qui
// n'a qu'une saison de 37 épisodes ; ils existent dans le groupe « Seasons »
// (25 + 12). La bibliothèque n'a pas à demander ce découpage à MediaHub : ses
// fichiers le disent.

// Aired est la diffusion TMDB d'une série : le nombre d'épisodes de chaque
// saison régulière.
type Aired map[int]int

// Has dit si un épisode existe dans la diffusion.
func (a Aired) Has(season, episode int) bool {
	return season > 0 && episode > 0 && episode <= a[season]
}

// GroupSummary est un groupe d'épisodes tel que TMDB le liste
// (GET /tv/{id}/episode_groups). Types TMDB : 4 Digital (les plateformes),
// 6 Production.
type GroupSummary struct {
	ID   string
	Name string
	Type int
}

// maxGroups : comme sorraa et MediaHub, seuls les 12 premiers groupes
// listés comptent.
const maxGroups = 12

const (
	typeDigital    = 4
	typeProduction = 6
)

// CandidateGroups range les groupes dans l'ordre où les essayer : ceux nommés
// « Seasons » (ou « Saisons »), puis Digital, puis Production, puis les
// autres. C'est la préférence de MediaHub (lib/episode-order/rule.ts) : entre
// deux groupes que les fichiers permettent, la bibliothèque prend celui que
// MediaHub aurait choisi.
func CandidateGroups(listed []GroupSummary) []GroupSummary {
	if len(listed) > maxGroups {
		listed = listed[:maxGroups]
	}
	var picked []GroupSummary
	seen := map[string]bool{}
	add := func(keep func(GroupSummary) bool) {
		for _, g := range listed {
			if g.ID != "" && !seen[g.ID] && keep(g) {
				seen[g.ID] = true
				picked = append(picked, g)
			}
		}
	}
	add(func(g GroupSummary) bool {
		name := strings.ToLower(strings.TrimSpace(g.Name))
		return name == "seasons" || name == "saisons"
	})
	add(func(g GroupSummary) bool { return g.Type == typeDigital })
	add(func(g GroupSummary) bool { return g.Type == typeProduction })
	add(func(GroupSummary) bool { return true })
	return picked
}

// Resolved compte les fichiers qu'un ordre relie à un épisode de la
// diffusion. Un fichier que l'ordre ne relie à rien n'a ni titre ni fiche.
func Resolved(files [][2]int, aired Aired, order Mapping) int {
	n := 0
	for _, f := range files {
		if aired.Has(order.Aired(f[0], f[1])) {
			n++
		}
	}
	return n
}

// BestOrder choisit l'ordre qui relie le plus de fichiers à la diffusion,
// parmi l'ordre actuel, la diffusion et les groupes (dans l'ordre de
// CandidateGroups). À égalité, le premier de cette liste l'emporte : l'ordre
// actuel ne change que si un autre relie strictement plus de fichiers. Des
// fichiers de la seule saison 1 de Blue Box vont aussi bien à la diffusion
// qu'au groupe : rien ne change alors, et le découpage choisi ailleurs reste.
// changed dit si l'ordre retenu n'est pas l'actuel.
func BestOrder(files [][2]int, aired Aired, current Mapping, groups []Mapping) (best Mapping, changed bool) {
	best = current
	bestCount := Resolved(files, aired, current)
	options := append([]Mapping{{}}, groups...)
	for _, option := range options {
		if option.GroupID == current.GroupID {
			continue
		}
		if n := Resolved(files, aired, option); n > bestCount {
			best, bestCount, changed = option, n, true
		}
	}
	return best, changed
}
