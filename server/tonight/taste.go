package tonight

import (
	"math"
	"slices"
	"sort"
)

// Le choix se fait en deux temps. D'abord le profil : ce que tout l'historique
// dit de chaque genre, personne, sujet. Puis, pour les mieux placés, le titre vu
// qui leur ressemble le plus : aimer la science-fiction en général classe un
// film, avoir adoré celui du même réalisateur le fait passer devant.

const (
	// finalists sont comparés un à un à l'historique ; au-delà, le profil a déjà
	// tranché.
	finalists = 60
	// Le tirage reste entre les tout meilleurs, à peu près ex aequo : l'idée
	// doit être celle qui a le plus de chances de plaire.
	drawFrom = 4
	drawGap  = 0.05
	// likeEnough : en dessous, « parce que vous avez regardé » serait un
	// prétexte, pas une raison. C'est la moitié des genres en commun.
	likeEnough = 0.2
)

// Ce que pèse chaque ressemblance entre deux titres, de 0 à 1 chacune.
const (
	byGenres     = 0.40
	byKeywords   = 0.25
	bySaga       = 0.25
	byMakers     = 0.20
	byCast       = 0.15
	byLanguage   = 0.05
	byDecade     = 0.05
	byRating     = 0.30
	byOwnList    = 0.15
	byNearest    = 0.60
	fullKeywords = 4.0
	fullCast     = 2.0
)

// profile est le goût du compte : pour chaque trait, le poids des titres vus qui
// l'ont.
type profile struct {
	total     float64
	genres    map[int]float64
	keywords  map[int]float64
	makers    map[int]float64
	cast      map[int]float64
	sagas     map[int]float64
	languages map[string]float64
	decades   map[int]float64
}

func profileOf[T any](titles []T, read func(T) (title, float64)) profile {
	p := profile{
		genres: map[int]float64{}, keywords: map[int]float64{}, makers: map[int]float64{}, cast: map[int]float64{},
		sagas: map[int]float64{}, languages: map[string]float64{}, decades: map[int]float64{},
	}
	for _, one := range titles {
		t, weight := read(one)
		p.total += math.Max(weight, 0)
		for ids, into := range map[*[]int]map[int]float64{&t.genres: p.genres, &t.Keywords: p.keywords, &t.Makers: p.makers, &t.Cast: p.cast} {
			for _, id := range *ids {
				into[id] += weight
			}
		}
		if t.Collection > 0 {
			p.sagas[t.Collection] += weight
		}
		if t.Language != "" {
			p.languages[t.Language] += weight
		}
		if t.decade > 0 {
			p.decades[t.decade] += weight
		}
	}
	return p
}

// lean est l'écart entre la part d'un trait chez la personne et sa part sur le
// serveur, de -1 à 1. Un drame de plus ne dit rien là où la moitié du catalogue
// en est ; un western sur deux, si.
func lean[K comparable](of K, taste, library map[K]float64, tasteTotal, libraryTotal float64) float64 {
	if tasteTotal == 0 || libraryTotal == 0 {
		return 0
	}
	return clamp(taste[of]/tasteTotal, -1, 1) - library[of]/libraryTotal
}

// affinity compare un titre à tout l'historique, par le profil.
func (p profile) affinity(t title, library profile) float64 {
	if p.total == 0 {
		return 0
	}
	score := 0.0
	for _, genre := range t.genres {
		score += byGenres * lean(genre, p.genres, library.genres, p.total, library.total) / float64(len(t.genres))
	}
	subjects := 0.0
	for _, keyword := range t.Keywords {
		// « Tiré d'un roman » est partout : un sujet courant ne dit rien.
		rare := math.Max(0, 1-10*library.keywords[keyword]/math.Max(library.total, 20))
		subjects += clamp(p.keywords[keyword]/4, -1, 1) * rare
	}
	score += byKeywords * clamp(subjects/3, -1, 1)
	best := 0.0
	for _, maker := range t.Makers {
		best = math.Max(best, clamp(p.makers[maker]/2, -1, 1))
	}
	score += byMakers * best
	faces := 0.0
	for _, actor := range t.Cast {
		faces += clamp(p.cast[actor]/3, -1, 1)
	}
	score += byCast * clamp(faces, -1, 1)
	score += bySaga * clamp(p.sagas[t.Collection], -1, 1)
	if t.Language != "" {
		score += byLanguage * lean(t.Language, p.languages, library.languages, p.total, library.total)
	}
	if t.decade > 0 {
		score += byDecade * lean(t.decade, p.decades, library.decades, p.total, library.total)
	}
	return score
}

