package handlers

import (
	"net/http"
	"strconv"
	"time"

	"project-player/server/calendar"
	"project-player/server/i18n"
	"project-player/server/mediahub"
)

// Pourquoi une demande attend, dit précisément.
//
// Le compagnon rend une raison générale (« Release non disponible au
// téléchargement ») et, quand il la connaît, l'heure de sa prochaine
// recherche ou la date de sortie. Ce que TMDB sait des sorties du titre dit
// le reste : un film encore en salle n'a pas de release parce que sa sortie
// numérique n'a pas eu lieu, une saison parce qu'elle n'a pas commencé. La
// phrase se compose ici, dans la langue de la requête, pour que la carte de
// « Mes demandes », le bandeau et la fiche disent la même.

const (
	// waitingFactsBudget borne l'attente de TMDB : passé ce délai, la raison
	// du compagnon reste telle quelle, et le cache sert le chargement suivant.
	waitingFactsBudget = 1500 * time.Millisecond
	// theatricalRunDays : au-delà, un film sans sortie numérique annoncée
	// n'est plus « en salle », TMDB ne connaît simplement pas la date.
	theatricalRunDays = 90
	dayLayout         = "2006-01-02"
)

// explainsWaiting dit si la raison est de celles qu'on sait préciser : une
// recherche sans résultat ou une sortie à venir. « Pas encore partie au
// téléchargement » et « le gestionnaire ne répond pas » ne tiennent pas aux
// dates du titre : elles restent telles que le compagnon les dit.
func explainsWaiting(w *mediahub.Waiting, awaitingRelease bool) bool {
	return w != nil && (awaitingRelease || w.NextAttemptAt != "" || w.ReleaseDate != "")
}

// explainLotsWaiting précise la raison d'attente des lots qui en ont une, et
// pose sur chaque lot en route le jour de sortie qui compte : celui dont parle
// la raison (la sortie numérique d'un film encore en salle, le début de la
// saison demandée), lu dans le même calendrier. Sans ce calendrier (délai
// passé, pas de clé TMDB), le lot garde la date du compagnon ou des affiches.
func explainLotsWaiting(r *http.Request, lots []mediahub.Lot) {
	var interests []calendar.Interest
	for _, lot := range lots {
		if lot.InFlight() || explainsWaiting(lot.Waiting, lot.AwaitingRelease) {
			interests = append(interests, waitingInterest(lot.MediaType, lot.TMDBID))
		}
	}
	if len(interests) == 0 {
		return
	}
	now := time.Now()
	shows, movies := calendarSchedules(interests, languageOf(r), now, waitingFactsBudget)
	lang := i18n.FromRequest(r)
	for i := range lots {
		lot := &lots[i]
		explains := explainsWaiting(lot.Waiting, lot.AwaitingRelease)
		if !explains && !lot.InFlight() {
			continue
		}
		var expected string
		if lot.Waiting != nil {
			expected = lot.Waiting.ReleaseDate
		}
		cause, day := waitingCause(lang, lot.MediaType, lot.TMDBID, lot.Seasons, expected, shows, movies, now)
		if day != "" && lot.InFlight() {
			lot.ReleaseDate = day
			// Une cause qui rend un jour le nomme toujours dans sa phrase.
			lot.ReleaseInReason = explains
		}
		if explains {
			lot.Waiting = explainedWaiting(lang, lot.Waiting, cause, now)
		}
	}
}

// explainTitleWaiting précise la raison d'attente d'un titre, pour sa fiche.
func explainTitleWaiting(r *http.Request, mediaType string, tmdbID int, w *mediahub.Waiting, awaitingRelease bool) *mediahub.Waiting {
	if !explainsWaiting(w, awaitingRelease) {
		return w
	}
	now := time.Now()
	shows, movies := calendarSchedules([]calendar.Interest{waitingInterest(mediaType, tmdbID)}, languageOf(r), now, waitingFactsBudget)
	lang := i18n.FromRequest(r)
	cause, _ := waitingCause(lang, mediaType, tmdbID, nil, w.ReleaseDate, shows, movies, now)
	return explainedWaiting(lang, w, cause, now)
}

func waitingInterest(mediaType string, tmdbID int) calendar.Interest {
	kind := calendar.KindMovie
	if mediaType == "tv" {
		kind = calendar.KindShow
	}
	return calendar.Interest{Kind: kind, TMDBID: tmdbID}
}

