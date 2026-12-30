package notify

import (
	"strings"
	"time"
)

// SampleTitles sont les titres dont parlent les exemples.
type SampleTitles struct{ Film, OtherFilm, Show Title }

// InventedTitles servent à une bibliothèque encore vide. Ils n'ont pas d'affiche.
func InventedTitles() SampleTitles {
	return SampleTitles{
		Film:      Title{Name: "Les Marées noires", MediaType: "movie"},
		OtherFilm: Title{Name: "Le Dernier Phare", MediaType: "movie"},
		Show:      Title{Name: "Station Borée", MediaType: "tv"},
	}
}

// Sample est un exemple de cette sorte, pour l'aperçu des réglages et « M'envoyer
// cet exemple ». Rend faux pour une sorte inconnue.
func Sample(kind Kind, titles SampleTitles, now time.Time) (Notice, bool) {
	if _, ok := Find(kind); !ok {
		return Notice{}, false
	}
	ago := func(minutes int) *time.Time { at := now.Add(-time.Duration(minutes) * time.Minute); return &at }
	in := func(minutes int) *time.Time { at := now.Add(time.Duration(minutes) * time.Minute); return &at }
	film, other, show := titles.Film, titles.OtherFilm, titles.Show
	show.Seasons = []int{2}
	before := []Step{{At: ago(126)}, {At: ago(121)}, {At: ago(48)}, {At: ago(4)}}
	const gigabyte = 1 << 30
	detail := RequestDetail{Release: strings.ReplaceAll(film.Name, " ", ".") + ".2160p"}
	var n Notice
	switch kind {
	case RequestSent:
		n = Request(kind, film, RequestDetail{}, nil, now)
	case RequestDeclined:
		detail = RequestDetail{Reason: Say("Déjà disponible en version longue.")}
		n = Request(kind, film, detail, before[:1], now)
	case RequestWaiting:
		n = Request(kind, film, RequestDetail{NextTry: in(180)}, before[:2], now)
	case RequestNotFound:
		n = Request(kind, film, RequestDetail{NextTry: in(60)}, before[:2], now)
	case RequestApproved:
		n = Request(kind, film, RequestDetail{}, before[:1], now)
	case RequestFound:
		n = Request(kind, film, detail, before[:2], now)
	case RequestProgress:
		detail.Progress, detail.Size, detail.SizeLeft = 64, 142*gigabyte/10, 51*gigabyte/10
		detail.Speed, detail.ETA = 94<<20/10, in(9)
		n = Request(kind, film, detail, before[:3], now)
	case RequestStalled:
		detail.Progress, detail.Size, detail.SizeLeft = 38, 142*gigabyte/10, 88*gigabyte/10
		n = Request(kind, film, detail, before[:3], now)
	case RequestFailed:
		n = Request(kind, film, RequestDetail{}, before[:3], now)
	case RequestImporting:
		copied := 52
		detail.Import, detail.Size, detail.SizeLeft = &copied, 142*gigabyte/10, 68*gigabyte/10
		detail.ETA = in(3)
		n = Request(kind, film, detail, before[:3], now)
	case RequestPartial:
		n = Request(kind, show, RequestDetail{}, before, now)
	case RequestReady:
		n = Request(kind, film, detail, before, now)
	case NewEpisode:
		n = Episodes(show, 0, 2, 5, 1, "Le phare")
	case ListArrival:
		n = Arrival(film, "", true)
	case ListChanged:
		n = Additions("Camille", 0, "Soirées d’hiver", []string{film.Name}, &film)
	case WeeklyAdditions:
		n = Week(4, 2, []string{film.Name, show.Name, other.Name}, film.PosterPath, now)
	case TonightIdea:
		n = Tonight(film, Raw(film.Name), Raw(other.Name), now)
	case PartyInvite:
		n = Invite("Camille", "exemple")
	case ShareOpened:
		n = LinkOpened(0, film.Name, 3)
	case RetroReady:
		n = Retro(now.Year())
	case NewLogin:
		n = Login("exemple", "iPhone de Camille", "Onyx iOS", "192.168.1.24", now)
	case PasswordChanged:
		n = Password(false, now)
	case RecoveryCodes:
		n = RecoveryUsed(7)
	case RightsChanged:
		n = Rights()
	case ServerMessage:
		n = Announcement(0, "", "")
		n.Body = Say("Le serveur sera arrêté dimanche matin.")
	case ChildTimeUp:
		n = ChildDone(0, "Sacha", now)
	case ChildWeek:
		n = ChildReport(0, "Sacha", 5*time.Hour+40*time.Minute, []string{show.Name, other.Name}, now)
	case NewRequest:
		n = ForAdmin("Camille", film, 0, nil, true)
	case RequestsFollowed:
		film.Requester = "Camille"
		detail.Progress, detail.Size, detail.SizeLeft, detail.ETA = 64, 142*gigabyte/10, 51*gigabyte/10, in(9)
		n = Request(RequestProgress, film, detail, before[:3], now)
		n.Kind = kind
	case RequestsWaiting:
		n = Forgotten(3, []string{film.Name, show.Name, other.Name}, now)
	case AccessRequest:
		n = Access("Camille", "iPhone", "")
	case DiskLow:
		n = Disk("/films", 38*gigabyte, 4000*gigabyte)
	case ServiceDown:
		n = Down("MediaHub", *ago(6))
	case ServiceUp:
		n = Up("MediaHub", *ago(42), now)
	case LoginAttempts:
		n = Attempts("Camille", "203.0.113.7", now)
	case FilesToCheck:
		n = ToCheck(3, []string{"film_vacances_final.mkv", "S01E04.mkv", "rip-2.mkv"})
	case DaySummary:
		n = Summary(12, 4, 3, now)
	}
	n.Thread = "sample:" + string(kind)
	return n, true
}
