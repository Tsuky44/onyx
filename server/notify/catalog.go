// Package notify décide de ce qui prévient un compte, et où : le catalogue des
// notifications, les groupes, les réglages de chacun, la cloche gardée par le
// serveur et la remise aux appareils (ADR 2026-12-25-fytroz-notifications-par-groupes).
//
// Il ne sait pas ce qui se passe sur le serveur : les handlers observent, et
// remettent un Notice au Center.
package notify

import (
	"slices"

	"project-player/server/i18n"
	"project-player/server/models"
)

// Kind est une sorte de notification. Son nom est définitif : il est écrit dans
// les réglages des comptes et lu par les apps.
type Kind string

const (
	RequestSent      Kind = "request_sent"
	RequestApproved  Kind = "request_approved"
	RequestDeclined  Kind = "request_declined"
	RequestWaiting   Kind = "request_waiting"
	RequestNotFound  Kind = "request_not_found"
	RequestFound     Kind = "request_found"
	RequestProgress  Kind = "request_progress"
	RequestStalled   Kind = "request_stalled"
	RequestFailed    Kind = "request_failed"
	RequestImporting Kind = "request_importing"
	RequestPartial   Kind = "request_partial"
	RequestReady     Kind = "request_ready"

	NewEpisode Kind = "new_episode"

	ListArrival     Kind = "list_arrival"
	ListChanged     Kind = "list_changed"
	WeeklyAdditions Kind = "weekly_additions"
	TonightIdea     Kind = "tonight_idea"

	PartyInvite Kind = "party_invite"
	ShareOpened Kind = "share_opened"
	RetroReady  Kind = "retro_ready"

	NewLogin        Kind = "new_login"
	PasswordChanged Kind = "password_changed"
	RecoveryCodes   Kind = "recovery_codes"
	RightsChanged   Kind = "rights_changed"
	ServerMessage   Kind = "server_message"

	ChildTimeUp Kind = "child_time_up"
	ChildWeek   Kind = "child_week"

	NewRequest      Kind = "new_request"
	RequestsWaiting Kind = "requests_waiting"
	AccessRequest   Kind = "access_request"
	DiskLow         Kind = "disk_low"
	ServiceDown     Kind = "service_down"
	ServiceUp       Kind = "service_up"
	LoginAttempts   Kind = "login_attempts"
	FilesToCheck    Kind = "files_to_check"
	DaySummary      Kind = "day_summary"
)

// Category range les sortes dans les réglages, et choisit le canal Android.
type Category string

const (
	CategoryRequests Category = "requests"
	CategorySeries   Category = "series"
	CategoryLists    Category = "lists"
	CategoryTogether Category = "together"
	CategoryAccount  Category = "account"
	CategoryFamily   Category = "family"
	CategoryAdmin    Category = "admin"
)

// Level est la quantité voulue : une sorte arrive sur le téléphone et
// l'ordinateur dès que le niveau du compte atteint le sien.
type Level int

const (
	Essential Level = 1
	Balanced  Level = 2
	All       Level = 3
)

// Valid dit si le niveau existe.
func (l Level) Valid() bool { return l >= Essential && l <= All }

// audience dit à qui une sorte peut arriver.
type audience func(models.User) bool

func everyone(models.User) bool { return true }

// grownUp : un profil enfant n'a ni demandes, ni listes à plusieurs, ni idée
// du soir envoyée d'office.
func grownUp(u models.User) bool    { return !u.IsChild() }
func requesters(u models.User) bool { return u.Permissions.Has(models.PermRequestMedia) }
func guardians(u models.User) bool  { return len(u.Children) > 0 }
func holding(p models.Permission) audience {
	return func(u models.User) bool { return u.Permissions.Has(p) }
}

// Entry est une ligne du catalogue.
type Entry struct {
	Kind     Kind
	Category Category
	Level    Level
	// Label nomme la sorte dans les réglages, en français (i18n.Key).
	Label string
	// Urgent passe pendant le silence et pendant un film : la sécurité du compte.
	Urgent bool
	// NeedsCompanion : sans service de demandes réglé, rien ne l'annonce.
	NeedsCompanion bool

	audience audience
}

// Concerns dit si la sorte peut arriver à ce compte.
func (e Entry) Concerns(u models.User) bool { return e.audience(u) }

