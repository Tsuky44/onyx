package notify

import (
	"strconv"
	"strings"
	"time"
)

// La rédaction de toutes les notifications hors demandes. L'aperçu des réglages
// passe par ces mêmes fonctions (samples.go) : il montre ce qui arrivera.

func simple(kind Kind, thread, route string, title, body Text) Notice {
	return Notice{Kind: kind, Thread: thread, Route: route, Title: title, Body: body}
}

func day(at time.Time) string { return at.Format("2006-01-02") }

func week(at time.Time) string {
	year, number := at.ISOWeek()
	return strconv.Itoa(year) + "-" + strconv.Itoa(number)
}

// Episodes annonce des épisodes d'une série suivie : un seul, ou plusieurs
// arrivés ensemble. name peut être vide.
func Episodes(show Title, showID, season, episode, count int, name string) Notice {
	n := show.notice(NewEpisode, "show:"+strconv.Itoa(showID), RouteTitle)
	n.Title = Say("Nouvel épisode de {0}", show.Name)
	n.Body = Join(" · ", Say("Saison {0}, épisode {1}", season, episode), Raw(name))
	if count > 1 {
		n.Title = Say("{0} nouveaux épisodes de {1}", count, show.Name)
		n.Body = Say("Jusqu’à la saison {0}, épisode {1}", season, episode)
	}
	n.Actions = []Action{{ActionWatch, Say("Regarder")}}
	return n
}

// Arrival annonce qu'un titre d'une liste est sur le serveur.
func Arrival(title Title, listName string, watchLater bool) Notice {
	n := title.notice(ListArrival, "arrival:"+title.MediaType+":"+strconv.Itoa(title.TMDBID), RouteTitle)
	n.Title = Say("{0} vient d’arriver", title.Name)
	n.Body = Say("Un titre de votre liste « {0} »", listName)
	if watchLater {
		n.Body = Say("Un titre de votre liste « À regarder »")
	}
	n.Actions = []Action{{ActionWatch, Say("Regarder")}, {ActionOpen, Say("Voir la fiche")}}
	return n
}

// Additions annonce des titres ajoutés à une liste partagée.
func Additions(actor string, listID int, listName string, titles []string, only *Title) Notice {
	n := simple(ListChanged, "list:"+strconv.Itoa(listID), RouteList+":"+strconv.Itoa(listID),
		Say("{0} a complété « {1} »", actor, listName), Raw(strings.Join(titles, ", ")))
	if len(titles) > 3 {
		n.Body = Say("{0} titres ajoutés : {1}…", len(titles), strings.Join(titles[:3], ", "))
	}
	if only != nil {
		n.MediaType, n.TMDBID, n.PosterPath = only.MediaType, only.TMDBID, only.PosterPath
	}
	n.Actions = []Action{{ActionOpen, Say("Voir la liste")}}
	return n
}

// Shared annonce qu'une liste est partagée avec le compte.
func Shared(actor string, listID int, listName string) Notice {
	n := simple(ListChanged, "list:"+strconv.Itoa(listID), RouteList+":"+strconv.Itoa(listID),
		Say("{0} partage une liste avec vous", actor), Raw(listName))
	n.Actions = []Action{{ActionOpen, Say("Voir la liste")}}
	return n
}

// Week annonce les nouveautés de la semaine.
func Week(movies, shows int, names []string, first *string, now time.Time) Notice {
	n := simple(WeeklyAdditions, "week:"+week(now), RouteHome, Say("Les nouveautés de la semaine"), Raw(strings.Join(names, ", ")))
	n.PosterPath = first
	if movies > 0 {
		n.Facts = append(n.Facts, Fact{Say("Films"), Raw(strconv.Itoa(movies))})
	}
	if shows > 0 {
		n.Facts = append(n.Facts, Fact{Say("Séries"), Raw(strconv.Itoa(shows))})
	}
	return n
}

// TonightPick est une idée du soir. Name est le nom que le titre porte dans
// chaque langue, Because celui du titre vu qui l'explique, ou un Text vide.
type TonightPick struct {
	Title   Title
	Name    Text
	Because Text
}

