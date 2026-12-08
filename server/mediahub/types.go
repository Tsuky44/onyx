package mediahub

import "slices"

// Les messages de l'API d'intégration v1 de MediaHub, tels qu'Onyx les lit.
// Les exemples réels sont épinglés dans contract/mediahub/ (ADR-0089).

// Waiting dit, en français et prêt à afficher, pourquoi rien ne se télécharge
// encore. MediaHub donne la date de sortie attendue et l'heure de la prochaine
// recherche ; OnyxHub ne donnait que l'heure. Le serveur précise le message
// des sorties que TMDB connaît avant de le rendre (handlers/request_waiting.go).
type Waiting struct {
	Message       string `json:"message"`
	ReleaseDate   string `json:"releaseDate,omitempty"`
	NextAttemptAt string `json:"nextAttemptAt,omitempty"`
}

// RequestState dit d'où vient le « pending » d'un titre (ou d'une saison) que
// le gestionnaire de téléchargement ne suit pas : MediaHub en a une demande,
// rien de plus. Vide quand le statut est celui du gestionnaire, chez un
// MediaHub d'avant le champ, chez OnyxHub et chez Seerr.
type RequestState string

const (
	// RequestNotSent : la demande n'est pas partie chez le gestionnaire ; la
	// refaire l'y envoie.
	RequestNotSent RequestState = "not_sent"
	// RequestUnconfirmed : le gestionnaire n'a pas répondu.
	RequestUnconfirmed RequestState = "unconfirmed"
	// RequestAwaitingApproval : la demande attend une décision.
	RequestAwaitingApproval RequestState = "awaiting_approval"
)

// SeasonAvailability est l'état d'une saison d'une série.
type SeasonAvailability struct {
	SeasonNumber  int          `json:"seasonNumber"`
	Status        string       `json:"status"`
	TotalEpisodes int          `json:"totalEpisodes,omitempty"`
	RequestState  RequestState `json:"requestState,omitempty"`
}

// Availability est la disponibilité d'un titre (GET /availability/:id).
type Availability struct {
	Status          string               `json:"status"`
	AwaitingRelease bool                 `json:"awaitingRelease"`
	Waiting         *Waiting             `json:"waiting,omitempty"`
	RequestState    RequestState         `json:"requestState,omitempty"`
	Seasons         []SeasonAvailability `json:"seasons"`
	EpisodeOrder    *EpisodeOrder        `json:"episodeOrder,omitempty"`
}

// EpisodeOrder est l'ordre d'épisodes d'une série chez MediaHub (ADR
// 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub). GroupID est
// un groupe d'épisodes TMDB, "" pour l'ordre de diffusion. Onyx ne retient
// que GroupID : les saisons d'un groupe se lisent chez TMDB, avec la même
// règle que sorraa (paquet episodeorder). Les Seasons de la disponibilité
// sont numérotées dans cet ordre. nil quand MediaHub ne le dit pas : un film
// (null), ou un MediaHub d'avant ce champ, chez qui l'ordre déjà connu reste.
type EpisodeOrder struct {
	GroupID string               `json:"groupId"`
	Name    *string              `json:"name"`
	Seasons []EpisodeOrderSeason `json:"seasons"`
}

// EpisodeOrderSeason est une saison du découpage choisi.
type EpisodeOrderSeason struct {
	SeasonNumber int `json:"seasonNumber"`
	EpisodeCount int `json:"episodeCount"`
}

// BatchStatus est le statut d'un titre dans un lot de disponibilités.
type BatchStatus struct {
	Status       string
	RequestState RequestState
}

// BatchItem désigne un titre dans un lot de disponibilités.
type BatchItem struct {
	TMDBID    int    `json:"tmdbId"`
	MediaType string `json:"mediaType"`
}

type batchRequest struct {
	Items []BatchItem `json:"items"`
}

type batchResponse struct {
	Results []struct {
		TMDBID       int          `json:"tmdbId"`
		MediaType    string       `json:"mediaType"`
		Status       string       `json:"status"`
		RequestState RequestState `json:"requestState"`
	} `json:"results"`
}

