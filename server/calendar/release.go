package calendar

import "strings"

// Release est une date de sortie de film telle que TMDB la liste par pays
// (/movie/:id/release_dates). Type suit TMDB : 2 et 3 en salle, 4 en
// numérique, 5 en physique.
type Release struct {
	Country string
	Type    int
	Date    string // AAAA-MM-JJ ou horodatage ISO
}

// releasePreference : ce qui permet de voir le film chez soi passe d'abord,
// puisque c'est ce que le serveur pourra récupérer. La salle ne sert que
// quand rien d'autre n'est annoncé.
var releasePreference = []struct {
	tmdbType int
	name     string
}{
	{4, "digital"},
	{5, "physical"},
	{3, "theatrical"},
	{2, "theatrical"},
}

// PickRelease choisit la sortie à afficher : celle du pays du compte, sinon
// celle des États-Unis (TMDB y est le plus complet), sinon la date générale
// du film comptée comme sortie en salle. Rend ("", "") sans aucune date.
func PickRelease(releases []Release, country, fallbackDate string) (date, kind string) {
	for _, c := range []string{strings.ToUpper(country), "US"} {
		if c == "" {
			continue
		}
		for _, pref := range releasePreference {
			best := ""
			for _, r := range releases {
				if !strings.EqualFold(r.Country, c) || r.Type != pref.tmdbType {
					continue
				}
				day := dayOf(r.Date)
				if day != "" && (best == "" || day < best) {
					best = day
				}
			}
			if best != "" {
				return best, pref.name
			}
		}
	}
	if day := dayOf(fallbackDate); day != "" {
		return day, "theatrical"
	}
	return "", ""
}

// ReleaseDays est la première sortie d'un film par canal, en AAAA-MM-JJ. Un
// canal vide : TMDB ne l'annonce pas.
type ReleaseDays struct {
	Theatrical string
	Digital    string
	Physical   string
}

// Home est la première sortie qui permet de voir le film chez soi, et son
// canal (« digital » ou « physical »). Vide quand aucune n'est annoncée.
func (d ReleaseDays) Home() (date, kind string) {
	switch {
	case d.Digital != "" && (d.Physical == "" || d.Digital <= d.Physical):
		return d.Digital, "digital"
	case d.Physical != "":
		return d.Physical, "physical"
	}
	return "", ""
}

// PickReleaseDays retient, canal par canal, la sortie du pays du compte,
// sinon celle des États-Unis : la même règle que PickRelease, sans choisir
// entre les canaux. La date générale du film compte comme sortie en salle
// quand aucune n'est listée.
func PickReleaseDays(releases []Release, country, fallbackDate string) ReleaseDays {
	earliest := func(types ...int) string {
		for _, c := range []string{strings.ToUpper(country), "US"} {
			if c == "" {
				continue
			}
			best := ""
			for _, r := range releases {
				if !strings.EqualFold(r.Country, c) {
					continue
				}
				for _, t := range types {
					if r.Type != t {
						continue
					}
					if day := dayOf(r.Date); day != "" && (best == "" || day < best) {
						best = day
					}
				}
			}
			if best != "" {
				return best
			}
		}
		return ""
	}
	days := ReleaseDays{Theatrical: earliest(3, 2), Digital: earliest(4), Physical: earliest(5)}
	if days.Theatrical == "" {
		days.Theatrical = dayOf(fallbackDate)
	}
	return days
}

func dayOf(raw string) string {
	if len(raw) < len("2006-01-02") {
		return ""
	}
	return raw[:len("2006-01-02")]
}