// Tonight propose de un à trois titres. Une seule idée se lance d'ici ; à
// plusieurs, le choix se fait sur l'accueil.
func Tonight(picks []TonightPick, now time.Time) Notice {
	first := picks[0]
	n := first.Title.notice(TonightIdea, "tonight:"+day(now), RouteTonight)
	if len(picks) == 1 {
		n.Title = Say("Une idée pour ce soir")
		n.Body = first.Name
		if first.Because.Raw != "" || len(first.Because.Spoken) > 0 {
			n.Body = Say("{0}, parce que vous avez regardé {1}", first.Name, first.Because)
		}
		n.Actions = []Action{{ActionWatch, Say("Regarder")}, {ActionOpen, Say("Voir l’idée")}}
		return n
	}
	n.Title = Say("Des idées pour ce soir")
	n.Body = Say("{0} ou {1}", first.Name, picks[1].Name)
	if len(picks) > 2 {
		n.Body = Say("{0}, {1} ou {2}", first.Name, picks[1].Name, picks[2].Name)
	}
	for _, pick := range picks {
		label := Say("Film")
		if pick.Title.MediaType == "tv" {
			label = Say("Série")
		}
		n.Facts = append(n.Facts, Fact{label, pick.Name})
	}
	n.Actions = []Action{{ActionOpen, Say("Voir les idées")}}
	return n
}

// Invite annonce l'invitation à une séance. L'app ouverte la montre elle-même.
func Invite(from, code string) Notice {
	n := simple(PartyInvite, "party:"+code, RouteHome,
		Say("{0} vous invite à regarder ensemble", from), Say("Ouvrez Onyx pour rejoindre la séance."))
	n.ShownInApp = true
	return n
}

// LinkOpened annonce qu'un lien partagé a été ouvert.
func LinkOpened(shareID int, title string, views int) Notice {
	n := simple(ShareOpened, "share:"+strconv.Itoa(shareID), RouteShares, Say("Votre lien a été ouvert"), Raw(title))
	n.Facts = []Fact{{Say("Ouvertures"), Raw(strconv.Itoa(views))}}
	return n
}

// Retro annonce le Rétro de l'année.
func Retro(year int) Notice {
	return simple(RetroReady, "retro:"+strconv.Itoa(year), RouteRetro,
		Say("Votre Rétro {0} est là", year), Say("Vos films, vos séries et vos soirées de l’année."))
}

// Login annonce une session ouverte. device et client sont ce que l'appareil
// dit de lui.
func Login(session, device, client, address string, now time.Time) Notice {
	name := Raw(device)
	if device == "" {
		name = Say("Appareil sans nom")
	}
	n := simple(NewLogin, "login:"+session, RouteDevices, Say("Nouvelle connexion à votre compte"),
		Join("\n", Join(" · ", name, Raw(client)), Say("Si ce n’est pas vous, déconnectez cet appareil et changez votre mot de passe.")))
	n.Facts = []Fact{{Say("Heure"), Clock(now)}, {Say("Adresse"), Raw(address)}}
	n.Actions = []Action{{ActionOpen, Say("Voir mes appareils")}}
	return n
}

// Linked annonce un écran connecté depuis un appareil déjà ouvert : une
// télévision dont on a lu le code.
func Linked(session, from string, now time.Time) Notice {
	n := simple(NewLogin, "login:"+session, RouteDevices, Say("Un nouvel écran est connecté à votre compte"),
		Say("Si ce n’est pas vous, déconnectez cet appareil et changez votre mot de passe."))
	n.Facts = []Fact{{Say("Heure"), Clock(now)}, {Say("Autorisé depuis"), Raw(from)}}
	n.Actions = []Action{{ActionOpen, Say("Voir mes appareils")}}
	return n
}

// Password annonce un mot de passe changé, par la personne ou par un
// administrateur.
func Password(byAdmin bool, now time.Time) Notice {
	n := simple(PasswordChanged, "password", RouteAccount, Say("Votre mot de passe a changé"),
		Say("Si ce n’est pas vous, prévenez l’administrateur du serveur."))
	if byAdmin {
		n.Body = Say("Un administrateur vient de le remplacer. Vos appareils ont été déconnectés.")
	}
	n.Facts = []Fact{{Say("Heure"), Clock(now)}}
	return n
}

// RecoveryUsed annonce qu'un code de secours vient de servir.
func RecoveryUsed(left int) Notice {
	return simple(RecoveryCodes, "recovery-codes", RouteAccount, Say("Un code de secours a servi"),
		Say("Il vous en reste {0}. Vous pouvez en créer de nouveaux dans Mon compte.", left))
}

// Rights annonce des droits modifiés.
func Rights() Notice {
	return simple(RightsChanged, "rights", RouteAccount, Say("Vos droits ont changé"),
		Say("Un administrateur a modifié ce que votre compte peut faire."))
}

// Announcement reprend le mot de l'administrateur. L'app ouverte le montre
// elle-même.
func Announcement(id int, title, message string) Notice {
	n := simple(ServerMessage, "announcement:"+strconv.Itoa(id), RouteHome, Raw(title), Raw(shortened(message, 400)))
	if title == "" {
		n.Title = Say("Message du serveur")
	}
	n.ShownInApp = true
	return n
}