var catalog = []Entry{
	{Kind: RequestSent, Category: CategoryRequests, Level: All, Label: i18n.Key("Demande envoyée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestApproved, Category: CategoryRequests, Level: Balanced, Label: i18n.Key("Demande acceptée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestDeclined, Category: CategoryRequests, Level: Essential, Label: i18n.Key("Demande refusée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestWaiting, Category: CategoryRequests, Level: All, Label: i18n.Key("Titre pas encore sorti"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestNotFound, Category: CategoryRequests, Level: All, Label: i18n.Key("Aucune version trouvée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestFound, Category: CategoryRequests, Level: All, Label: i18n.Key("Version trouvée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestProgress, Category: CategoryRequests, Level: Balanced, Label: i18n.Key("Téléchargement en direct"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestStalled, Category: CategoryRequests, Level: Balanced, Label: i18n.Key("Téléchargement bloqué"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestFailed, Category: CategoryRequests, Level: Essential, Label: i18n.Key("Échec d’une demande"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestImporting, Category: CategoryRequests, Level: All, Label: i18n.Key("Rangement dans la bibliothèque"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestPartial, Category: CategoryRequests, Level: Balanced, Label: i18n.Key("Série en partie disponible"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestReady, Category: CategoryRequests, Level: Essential, Label: i18n.Key("Demande disponible"), NeedsCompanion: true, audience: requesters},

	{Kind: NewEpisode, Category: CategorySeries, Level: Essential, Label: i18n.Key("Nouveaux épisodes"), audience: everyone},

	{Kind: ListArrival, Category: CategoryLists, Level: Essential, Label: i18n.Key("Titre d’une liste arrivé"), audience: everyone},
	{Kind: ListChanged, Category: CategoryLists, Level: Balanced, Label: i18n.Key("Liste partagée modifiée"), audience: everyone},
	{Kind: WeeklyAdditions, Category: CategoryLists, Level: Balanced, Label: i18n.Key("Nouveautés de la semaine"), audience: everyone},
	{Kind: TonightIdea, Category: CategoryLists, Level: All, Label: i18n.Key("Idées pour ce soir"), audience: everyone},

	{Kind: PartyInvite, Category: CategoryTogether, Level: Essential, Label: i18n.Key("Invitation à une séance"), audience: everyone},
	{Kind: ShareOpened, Category: CategoryTogether, Level: All, Label: i18n.Key("Lien partagé ouvert"), audience: holding(models.PermShareMedia)},
	{Kind: RetroReady, Category: CategoryTogether, Level: Balanced, Label: i18n.Key("Rétro de l’année"), audience: everyone},

	{Kind: NewLogin, Category: CategoryAccount, Level: Essential, Label: i18n.Key("Nouvelle connexion"), Urgent: true, audience: grownUp},
	{Kind: PasswordChanged, Category: CategoryAccount, Level: Essential, Label: i18n.Key("Mot de passe modifié"), Urgent: true, audience: grownUp},
	{Kind: RecoveryCodes, Category: CategoryAccount, Level: Balanced, Label: i18n.Key("Codes de secours"), audience: grownUp},
	{Kind: RightsChanged, Category: CategoryAccount, Level: Balanced, Label: i18n.Key("Droits modifiés"), audience: grownUp},
	{Kind: ServerMessage, Category: CategoryAccount, Level: Essential, Label: i18n.Key("Message du serveur"), audience: everyone},

	{Kind: ChildTimeUp, Category: CategoryFamily, Level: Balanced, Label: i18n.Key("Temps d’écran terminé"), audience: guardians},
	{Kind: ChildWeek, Category: CategoryFamily, Level: All, Label: i18n.Key("Bilan de la semaine"), audience: guardians},

	{Kind: NewRequest, Category: CategoryAdmin, Level: Essential, Label: i18n.Key("Nouvelle demande"), NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: RequestsWaiting, Category: CategoryAdmin, Level: Balanced, Label: i18n.Key("Demandes oubliées"), NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: AccessRequest, Category: CategoryAdmin, Level: Essential, Label: i18n.Key("Demande d’accès"), audience: holding(models.PermManageUsers)},
	{Kind: DiskLow, Category: CategoryAdmin, Level: Essential, Label: i18n.Key("Disque presque plein"), audience: holding(models.PermManageSettings)},
	{Kind: ServiceDown, Category: CategoryAdmin, Level: Essential, Label: i18n.Key("Service en panne"), NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: ServiceUp, Category: CategoryAdmin, Level: Balanced, Label: i18n.Key("Service rétabli"), NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: LoginAttempts, Category: CategoryAdmin, Level: Essential, Label: i18n.Key("Tentatives de connexion"), Urgent: true, audience: holding(models.PermManageUsers)},
	{Kind: FilesToCheck, Category: CategoryAdmin, Level: Balanced, Label: i18n.Key("Fichiers à vérifier"), audience: holding(models.PermManageLibrary)},
	{Kind: DaySummary, Category: CategoryAdmin, Level: All, Label: i18n.Key("Résumé du jour"), audience: holding(models.PermManageSettings)},
}

// Catalog rend toutes les sortes, dans l'ordre des réglages.
func Catalog() []Entry { return slices.Clone(catalog) }

// Find rend la ligne du catalogue de cette sorte.
func Find(kind Kind) (Entry, bool) {
	for _, entry := range catalog {
		if entry.Kind == kind {
			return entry, true
		}
	}
	return Entry{}, false
}