// waitingCause rend la raison d'attente d'un titre et le jour à venir dont
// elle parle (AAAA-MM-JJ, vide quand rien n'est attendu à une date). expected
// est la date que donne le compagnon.
func waitingCause(lang, mediaType string, tmdbID int, seasons []int, expected string, shows map[int]calendar.Show, movies map[int]calendar.Movie, now time.Time) (cause, day string) {
	today := now.Format(dayLayout)
	if mediaType == "tv" {
		if show, ok := shows[tmdbID]; ok {
			if cause, day := showWaitCause(lang, show, seasons, today); cause != "" {
				return cause, day
			}
		}
		return expectedReleaseCause(lang, expected, today)
	}
	return movieWaitCause(lang, movies[tmdbID].Releases, expected, today)
}

// explainedWaiting rend la raison précisée : la cause, puis la prochaine
// recherche du gestionnaire. Sans cause connue, une recherche sans résultat
// le dit simplement ; une sortie à venir sans date garde la phrase du
// compagnon.
func explainedWaiting(lang string, w *mediahub.Waiting, cause string, now time.Time) *mediahub.Waiting {
	next := nextAttemptWords(lang, w.NextAttemptAt, now)
	if cause == "" {
		if next == "" {
			return w
		}
		cause = i18n.T(lang, "Aucune release trouvée pour l'instant.")
	}
	out := *w
	out.Message = cause
	if next != "" {
		out.Message += " " + next
	}
	return &out
}

// movieWaitCause dit, d'après les sorties du film, pourquoi il n'a pas encore
// de release. expected est la date que donne le compagnon quand il attend une
// sortie : elle sert quand TMDB n'annonce rien pour chez soi. Le jour rendu est
// la sortie à venir qui permettra le téléchargement : la vidéo, sinon la salle.
func movieWaitCause(lang string, days calendar.ReleaseDays, expected, today string) (cause, day string) {
	home, kind := days.Home()
	if expected = dayPart(expected); home == "" && expected > today {
		home, kind = expected, ""
	}
	// Les trois phrases d'un canal : sortie à venir après la salle, sortie à
	// venir, sortie passée. Sans canal connu, la date est celle du compagnon.
	afterTheaters := i18n.Key("Au cinéma depuis le {0}, sortie attendue le {1} : aucune release avant.")
	ahead := i18n.Key("Sortie attendue le {0} : aucune release avant.")
	past := i18n.Key("Sortie attendue le {0}, mais aucune release trouvée pour l'instant.")
	switch kind {
	case "digital":
		afterTheaters = i18n.Key("Au cinéma depuis le {0}, sortie numérique le {1} : aucune release avant.")
		ahead = i18n.Key("Sortie numérique le {0} : aucune release avant.")
		past = i18n.Key("Sortie numérique le {0}, mais aucune release trouvée pour l'instant.")
	case "physical":
		afterTheaters = i18n.Key("Au cinéma depuis le {0}, sortie en Blu-ray le {1} : aucune release avant.")
		ahead = i18n.Key("Sortie en Blu-ray le {0} : aucune release avant.")
		past = i18n.Key("Sortie en Blu-ray le {0}, mais aucune release trouvée pour l'instant.")
	}
	theatrical := days.Theatrical
	switch {
	case home != "" && home > today && theatrical != "" && theatrical <= today:
		return i18n.T(lang, afterTheaters, dayWords(lang, theatrical, today), dayWords(lang, home, today)), home
	case home != "" && home > today:
		return i18n.T(lang, ahead, dayWords(lang, home, today)), home
	case home != "":
		return i18n.T(lang, past, dayWords(lang, home, today)), ""
	case theatrical == "":
		return "", ""
	case theatrical > today:
		return i18n.T(lang, "Sortie au cinéma le {0} : aucune release avant.", dayWords(lang, theatrical, today)), theatrical
	case daysBetween(theatrical, today) <= theatricalRunDays:
		return i18n.T(lang, "Au cinéma depuis le {0}, sortie numérique pas encore annoncée : aucune release pour l'instant.",
			dayWords(lang, theatrical, today)), ""
	}
	return i18n.T(lang, "Sorti le {0}, mais aucune release trouvée pour l'instant.", dayWords(lang, theatrical, today)), ""
}

