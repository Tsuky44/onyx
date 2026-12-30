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

	NewRequest Kind = "new_request"
	// RequestsFollowed ne s'annonce pas : elle fait suivre les demandes des autres
	// étape par étape, comme les siennes.
	RequestsFollowed Kind = "requests_followed"
	RequestsWaiting  Kind = "requests_waiting"
	AccessRequest    Kind = "access_request"
	DiskLow          Kind = "disk_low"
	ServiceDown      Kind = "service_down"
	ServiceUp        Kind = "service_up"
	LoginAttempts    Kind = "login_attempts"
	FilesToCheck     Kind = "files_to_check"
	DaySummary       Kind = "day_summary"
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
	// Label nomme la sorte dans les réglages, en français (i18n.Key).
	Label string
	// Default : elle est dans un groupe qui n'a encore rien dit d'elle.
	Default bool
	// Urgent passe pendant le silence et pendant un film : la sécurité du compte.
	Urgent bool
	// NeedsCompanion : sans service de demandes réglé, rien ne l'annonce.
	NeedsCompanion bool
	// CurrentOnly : un téléphone qui suit plusieurs comptes ne la reçoit que pour
	// celui qui y est ouvert. Elle parle de l'accueil, et il n'en montre qu'un.
	CurrentOnly bool

	audience audience
}

// Concerns dit si la sorte peut arriver à ce compte.
func (e Entry) Concerns(u models.User) bool { return e.audience(u) }

var catalog = []Entry{
	{Kind: RequestSent, Category: CategoryRequests, Label: i18n.Key("Demande envoyée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestApproved, Category: CategoryRequests, Label: i18n.Key("Demande acceptée"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestDeclined, Category: CategoryRequests, Label: i18n.Key("Demande refusée"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestWaiting, Category: CategoryRequests, Label: i18n.Key("Titre pas encore sorti"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestNotFound, Category: CategoryRequests, Label: i18n.Key("Aucune version trouvée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestFound, Category: CategoryRequests, Label: i18n.Key("Version trouvée"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestProgress, Category: CategoryRequests, Label: i18n.Key("Téléchargement en direct"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestStalled, Category: CategoryRequests, Label: i18n.Key("Téléchargement bloqué"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestFailed, Category: CategoryRequests, Label: i18n.Key("Échec d’une demande"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestImporting, Category: CategoryRequests, Label: i18n.Key("Rangement dans la bibliothèque"), NeedsCompanion: true, audience: requesters},
	{Kind: RequestPartial, Category: CategoryRequests, Label: i18n.Key("Série en partie disponible"), Default: true, NeedsCompanion: true, audience: requesters},
	{Kind: RequestReady, Category: CategoryRequests, Label: i18n.Key("Demande disponible"), Default: true, NeedsCompanion: true, audience: requesters},

	{Kind: NewEpisode, Category: CategorySeries, Label: i18n.Key("Nouveaux épisodes"), Default: true, audience: everyone},

	{Kind: ListArrival, Category: CategoryLists, Label: i18n.Key("Titre d’une liste arrivé"), Default: true, audience: everyone},
	{Kind: ListChanged, Category: CategoryLists, Label: i18n.Key("Liste partagée modifiée"), Default: true, audience: everyone},
	{Kind: WeeklyAdditions, Category: CategoryLists, Label: i18n.Key("Nouveautés de la semaine"), Default: true, audience: everyone},
	{Kind: TonightIdea, Category: CategoryLists, Label: i18n.Key("Une idée pour ce soir"), CurrentOnly: true, audience: everyone},

	{Kind: PartyInvite, Category: CategoryTogether, Label: i18n.Key("Invitation à une séance"), Default: true, audience: everyone},
	{Kind: ShareOpened, Category: CategoryTogether, Label: i18n.Key("Lien partagé ouvert"), audience: holding(models.PermShareMedia)},
	{Kind: RetroReady, Category: CategoryTogether, Label: i18n.Key("Rétro de l’année"), Default: true, audience: everyone},

	{Kind: NewLogin, Category: CategoryAccount, Label: i18n.Key("Nouvelle connexion"), Default: true, Urgent: true, audience: grownUp},
	{Kind: PasswordChanged, Category: CategoryAccount, Label: i18n.Key("Mot de passe modifié"), Default: true, Urgent: true, audience: grownUp},
	{Kind: RecoveryCodes, Category: CategoryAccount, Label: i18n.Key("Codes de secours"), Default: true, audience: grownUp},
	{Kind: RightsChanged, Category: CategoryAccount, Label: i18n.Key("Droits modifiés"), Default: true, audience: grownUp},
	{Kind: ServerMessage, Category: CategoryAccount, Label: i18n.Key("Message du serveur"), Default: true, audience: everyone},

	{Kind: ChildTimeUp, Category: CategoryFamily, Label: i18n.Key("Temps d’écran terminé"), Default: true, audience: guardians},
	{Kind: ChildWeek, Category: CategoryFamily, Label: i18n.Key("Bilan de la semaine"), audience: guardians},

	{Kind: NewRequest, Category: CategoryAdmin, Label: i18n.Key("Nouvelle demande"), Default: true, NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: RequestsFollowed, Category: CategoryAdmin, Label: i18n.Key("Suivi des demandes des autres"), Default: true, NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: RequestsWaiting, Category: CategoryAdmin, Label: i18n.Key("Demandes oubliées"), Default: true, NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: AccessRequest, Category: CategoryAdmin, Label: i18n.Key("Demande d’accès"), Default: true, audience: holding(models.PermManageUsers)},
	{Kind: DiskLow, Category: CategoryAdmin, Label: i18n.Key("Disque presque plein"), Default: true, audience: holding(models.PermManageSettings)},
	{Kind: ServiceDown, Category: CategoryAdmin, Label: i18n.Key("Service en panne"), Default: true, NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: ServiceUp, Category: CategoryAdmin, Label: i18n.Key("Service rétabli"), Default: true, NeedsCompanion: true, audience: holding(models.PermManageSettings)},
	{Kind: LoginAttempts, Category: CategoryAdmin, Label: i18n.Key("Tentatives de connexion"), Default: true, Urgent: true, audience: holding(models.PermManageUsers)},
	{Kind: FilesToCheck, Category: CategoryAdmin, Label: i18n.Key("Fichiers à vérifier"), Default: true, audience: holding(models.PermManageLibrary)},
	{Kind: DaySummary, Category: CategoryAdmin, Label: i18n.Key("Résumé du jour"), audience: holding(models.PermManageSettings)},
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
