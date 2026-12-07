package mediahub

import (
	"sort"
	"strings"
)

// Lot est une demande telle que l'app la montre : un film, ou les saisons
// d'une série demandées par un même compte. MediaHub écrit une ligne par
// saison ; huit lignes pour une série feraient huit cartes dans « Mes
// demandes ». Le format est celui d'Onyx, épinglé par contract/requests_mine.json.
type Lot struct {
	// RequestIDs sont les lignes MediaHub du lot, à modérer ensemble. Vide
	// avec OnyxHub, qui n'expose pas ses identifiants.
	RequestIDs     []int          `json:"requestIds"`
	MediaType      string         `json:"mediaType"`
	TMDBID         int            `json:"tmdbId"`
	Title          string         `json:"title"`
	PosterPath     *string        `json:"posterPath"`
	Seasons        []int          `json:"seasons"`
	Status         string         `json:"status"`
	SeasonStatuses []SeasonStatus `json:"seasonStatuses"`
	RequestedAt    string         `json:"requestedAt"`
	UpdatedAt      string         `json:"updatedAt,omitempty"`
	// Progress : 0 à 100 pendant un téléchargement, quand le compagnon le
	// donne (MediaHub avec sorraa, OnyxHub) ; nil sinon.
	Progress *float64 `json:"progress"`
	// Transfer : l'étape en cours du titre (download ou import), son état et
	// son avancement, quand MediaHub lit sorraa. L'app en tire le parcours à
	// quatre étapes ; sans lui, elle retombe sur Status et Progress.
	Transfer *TransferSummary `json:"transfer,omitempty"`
	// Arrived : ce qui vient d'arriver du titre d'un lot disponible, avec le
	// temps mis. La carte garde son parcours franchi et son récap dix heures
	// au lieu de se réduire à « Disponible ».
	Arrived *ArrivalSummary `json:"arrived,omitempty"`
	Waiting *Waiting        `json:"waiting,omitempty"`
	// ReleaseDate : la sortie du titre chez TMDB (AAAA-MM-JJ, celle du film
	// ou la première diffusion de la série), posée par Onyx sur les lots
	// encore en route (Posters). Le compagnon ne la donne pas toujours :
	// MediaHub avec sorraa n'en a aucune. Vide tant qu'elle n'est pas lue.
	ReleaseDate string `json:"releaseDate,omitempty"`
	// ReleaseInReason : la raison d'attente dit déjà ce jour (« sortie
	// numérique le 20 janvier ») ; l'app ne le répète pas dans l'étiquette.
	ReleaseInReason bool `json:"releaseInReason,omitempty"`
	// AwaitingRelease : la raison d'attente est une sortie à venir, pas une
	// recherche sans résultat. Pour le serveur, qui précise la raison ; l'app
	// lit Waiting.
	AwaitingRelease bool `json:"-"`
	// Note est le motif d'un refus.
	Note      *string `json:"note,omitempty"`
	Requester string  `json:"requester,omitempty"`
}

// InFlight dit si le lot attend encore quelque chose : ni arrivé, ni refusé.
// Seul un lot en route a une date de sortie à dire.
func (l Lot) InFlight() bool { return l.Status != "available" && l.Status != "declined" }

// SeasonStatus est l'état de la demande d'une saison.
type SeasonStatus struct {
	SeasonNumber int    `json:"seasonNumber"`
	Status       string `json:"status"`
}

// statusRank ordonne l'avancement d'une demande. declined est à part.
var statusRank = map[string]int{
	"pending":    1,
	"approved":   2,
	"processing": 3,
	"partial":    4,
	"available":  5,
}

// lotStatus résume les statuts des lignes d'un lot :
//   - tout disponible : available ; quelque chose de disponible : partial ;
//   - sinon le moins avancé des statuts non refusés, car le lot n'avance pas
//     plus vite que sa saison la plus en retard ;
//   - tout refusé : declined.
func lotStatus(statuses []string) string {
	available, partial, lowest := 0, false, ""
	for _, status := range statuses {
		switch status {
		case "available":
			available++
		case "partial":
			partial = true
		case "declined":
			continue
		}
		if rank, ok := statusRank[status]; ok && (lowest == "" || rank < statusRank[lowest]) {
			lowest = status
		}
	}
	switch {
	case len(statuses) > 0 && available == len(statuses):
		return "available"
	case available > 0 || partial:
		return "partial"
	case lowest != "":
		return lowest
	case len(statuses) > 0:
		return "declined"
	default:
		return "pending"
	}
}

