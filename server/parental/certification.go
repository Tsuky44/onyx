package parental

import (
	"strconv"
	"strings"
)

// Certification est la classification qu'un pays donne à un titre, telle que
// TMDB l'écrit : « 12 » en France, « PG-13 » aux États-Unis.
type Certification struct {
	Country string // ISO 3166-1, en majuscules
	Rating  string
}

// adultAge est l'âge d'un titre que TMDB marque « adulte ».
const adultAge = 18

// referenceRatings traduit en âge les classifications des quatre pays que TMDB
// renseigne le mieux. Un sigle absent de la table (NR, une ancienne
// classification) ne dit rien : il ne vaut pas « tous publics ».
//
// PG vaut 6 : c'est « accord parental souhaité », et poser un âge sur un
// profil est cet accord. Les films que PG laisse passer à tort sont repris par
// l'un des trois autres pays, puisque le plus strict l'emporte.
var referenceRatings = map[string]map[string]int{
	"FR": {"U": 0, "TP": 0, "10": 10, "12": 12, "16": 16, "18": 18},
	"DE": {"0": 0, "6": 6, "12": 12, "16": 16, "18": 18},
	"GB": {"U": 0, "PG": 6, "12": 12, "12A": 12, "15": 15, "18": 18, "R18": 18},
	"US": {
		"G": 0, "PG": 6, "PG-13": 12, "R": 16, "NC-17": 18,
		"TV-Y": 0, "TV-G": 0, "TV-Y7": 7, "TV-PG": 10, "TV-14": 14, "TV-MA": 17,
	},
}

// MinAge rend l'âge à partir duquel un titre se regarde : le plus strict des
// quatre pays de référence. La France seule ne suffit pas, elle classe « tous
// publics » des films que l'Allemagne réserve aux 16 ans. Sans aucun d'eux, le
// plus strict des autres pays qui classent par un nombre. ok est faux quand
// rien ne permet de le dire.
func MinAge(certifications []Certification, adult bool) (age int, ok bool) {
	if adult {
		return adultAge, true
	}
	strictest := func(read func(Certification) (int, bool)) (int, bool) {
		best, found := 0, false
		for _, c := range certifications {
			if years, known := read(c); known {
				best, found = max(best, years), true
			}
		}
		return best, found
	}
	if age, ok = strictest(referenceAge); ok {
		return age, true
	}
	return strictest(numericAge)
}

func referenceAge(c Certification) (int, bool) {
	years, ok := referenceRatings[c.Country][normalizeRating(c.Rating)]
	return years, ok
}

// numericAge lit « 12 », « 12+ » ou « R15+ » : le nombre est l'âge partout où
// il y en a un. Les lettres seules (« A » vaut adulte en Inde, tous publics
// ailleurs) ne se devinent pas.
func numericAge(c Certification) (int, bool) {
	if _, reference := referenceRatings[c.Country]; reference {
		return 0, false
	}
	digits := strings.TrimFunc(normalizeRating(c.Rating), func(r rune) bool { return r < '0' || r > '9' })
	years, err := strconv.Atoi(digits)
	if err != nil || years > 21 {
		return 0, false
	}
	return years, true
}

func normalizeRating(rating string) string {
	return strings.ToUpper(strings.TrimSpace(rating))
}
