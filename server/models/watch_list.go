package models

import "time"

// Les listes d'un compte : « à regarder plus tard » et les siennes, partagées
// ou non avec les autres comptes du serveur. Voir ADR-0070.

const (
	// WatchListKindWatchLater est la liste que chaque compte a d'office. Elle
	// ne se renomme ni ne se supprime ; l'app l'affiche sous son nom traduit.
	WatchListKindWatchLater = "watch_later"
	// WatchListKindCustom est une liste faite par le compte.
	WatchListKindCustom = "custom"
)

// WatchListOwner est le compte à qui appartient une liste.
type WatchListOwner struct {
	ID       int    `json:"id"`
	Username string `json:"username"`
}

// WatchList est le résumé d'une liste : ce que montrent la page des listes et
// la feuille « Ajouter à une liste ».
type WatchList struct {
	ID          int    `json:"id"`
	Kind        string `json:"kind"`
	Name        string `json:"name"`
	Description string `json:"description"`
	IsShared    bool   `json:"is_shared"`
	IsMine      bool   `json:"is_mine"`
	// CanEdit : le compte qui lit peut y ajouter et en retirer des titres,
	// parce qu'elle est à lui, que son propriétaire l'y a invité à la
	// remplir (ADR-0127, ADR-0129) ou qu'il la gère (CanManage).
	CanEdit bool `json:"can_edit"`
	// CanManage : le compte qui lit peut la renommer, la partager, y inviter
	// et la supprimer, parce qu'elle est à lui ou qu'il administre les
	// comptes du serveur et la voit (ADR
	// 2026-12-07-fytroz-un-administrateur-gere-les-listes-qu-il-voit).
	CanManage bool `json:"can_manage"`
	// IsMember : le compte qui lit y est invité, pour la remplir ou seulement
	// pour la voir ; il peut la quitter (ADR-0129).
	IsMember bool `json:"is_member"`
	// MemberCount est le nombre de comptes invités, qu'ils la remplissent ou
	// qu'ils la voient seulement.
	MemberCount int            `json:"member_count"`
	Owner       WatchListOwner `json:"owner"`
	ItemCount   int            `json:"item_count"`
	// Posters sont les affiches des derniers ajouts, quatre au plus, pour la
	// vignette de la liste.
	Posters   []string  `json:"posters"`
	UpdatedAt time.Time `json:"updated_at"`
	// ContainsItemID est l'élément de cette liste qui porte le titre demandé
	// par ?media_id= ou ?tmdb_id= (0 s'il n'y est pas). Absent sans question.
	ContainsItemID *int `json:"contains_item_id,omitempty"`
	// WatchedCount est le nombre de titres de la liste que le compte qui lit
	// a vus, parmi ceux que le serveur a ; OnServerCount, combien de titres
	// le serveur a (ItemCount - OnServerCount restent à demander). Voir
	// ADR-0159.
	WatchedCount  int `json:"watched_count"`
	OnServerCount int `json:"on_server_count"`
	// NextItem est le premier titre du serveur que le compte n'a pas vu, dans
	// l'ordre d'ajout ; absent quand il a tout vu ou que le serveur n'a rien.
	NextItem *WatchListNext `json:"next_item,omitempty"`
}

// WatchListNext est le prochain titre à regarder d'une liste : de quoi
// l'afficher et le lancer, sans la fiche complète (ADR-0159).
type WatchListNext struct {
	ID          int    `json:"id"`
	MediaID     int    `json:"media_id"`
	MediaType   string `json:"media_type"`
	Title       string `json:"title"`
	PosterURL   string `json:"poster_url"`
	ReleaseDate string `json:"release_date"`
	// SeasonNumber : l'élément est cette saison de la série ; absent pour un
	// titre entier. L'app lance alors le prochain épisode de cette saison.
	SeasonNumber int `json:"season_number,omitempty"`
}

// WatchListItem est un film, une série ou une saison d'une série dans une
// liste, sur le serveur ou pas.
type WatchListItem struct {
	ID        int    `json:"id"`
	MediaType string `json:"media_type"`
	TMDBID    int    `json:"tmdb_id"`
	// SeasonNumber : l'élément est cette saison de la série (MediaType « show »),
	// absent pour un titre entier. La série et chacune de ses saisons sont des
	// éléments distincts, rangés où l'on veut (ADR
	// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste). Title, PosterURL et
	// MediaID restent ceux de la série ; « vu » et les épisodes ne comptent que
	// cette saison, et MediaID vaut 0 tant que le serveur n'en a aucun épisode.
	SeasonNumber int       `json:"season_number,omitempty"`
	Title        string    `json:"title"`
	PosterURL    string    `json:"poster_url"`
	ReleaseDate  string    `json:"release_date"`
	AddedAt      time.Time `json:"added_at"`
	// MediaID est la fiche du serveur à laquelle l'élément se rattache, 0
	// quand le serveur n'a pas (ou plus) ce titre.
	MediaID int `json:"media_id"`
	// SectionID est la catégorie où le titre est rangé, 0 hors catégorie ;
	// Position, sa place dans l'ordre choisi à la main, la plus petite en tête.
	SectionID int `json:"section_id"`
	Position  int `json:"position"`
	// Watched : le compte qui lit a vu ce titre (un film terminé, une série dont
	// chaque épisode présent l'est). Toujours faux pour un titre que le serveur
	// n'a pas. Rempli par le détail d'une liste seulement (ADR-0159).
	Watched bool `json:"watched"`
	// EpisodesWatched et EpisodesTotal disent où le compte en est d'une série :
	// combien de ses épisodes présents sur le disque il a terminés, sur combien.
	// NextEpisodeSeason et NextEpisodeNumber nomment le premier qu'il lui reste à
	// voir (0 quand il a tout vu). Absents pour un film et pour une série que le
	// serveur n'a pas ; remplis par le détail d'une liste seulement.
	EpisodesWatched   int `json:"episodes_watched,omitempty"`
	EpisodesTotal     int `json:"episodes_total,omitempty"`
	NextEpisodeSeason int `json:"next_episode_season,omitempty"`
	NextEpisodeNumber int `json:"next_episode_number,omitempty"`
	// Media est cette fiche, avec la progression du compte qui lit la liste.
	Media *HomeMediaItem `json:"media,omitempty"`
}