// GroupLots regroupe les lignes en lots, dans l'ordre des lignes (les plus
// récentes d'abord) : une série demandée saison par saison, par un même
// compte, ne fait qu'un lot.
func GroupLots(rows []Request) []Lot {
	type pending struct {
		lot      Lot
		statuses []string
	}
	var order []string
	byKey := map[string]*pending{}
	for _, row := range rows {
		key := AvailabilityKey(row.MediaType, row.TMDBID) + ":" + strings.ToLower(row.Requester)
		group, ok := byKey[key]
		if !ok {
			group = &pending{lot: Lot{
				RequestIDs:     []int{},
				MediaType:      row.MediaType,
				TMDBID:         row.TMDBID,
				Title:          row.Title,
				Seasons:        []int{},
				SeasonStatuses: []SeasonStatus{},
				RequestedAt:    row.RequestedAt,
				UpdatedAt:      row.UpdatedAt,
				Requester:      row.Requester,
			}}
			byKey[key] = group
			order = append(order, key)
		}
		lot := &group.lot
		// Une demande de Seerr donne une ligne par état de ses saisons : son
		// numéro ne se modère qu'une fois.
		if !containsInt(lot.RequestIDs, row.ID) {
			lot.RequestIDs = append(lot.RequestIDs, row.ID)
		}
		group.statuses = append(group.statuses, row.Status)
		if row.UpdatedAt > lot.UpdatedAt {
			lot.UpdatedAt = row.UpdatedAt
		}
		// La première ligne qui a une affiche affichable : une affiche vide ou
		// de Radarr ne doit pas masquer celle d'une autre saison.
		if lot.PosterPath == nil {
			lot.PosterPath = usablePoster(row.PosterPath)
		}
		if lot.Progress == nil {
			lot.Progress = row.Progress
		}
		// Le suivi est celui du titre : MediaHub rend le même à chaque ligne
		// encore en route, la première qui le porte suffit.
		if lot.Transfer == nil {
			lot.Transfer = row.Transfer
		}
		// De même pour ce qui vient d'arriver : MediaHub le résume pour le
		// titre, sur chaque ligne passée disponible depuis peu.
		if lot.Arrived == nil {
			lot.Arrived = row.Arrived
		}
		if lot.Waiting == nil {
			lot.Waiting = row.Waiting
			lot.AwaitingRelease = row.Waiting != nil && row.AwaitingRelease
		}
		// La sortie que le compagnon attend devient celle du lot : les
		// affiches ne la remplacent pas, le calendrier de TMDB la précise.
		if lot.ReleaseDate == "" && row.Waiting != nil && len(row.Waiting.ReleaseDate) >= len("2006-01-02") {
			lot.ReleaseDate = row.Waiting.ReleaseDate[:len("2006-01-02")]
		}
		if lot.Note == nil && row.Status == "declined" {
			lot.Note = row.Note
		}
		for _, season := range row.Seasons {
			lot.Seasons = append(lot.Seasons, season)
			lot.SeasonStatuses = append(lot.SeasonStatuses, SeasonStatus{SeasonNumber: season, Status: row.Status})
		}
	}

	lots := make([]Lot, 0, len(order))
	for _, key := range order {
		group := byKey[key]
		lot := group.lot
		lot.Status = lotStatus(group.statuses)
		sort.Ints(lot.Seasons)
		sort.Slice(lot.SeasonStatuses, func(i, j int) bool {
			return lot.SeasonStatuses[i].SeasonNumber < lot.SeasonStatuses[j].SeasonNumber
		})
		// Un lot disponible n'attend plus rien : une raison d'attente d'une
		// ligne plus ancienne ne doit pas s'afficher sous « Disponible ».
		if lot.Status == "available" || lot.Status == "partial" {
			lot.Waiting = nil
		}
		// Tout est arrivé : plus de parcours à montrer. Et l'inverse : le
		// récap d'une arrivée ne se dit que d'un lot entièrement là, une
		// saison encore attendue garde la carte sur ce qui reste à venir.
		if lot.Status == "available" {
			lot.Transfer = nil
		} else {
			lot.Arrived = nil
		}
		lots = append(lots, lot)
	}
	return lots
}

func containsInt(values []int, wanted int) bool {
	for _, value := range values {
		if value == wanted {
			return true
		}
	}
	return false
}

// normalizeLegacyLots complète les lots lus chez OnyxHub, qui en écrivait
// déjà un par demande, pour qu'ils aient la forme d'Onyx.
func normalizeLegacyLots(lots []Lot) []Lot {
	for i := range lots {
		lots[i].PosterPath = usablePoster(lots[i].PosterPath)
		if lots[i].RequestIDs == nil {
			lots[i].RequestIDs = []int{}
		}
		if lots[i].Seasons == nil {
			lots[i].Seasons = []int{}
		}
		if lots[i].SeasonStatuses == nil {
			lots[i].SeasonStatuses = []SeasonStatus{}
		}
		if lots[i].Status == "" {
			lots[i].Status = "pending"
		}
	}
	return lots
}
