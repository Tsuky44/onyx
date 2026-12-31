package notify

import (
	"slices"
	"strconv"
	"strings"
	"time"
)

// La notification d'une demande : une seule, qui change à chaque étape.

// Title est un film ou une série dont on parle.
type Title struct {
	Name string
	// MediaType : "movie" ou "tv", comme les demandes.
	MediaType    string
	TMDBID       int
	PosterPath   *string
	BackdropPath *string
	Seasons      []int
	// Requester : le compte qui a demandé, quand un autre suit sa demande.
	Requester string
}

// Thread est le fil d'une demande de ce titre.
func (t Title) Thread() string { return requestThread + t.MediaType + ":" + strconv.Itoa(t.TMDBID) }

// requestThread commence le fil de chaque demande.
const requestThread = "request:"

// what dit ce qui est demandé : « Film », ou les saisons.
func (t Title) what() Text {
	switch {
	case t.MediaType == "movie":
		return Say("Film")
	case len(t.Seasons) == 0:
		return Say("Série")
	case len(t.Seasons) == 1:
		return Say("Saison {0}", t.Seasons[0])
	}
	numbers := make([]string, len(t.Seasons))
	for i, season := range t.Seasons {
		numbers[i] = strconv.Itoa(season)
	}
	return Say("Saisons {0}", strings.Join(numbers, ", "))
}

// Named est le titre suivi de ce qui en est demandé.
func (t Title) Named() Text { return Join(" · ", Raw(t.Name), t.what()) }

func (t Title) notice(kind Kind, thread, route string) Notice {
	return Notice{Kind: kind, Thread: thread, Route: route, MediaType: t.MediaType, MediaTitle: t.Name, TMDBID: t.TMDBID, PosterPath: t.PosterPath, BackdropPath: t.BackdropPath}
}

// RequestDetail est ce que le compagnon dit d'une demande. Tout est facultatif :
// un champ vide ne s'affiche pas.
type RequestDetail struct {
	// Reason : le motif d'un refus, d'une attente ou d'un échec.
	Reason   Text
	Progress int
	// Import est l'avancement du rangement, de 0 à 100 ; nil quand rien ne le dit.
	Import   *int
	Size     int64
	SizeLeft int64
	// Speed, en octets par seconde.
	Speed int64
	// ETA : quand tout sera là. StageEnd : la fin de l'étape en cours.
	ETA, StageEnd *time.Time
	Release       string
	// NextTry est l'heure de la prochaine recherche.
	NextTry *time.Time
}

const (
	stepSent = iota
	stepApproved
	stepFound
	stepDownloaded
	stepReady
	stepCount
)

// reached dit, pour une sorte, la dernière étape franchie, et comment va la
// suivante.
func reached(kind Kind) (last int, next StepState) {
	switch kind {
	case RequestSent:
		return stepSent, StepCurrent
	case RequestDeclined:
		return stepSent, StepFailed
	case RequestApproved, RequestWaiting, RequestNotFound:
		return stepApproved, StepCurrent
	case RequestFound, RequestProgress, RequestStalled:
		return stepFound, StepCurrent
	case RequestFailed:
		return stepFound, StepFailed
	case RequestImporting, RequestPartial:
		return stepDownloaded, StepCurrent
	default:
		return stepReady, StepDone
	}
}

func journey(kind Kind, before []Step, now time.Time) []Step {
	names := [stepCount]Text{
		Say("Demandée"), Say("Acceptée"), Say("Trouvée"), Say("Téléchargée"), Say("Prête"),
	}
	last, next := reached(kind)
	steps := make([]Step, stepCount)
	for i := range steps {
		steps[i] = Step{Name: names[i], State: StepTodo}
		switch {
		case i <= last:
			steps[i].State = StepDone
			// L'heure notée la première fois : une étape ne se refranchit pas.
			// Celle d'une étape que personne n'a vue passer reste vide.
			if i < len(before) && before[i].At != nil {
				steps[i].At = before[i].At
			} else if i == last {
				steps[i].At = &now
			}
		case i == last+1:
			steps[i].State = next
		}
	}
	// Une demande refusée s'arrête là : les étapes suivantes n'auront pas lieu.
	if kind == RequestDeclined {
		steps = steps[:stepApproved+1]
		steps[stepApproved].Name, steps[stepApproved].At = Say("Refusée"), &now
	}
	return steps
}