// Request est une ligne de demande MediaHub : un film, ou une saison d'une
// série (MediaHub écrit une ligne par saison).
type Request struct {
	ID          int      `json:"id"`
	MediaType   string   `json:"mediaType"`
	TMDBID      int      `json:"tmdbId"`
	Title       string   `json:"title"`
	PosterPath  *string  `json:"posterPath"`
	Seasons     []int    `json:"seasons"`
	Status      string   `json:"status"`
	RequestedAt string   `json:"requestedAt"`
	UpdatedAt   string   `json:"updatedAt"`
	Progress    *float64 `json:"progress"`
	// Transfer : l'étape en cours du titre sur le parcours (sorraa) ; nil
	// hors sorraa, quand rien n'est en route, et dans les évènements.
	Transfer *TransferSummary `json:"transfer"`
	// Arrived : ce qui vient d'arriver du titre d'une ligne disponible, dix
	// heures durant (sorraa) ; nil sinon, et dans les évènements.
	Arrived         *ArrivalSummary `json:"arrived"`
	AwaitingRelease bool            `json:"awaitingRelease"`
	Waiting         *Waiting        `json:"waiting"`
	Note            *string         `json:"note"`
	Requester       string          `json:"requester,omitempty"`
}

type requestList struct {
	Requests   []Request `json:"requests"`
	NextBefore *int      `json:"nextBefore"`
}

type requestFeed struct {
	Cursor   int       `json:"cursor"`
	Requests []Request `json:"requests"`
}

// Abilities sont les droits du compte MediaHub relié au compte Onyx.
type Abilities struct {
	Read            bool `json:"read"`
	Request         bool `json:"request"`
	ReadAllRequests bool `json:"readAllRequests"`
	Moderate        bool `json:"moderate"`
	Delete          bool `json:"delete"`
	// InteractiveSearch : choisir soi-même la release d'une saison ou d'un
	// épisode (ADR-0098). Absent chez un MediaHub d'avant la route.
	InteractiveSearch bool `json:"interactiveSearch"`
	// RetryImport : relancer un import échoué chez le gestionnaire de
	// téléchargement. Absent chez un MediaHub d'avant la route.
	RetryImport bool `json:"retryImport"`
}

// pingAbilities est ce que le ping dit de plus, et qu'Onyx garde pour lui :
// DeleteMedia, retirer un titre de son gestionnaire (POST /library/removals).
// Absent chez un MediaHub qui ne le dit pas : nil, et on ne sait pas.
type pingAbilities struct {
	Abilities
	DeleteMedia *bool `json:"deleteMedia"`
}

// PingUser est le compte MediaHub retrouvé par X-Player-Username.
type PingUser struct {
	Linked bool          `json:"linked"`
	ID     int           `json:"id"`
	Name   string        `json:"name"`
	Role   string        `json:"role"`
	Can    pingAbilities `json:"can"`
}

// Ping est la réponse de GET /ping, qui vérifie la clé.
type Ping struct {
	Status            string   `json:"status"`
	Service           string   `json:"service"`
	Version           string   `json:"version"`
	APIVersion        int      `json:"apiVersion"`
	Features          []string `json:"features"`
	WebhookConfigured bool     `json:"webhookConfigured"`
	// RequestAllSeasons reflète le réglage « Forcer la demande de toutes les
	// saisons ». Absent chez un MediaHub d'avant ce champ : nil.
	RequestAllSeasons *bool     `json:"requestAllSeasons"`
	User              *PingUser `json:"user"`
}

// requestsByNameFeature est la fonction du ping d'un MediaHub qui retrouve par
// son nom les demandes d'un compte sans homonyme chez lui.
const requestsByNameFeature = "my-requests-by-name"

// RequestsByName : un compte que MediaHub ne connaît pas y retrouve quand
// même ses demandes. Faux chez un MediaHub plus ancien, qui les laisse partir
// sans les lui rendre.
func (p Ping) RequestsByName() bool {
	return slices.Contains(p.Features, requestsByNameFeature)
}