// showWaitCause dit où en est la diffusion des saisons demandées (toutes,
// quand seasons est vide). Vide quand le programme connu ne les couvre pas :
// une saison ancienne, dont le calendrier ne lit pas les épisodes. Le jour
// rendu est le prochain qui fera avancer la demande : le début de la diffusion,
// sinon le prochain épisode.
func showWaitCause(lang string, show calendar.Show, seasons []int, today string) (cause, day string) {
	wanted := map[int]bool{}
	for _, n := range seasons {
		wanted[n] = true
	}
	var first, last, next *calendar.Episode
	season, single := 0, true
	for i := range show.Episodes {
		ep := &show.Episodes[i]
		if ep.Season <= 0 || len(ep.AirDate) != len(dayLayout) || (len(wanted) > 0 && !wanted[ep.Season]) {
			continue
		}
		if season == 0 {
			season = ep.Season
		} else if ep.Season != season {
			single = false
		}
		if first == nil || ep.AirDate < first.AirDate {
			first = ep
		}
		if ep.AirDate <= today && (last == nil || ep.AirDate > last.AirDate) {
			last = ep
		}
		if ep.AirDate > today && (next == nil || ep.AirDate < next.AirDate) {
			next = ep
		}
	}
	switch {
	case first == nil:
		return "", ""
	case last == nil && single:
		return i18n.T(lang, "La saison {0} commence le {1} : aucune release avant.", season, dayWords(lang, first.AirDate, today)), first.AirDate
	case last == nil:
		return i18n.T(lang, "Diffusion à partir du {0} : aucune release avant.", dayWords(lang, first.AirDate, today)), first.AirDate
	case next != nil:
		return i18n.T(lang, "Saison {0} en cours de diffusion, épisode {1} le {2} : aucune release trouvée pour l'instant.",
			next.Season, next.Number, dayWords(lang, next.AirDate, today)), next.AirDate
	case single:
		return i18n.T(lang, "Saison {0} diffusée jusqu'au {1}, mais aucune release trouvée pour l'instant.", season, dayWords(lang, last.AirDate, today)), ""
	}
	return i18n.T(lang, "Diffusée jusqu'au {0}, mais aucune release trouvée pour l'instant.", dayWords(lang, last.AirDate, today)), ""
}

// expectedReleaseCause dit la sortie que le compagnon attend, quand il en
// donne la date et que rien d'autre n'est connu.
func expectedReleaseCause(lang, expected, today string) (cause, day string) {
	if expected = dayPart(expected); expected <= today {
		return "", ""
	}
	return i18n.T(lang, "Sortie attendue le {0} : aucune release avant.", dayWords(lang, expected, today)), expected
}

// nextAttemptWords dit dans combien de temps le gestionnaire cherchera de
// nouveau. Vide sans heure lisible.
func nextAttemptWords(lang, nextAttemptAt string, now time.Time) string {
	at, err := time.Parse(time.RFC3339, nextAttemptAt)
	if err != nil {
		return ""
	}
	wait := at.Sub(now)
	switch {
	case wait < time.Minute:
		return i18n.T(lang, "Nouvelle recherche imminente.")
	case wait < time.Hour:
		return i18n.T(lang, "Prochaine recherche dans {0} min.", int(wait.Minutes()))
	case wait < 48*time.Hour:
		return i18n.T(lang, "Prochaine recherche dans {0} h.", int(wait.Hours()))
	}
	return i18n.T(lang, "Prochaine recherche dans {0} j.", int(wait.Hours()/24))
}

var (
	frenchMonths  = [...]string{"janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"}
	englishMonths = [...]string{"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"}
)

// dayWords écrit un jour AAAA-MM-JJ comme on le dit : « 20 janvier », avec
// l'année quand ce n'est pas celle en cours. Un jour illisible reste tel quel.
func dayWords(lang, day, today string) string {
	date, err := time.Parse(dayLayout, dayPart(day))
	if err != nil {
		return day
	}
	sameYear := len(today) >= 4 && today[:4] == day[:4]
	if lang == "en" {
		text := englishMonths[date.Month()-1] + " " + strconv.Itoa(date.Day())
		if !sameYear {
			text += ", " + strconv.Itoa(date.Year())
		}
		return text
	}
	text := strconv.Itoa(date.Day())
	if date.Day() == 1 {
		text += "er"
	}
	text += " " + frenchMonths[date.Month()-1]
	if !sameYear {
		text += " " + strconv.Itoa(date.Year())
	}
	return text
}

// dayPart garde le jour d'une date ISO, avec ou sans heure.
func dayPart(raw string) string {
	if len(raw) < len(dayLayout) {
		return ""
	}
	return raw[:len(dayLayout)]
}

func daysBetween(from, to string) int {
	a, errA := time.Parse(dayLayout, from)
	b, errB := time.Parse(dayLayout, to)
	if errA != nil || errB != nil {
		return 0
	}
	return int(b.Sub(a).Hours() / 24)
}