// Request compose la notification d'une demande. before : les étapes déjà
// notées dans la notification qu'elle remplace.
func Request(kind Kind, title Title, detail RequestDetail, before []Step, now time.Time) Notice {
	n := title.notice(kind, title.Thread(), RouteTitle)
	n.Body = title.Named()
	n.Steps, n.Requester = journey(kind, before, now), title.Requester
	if title.Requester != "" {
		n.Facts = append(n.Facts, Fact{Say("Demandée par"), Raw(title.Requester)})
		// « Nouvelle demande » vient de sonner, et c'est un administrateur qui accepte.
		n.Unsaid = kind == RequestApproved
	}
	if quality := qualityOf(detail.Release); quality != "" {
		n.Facts = append(n.Facts, Fact{Say("Qualité"), Raw(quality)})
	}
	open := Action{ActionOpen, Say("Voir la fiche")}
	switch kind {
	case RequestSent:
		n.Title = Say("Votre demande est envoyée")
		n.Actions = []Action{open}
	case RequestApproved:
		n.Title = Say("Votre demande est acceptée")
		n.Actions = []Action{open}
	case RequestDeclined:
		n.Title = Say("Votre demande est refusée")
		n.Body = Join("\n", title.Named(), detail.Reason)
	case RequestWaiting, RequestNotFound:
		n.Title = Say("Pas encore sorti")
		if kind == RequestNotFound {
			n.Title = Say("Aucune version trouvée pour l’instant")
		}
		n.Body = Join("\n", title.Named(), detail.Reason)
		if detail.NextTry != nil {
			n.Facts = append(n.Facts, Fact{Say("Prochaine recherche"), Clock(*detail.NextTry)})
		}
		n.Actions = []Action{open}
	case RequestFound:
		n.Title = Say("Une version est trouvée")
	case RequestProgress, RequestStalled:
		progress := min(max(detail.Progress, 0), 100)
		n.Progress = &progress
		n.Title = Say("Téléchargement en cours")
		if kind == RequestStalled {
			n.Title = Say("Le téléchargement est bloqué")
			n.Body = Join("\n", title.Named(), detail.Reason)
		} else if detail.ETA != nil {
			n.Body = Join("\n", title.Named(), Say("Prêt vers {0}", Clock(*detail.ETA)))
		}
		if detail.Size > 0 {
			n.Facts = append(n.Facts, Fact{Say("Reçu"), Say("{0} sur {1}", Size(max(0, detail.Size-detail.SizeLeft)), Size(detail.Size))})
		}
		if detail.Speed > 0 && kind == RequestProgress {
			n.Facts = append(n.Facts, Fact{Say("Vitesse"), Say("{0}/s", Size(detail.Speed))})
		}
		n.Actions = []Action{open}
	case RequestFailed:
		n.Title = Say("Votre demande a échoué")
		n.Body = Join("\n", title.Named(), detail.Reason)
		n.Actions = []Action{open}
	case RequestImporting:
		n.Title = Say("Dernière étape : rangement dans la bibliothèque")
		n.Progress = detail.Import
		if detail.ETA != nil {
			n.Body = Join("\n", title.Named(), Say("Prêt vers {0}", Clock(*detail.ETA)))
		}
		if detail.Size > 0 {
			n.Facts = append(n.Facts, Fact{Say("Rangé"), Say("{0} sur {1}", Size(max(0, detail.Size-detail.SizeLeft)), Size(detail.Size))})
		}
		if detail.Speed > 0 {
			n.Facts = append(n.Facts, Fact{Say("Vitesse"), Say("{0}/s", Size(detail.Speed))})
		}
	case RequestPartial:
		n.Title = Say("Une partie est déjà disponible")
		n.Actions = []Action{{ActionWatch, Say("Regarder")}, open}
	default:
		n.Title = Say("Votre demande est disponible")
		if first := n.Steps[stepSent].At; first != nil && now.Sub(*first) >= time.Minute {
			n.Facts = append(n.Facts, Fact{Say("Temps total"), duration(now.Sub(*first))})
		}
		n.Actions = []Action{{ActionWatch, Say("Regarder")}, open}
	}
	if theirs, ok := othersTitles[kind]; ok && title.Requester != "" {
		n.Title = theirs
	}
	return n
}