// likeness est la ressemblance de deux titres. Ni la langue ni l'époque n'y
// entrent : elles ne feraient pas une raison.
func likeness(a, b title) float64 {
	score := 0.0
	if shared := common(a.genres, b.genres); shared > 0 {
		score += byGenres * float64(shared) / float64(len(a.genres)+len(b.genres)-shared)
	}
	score += byKeywords * math.Min(1, float64(common(a.Keywords, b.Keywords))/fullKeywords)
	score += byCast * math.Min(1, float64(common(a.Cast, b.Cast))/fullCast)
	if common(a.Makers, b.Makers) > 0 {
		score += byMakers
	}
	if a.Collection > 0 && a.Collection == b.Collection {
		score += bySaga
	}
	return score
}

func common(a, b []int) int {
	shared := 0
	for _, id := range a {
		if slices.Contains(b, id) {
			shared++
		}
	}
	return shared
}

// quality est l'avis du public, ramené vers la moyenne tant qu'il y a peu de
// votes : un 10 donné par trois personnes n'en est pas un.
func quality(c candidate) float64 {
	const usual, doubt = 6.5, 200
	mean := (c.rating*float64(c.votes) + usual*doubt) / float64(c.votes+doubt)
	return clamp((mean-usual)/3, -1, 1)
}

// choose rend l'idée qui a le plus de chances de plaire. candidates n'est pas
// vide. Sans historique, l'avis du public et les listes du compte décident.
func choose(candidates []candidate, history []seen) Idea {
	type scored struct {
		candidate
		score   float64
		because int
	}
	candidates = nextOfSagas(candidates)
	taste := profileOf(history, func(s seen) (title, float64) { return s.title, s.weight })
	library := profileOf(candidates, func(c candidate) (title, float64) { return c.title, 1 })
	ranked := make([]scored, len(candidates))
	for i, c := range candidates {
		ranked[i] = scored{candidate: c, score: taste.affinity(c.title, library) + byRating*quality(c)}
		if c.listed {
			ranked[i].score += byOwnList
		}
	}
	// À score égal (aucun goût, mêmes genres), l'ordre de la base ferait
	// toujours sortir les derniers fichiers ajoutés.
	for i := len(ranked) - 1; i > 0; i-- {
		j := draw(i + 1)
		ranked[i], ranked[j] = ranked[j], ranked[i]
	}
	rank := func() {
		sort.SliceStable(ranked, func(i, j int) bool { return ranked[i].score > ranked[j].score })
	}
	rank()
	ranked = ranked[:min(finalists, len(ranked))]
	for i := range ranked {
		best := 0.0
		for _, one := range history {
			like := likeness(ranked[i].title, one.title)
			if near := like * one.weight; near > best {
				best = near
				ranked[i].because = 0
				if like >= likeEnough {
					ranked[i].because = one.id
				}
			}
		}
		ranked[i].score += byNearest * best
	}
	rank()
	pool := 1
	for pool < min(drawFrom, len(ranked)) && ranked[pool].score >= ranked[0].score-drawGap {
		pool++
	}
	chosen := ranked[draw(pool)]
	return Idea{MediaID: chosen.id, BecauseID: chosen.because}
}

// nextOfSagas ne garde d'une saga que le premier film pas encore vu : proposer le
// troisième à qui n'a pas vu le deuxième lui gâcherait les deux.
func nextOfSagas(candidates []candidate) []candidate {
	next := map[int]candidate{}
	for _, c := range candidates {
		if known, ok := next[c.Collection]; !ok || c.date < known.date {
			next[c.Collection] = c
		}
	}
	return slices.DeleteFunc(slices.Clone(candidates), func(c candidate) bool {
		return c.Collection > 0 && c.date != "" && next[c.Collection].date != "" && next[c.Collection].id != c.id
	})
}

func clamp(v, low, high float64) float64 { return math.Max(low, math.Min(high, v)) }