// Ce qu'un invité peut faire d'une liste (ADR-0129).
const (
	// WatchListRoleEditor : il y ajoute et en retire des titres.
	WatchListRoleEditor = "editor"
	// WatchListRoleViewer : il la voit, même privée, sans la modifier.
	WatchListRoleViewer = "viewer"
)

// WatchListMember est un compte du serveur, tel qu'une liste le montre : ses
// invités, et ceux qu'on peut inviter.
type WatchListMember struct {
	ID       int    `json:"id"`
	Username string `json:"username"`
	Avatar   string `json:"avatar"`
	// Role est WatchListRoleEditor ou WatchListRoleViewer pour un invité ;
	// absent pour un compte qu'on peut inviter.
	Role string `json:"role,omitempty"`
}

// WatchListSection est une catégorie d'une liste (« Phase 1 »), dans l'ordre
// que ses auteurs ont choisi : la plus petite Position en tête.
type WatchListSection struct {
	ID       int    `json:"id"`
	Name     string `json:"name"`
	Position int    `json:"position"`
}

// WatchListDetail est une liste et son contenu, du plus récent ajout au plus
// ancien, avec ses catégories dans leur ordre et les comptes invités à la
// modifier.
type WatchListDetail struct {
	WatchList
	Items    []WatchListItem    `json:"items"`
	Sections []WatchListSection `json:"sections"`
	Members  []WatchListMember  `json:"members"`
}

// WatchListsResponse range les listes du compte et celles que les autres
// partagent.
type WatchListsResponse struct {
	Mine   []WatchList `json:"mine"`
	Shared []WatchList `json:"shared"`
}

// WatchListBatch est ce qu'un ajout groupé a créé : les titres entrés dans la
// liste et les catégories nouvelles. C'est ce qu'une annulation renvoie tel
// quel pour le défaire.
type WatchListBatch struct {
	ItemIDs    []int `json:"item_ids"`
	SectionIDs []int `json:"section_ids"`
	// Replaced : les séries entières que l'ajout a retirées parce qu'il en
	// rangeait des saisons ("replace_series"). L'annulation les remet.
	Replaced []WatchListReplaced `json:"replaced,omitempty"`
}

// WatchListReplaced est une série retirée d'une liste par l'ajout de ses
// saisons : ce qu'il faut pour la remettre à sa place.
type WatchListReplaced struct {
	MediaType string `json:"media_type"`
	TMDBID    int    `json:"tmdb_id"`
	// MediaID est la fiche du serveur sous laquelle elle était rangée, 0 pour
	// un titre du catalogue.
	MediaID     int    `json:"media_id"`
	Title       string `json:"title"`
	PosterPath  string `json:"poster_path"`
	ReleaseDate string `json:"release_date"`
	SectionID   int    `json:"section_id"`
	Position    int    `json:"position"`
}

// WatchListSeason est une saison d'une série qu'on peut ranger dans une liste
// (GET /api/list-seasons).
type WatchListSeason struct {
	SeasonNumber int    `json:"season_number"`
	Name         string `json:"name"`
	EpisodeCount int    `json:"episode_count"`
	// AirDate est la date de première diffusion ("2023-10-05"), vide quand
	// TMDB ne la donne pas.
	AirDate string `json:"air_date"`
	// OnServer : le serveur a au moins un épisode de cette saison.
	OnServer bool `json:"on_server"`
}

// WatchListSeasons est la réponse de GET /api/list-seasons.
type WatchListSeasons struct {
	Seasons []WatchListSeason `json:"seasons"`
}

// Ce qu'une demande groupée a fait d'un titre d'une liste.
const (
	// ListRequestRequested : la demande est partie chez le compagnon.
	ListRequestRequested = "requested"
	// ListRequestAlready : le titre était déjà demandé.
	ListRequestAlready = "already_requested"
	// ListRequestAvailable : le titre est déjà là, rien n'est parti.
	ListRequestAvailable = "available"
	// ListRequestFailed : la demande n'a pas pu partir ; Error dit pourquoi.
	ListRequestFailed = "failed"
)

// WatchListRequestResult est le récapitulatif d'une demande groupée des titres
// d'une liste (POST /api/lists/:id/request) : les comptes par issue, puis
// l'issue de chaque titre dans l'ordre de la liste.
type WatchListRequestResult struct {
	Requested        int                       `json:"requested"`
	AlreadyRequested int                       `json:"already_requested"`
	Available        int                       `json:"available"`
	Failed           int                       `json:"failed"`
	Items            []WatchListRequestOutcome `json:"items"`
}

// WatchListRequestOutcome est l'issue d'un titre : une des valeurs
// ListRequest*, et pour un échec le message à montrer.
type WatchListRequestOutcome struct {
	ItemID    int    `json:"item_id"`
	MediaType string `json:"media_type"`
	TMDBID    int    `json:"tmdb_id"`
	Title     string `json:"title"`
	Outcome   string `json:"outcome"`
	Error     string `json:"error,omitempty"`
}