// ChildDone annonce au parent que le temps d'écran d'un enfant est fini.
func ChildDone(childID int, name string, now time.Time) Notice {
	n := simple(ChildTimeUp, "child-time:"+strconv.Itoa(childID)+":"+day(now), RouteChild+":"+strconv.Itoa(childID),
		Say("Le temps d’écran de {0} est fini", name), Say("La lecture s’est arrêtée. Vous pouvez lui en redonner."))
	n.Facts = []Fact{{Say("Heure"), Clock(now)}}
	n.Actions = []Action{{ActionOpen, Say("Redonner du temps")}}
	return n
}

// ChildReport résume la semaine d'un enfant.
func ChildReport(childID int, name string, watched time.Duration, titles []string, now time.Time) Notice {
	n := simple(ChildWeek, "child-week:"+strconv.Itoa(childID)+":"+week(now), RouteChild+":"+strconv.Itoa(childID),
		Say("La semaine de {0}", name), Raw(strings.Join(titles, ", ")))
	n.Facts = []Fact{{Say("Temps regardé"), duration(watched)}}
	return n
}

// Forgotten rappelle des demandes sans réponse.
func Forgotten(count int, titles []string, now time.Time) Notice {
	n := simple(RequestsWaiting, "forgotten:"+week(now), RouteAllRequests,
		Say("{0} demandes attendent votre réponse", count), Raw(strings.Join(titles, ", ")))
	if count == 1 {
		n.Title = Say("Une demande attend votre réponse")
	}
	n.Actions = []Action{{ActionOpen, Say("Voir les demandes")}}
	return n
}

// Access annonce une demande de compte.
func Access(username, device, message string) Notice {
	n := simple(AccessRequest, "access:"+strings.ToLower(username), RouteAccess,
		Say("{0} demande un accès au serveur", username), Raw(message))
	if message == "" {
		n.Body = Say("Vous pouvez accepter ou refuser dans Utilisateurs.")
	}
	n.Facts = []Fact{{Say("Appareil"), Raw(device)}}
	n.Actions = []Action{{ActionOpen, Say("Répondre")}}
	return n
}

// Disk annonce un disque presque plein.
func Disk(path string, free, total int64) Notice {
	n := simple(DiskLow, "disk:"+path, RouteStorage, Say("Un disque est presque plein"),
		Say("Il reste {0} : les prochains téléchargements risquent d’échouer.", Size(free)))
	n.Facts = []Fact{{Say("Emplacement"), Raw(path)}, {Say("Libre"), Say("{0} sur {1}", Size(free), Size(total))}}
	n.Actions = []Action{{ActionOpen, Say("Faire de la place")}}
	return n
}

// Down annonce que le service de demandes ne répond plus.
func Down(service string, since time.Time) Notice {
	n := simple(ServiceDown, "service:"+service, RouteCompanion, Say("{0} ne répond plus", service),
		Say("Les demandes n’avancent pas tant qu’il est arrêté."))
	n.Facts = []Fact{{Say("Depuis"), Clock(since)}}
	return n
}

// Up annonce son retour.
func Up(service string, since, now time.Time) Notice {
	n := simple(ServiceUp, "service:"+service, RouteCompanion, Say("{0} répond de nouveau", service),
		Say("Les demandes reprennent."))
	n.Facts = []Fact{{Say("Durée de la panne"), duration(now.Sub(since))}}
	return n
}

// Attempts annonce des essais de mot de passe répétés sur un compte.
func Attempts(username, address string, now time.Time) Notice {
	n := simple(LoginAttempts, "attempts:"+strings.ToLower(username), RouteActivity,
		Say("Trop de mots de passe faux pour {0}", username), Say("Onyx refuse les nouveaux essais pendant un moment."))
	n.Facts = []Fact{{Say("Dernière adresse"), Raw(address)}, {Say("Heure"), Clock(now)}}
	return n
}

// ToCheck annonce des fichiers qu'Onyx n'a pas reconnus.
func ToCheck(count int, names []string) Notice {
	n := simple(FilesToCheck, "files-to-check", RouteReview,
		Say("{0} fichiers à vérifier", count), Raw(strings.Join(names, ", ")))
	if count == 1 {
		n.Title = Say("Un fichier à vérifier")
	}
	n.Actions = []Action{{ActionOpen, Say("Vérifier")}}
	return n
}

// Summary résume la journée du serveur.
func Summary(plays, people, additions int, now time.Time) Notice {
	n := simple(DaySummary, "day:"+day(now), RouteActivity, Say("La journée de votre serveur"),
		Say("{0} lectures, {1} personnes, {2} titres ajoutés", plays, people, additions))
	return n
}