// othersTitles : ce qui se dirait « votre demande », pour qui suit celle d'un
// autre.
var othersTitles = map[Kind]Text{
	RequestSent:     Say("Demande envoyée"),
	RequestApproved: Say("Demande acceptée"),
	RequestDeclined: Say("Demande refusée"),
	RequestFailed:   Say("Une demande a échoué"),
	RequestReady:    Say("Demande disponible"),
}

// duration écrit une durée : « 2 h 05 », « 12 min », « 3 jours ».
func duration(d time.Duration) Text {
	switch {
	case d >= 48*time.Hour:
		return Say("{0} jours", int(d.Hours()/24))
	case d >= time.Hour:
		return Say("{0} h {1}", int(d.Hours()), twoDigits(int(d.Minutes())%60))
	}
	return Say("{0} min", max(1, int(d.Minutes())))
}

func twoDigits(n int) string {
	if n < 10 {
		return "0" + strconv.Itoa(n)
	}
	return strconv.Itoa(n)
}

// qualityOf lit la définition dans le nom d'une version.
func qualityOf(release string) string {
	words := strings.FieldsFunc(strings.ToLower(release), func(r rune) bool { return r == '.' || r == ' ' || r == '-' || r == '_' })
	for _, known := range []struct{ word, quality string }{
		{"2160p", "4K"}, {"1080p", "1080p"}, {"720p", "720p"}, {"480p", "480p"},
	} {
		if slices.Contains(words, known.word) {
			return known.quality
		}
	}
	return ""
}

// ForAdmin annonce la demande d'un autre compte. pending : elle attend une
// décision, que les boutons permettent de prendre.
func ForAdmin(requester string, title Title, feedID int, requestIDs []int, pending bool) Notice {
	n := title.notice(NewRequest, "admin-request:"+strconv.Itoa(feedID), RouteAllRequests)
	n.FeedID, n.RequestIDs, n.Requester = feedID, requestIDs, requester
	n.Title = Say("Nouvelle demande de {0}", requester)
	n.Body = title.Named()
	if pending {
		n.Actions = []Action{{ActionApprove, Say("Accepter")}, {ActionDecline, Say("Refuser")}}
	}
	return n
}

// Unfound dit si cette étape attend une version : pas encore sorti, ou rien trouvé.
func Unfound(kind Kind) bool { return kind == RequestWaiting || kind == RequestNotFound }

// SearchesAgain dit si l'étape kind n'est que la recherche qui recommence. Le
// compagnon rend alors la demande « acceptée », le temps de chercher.
func (n Notice) SearchesAgain(kind Kind) bool { return Unfound(n.Kind) && kind == RequestApproved }

// Ended dit si plus rien n'arrivera à cette demande.
func Ended(kind Kind) bool { return kind == RequestDeclined || kind == RequestReady }

// Found dit si l'étape « Trouvée » a déjà été notée.
func (n Notice) Found() bool { return len(n.Steps) > stepFound && n.Steps[stepFound].State == StepDone }
