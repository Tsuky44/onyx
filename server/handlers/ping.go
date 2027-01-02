package handlers

import (
	"encoding/json"
	"net/http"

	"project-player/server/buildinfo"
	"project-player/server/config"

	"github.com/julienschmidt/httprouter"
)

// Les capacités que ce serveur annonce sur /api/ping.
//
// Une app ne sait pas quel serveur elle a en face : la médiathèque peut être
// servie par plusieurs, de versions différentes (ADR-0013). Jusqu'ici elle
// devinait — une route qui répond 404, une réponse rendue trop vite pour avoir
// été tenue. Chaque comportement que l'app doit pouvoir distinguer reçoit ici
// un nom, ajouté le jour où le serveur l'acquiert et jamais retiré ensuite.
const (
	// Les routes de lecture exigent un ticket (ADR-0038).
	CapabilityPlaybackTickets = "playback_tickets"
	// GET /api/progress/revision?since=… tient la requête jusqu'au changement.
	CapabilityProgressLongPoll = "progress_long_poll"
	// Les fiches suivent Accept-Language (ADR-0049).
	CapabilityMediaLanguage = "media_language"
	// Un épisode quitté dans son générique compte comme vu, décidé ici.
	CapabilityWatchedByCredits = "watched_by_credits"
	// GET /api/libraries existe, et /api/movies comme /api/shows acceptent
	// ?library= (ADR-0058).
	CapabilityLibraries = "libraries"
	// GET /api/me/announcement existe : le message de l'administrateur à tous
	// les comptes (ADR-0069).
	CapabilityAnnouncements = "announcements"
	// GET /api/media/:id/images/posters et PUT|DELETE /api/media/:id/poster
	// existent (ADR-0068).
	CapabilityPosterPicker = "poster_picker"
	// /api/lists existe : « à regarder plus tard » et les listes du compte,
	// partagées ou non (ADR-0070).
	CapabilityWatchLists = "watch_lists"
	// PUT|DELETE /api/lists/:id/members/:user et GET /api/list-people existent :
	// le propriétaire d'une liste invite des comptes à la remplir (ADR-0127).
	CapabilityWatchListMembers = "watch_list_members"
	// PUT /api/lists/:id/members/:user accepte {"role": "viewer"} : un invité
	// peut seulement voir une liste, même privée (ADR-0129).
	CapabilityWatchListMemberRoles = "watch_list_member_roles"
	// /api/lists/:id/sections et PUT /api/lists/:id/items existent : une liste
	// se range par catégories et dans un ordre choisi à la main (ADR
	// 2026-12-06-fytroz-les-listes-se-rangent-par-categories).
	CapabilityWatchListSections = "watch_list_sections"
	// GET /api/list-assistant, POST /api/lists/:id/assistant et
	// POST /api/lists/:id/batch (avec /undo) existent : un assistant propose
	// des titres pour une liste, et une proposition y entre d'un seul geste (ADR
	// 2026-12-07-fytroz-un-assistant-compose-une-liste). La capacité dit que
	// le serveur sait le faire ; GET /api/list-assistant dit s'il est réglé et
	// ouvert à ce compte.
	CapabilityListAssistant = "list_assistant"
	// Un élément de liste peut être une saison d'une série (season_number à
	// l'ajout, dans un lot et dans une proposition de l'assistant), et
	// GET /api/list-seasons liste celles d'une série (ADR
	// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
	CapabilityWatchListSeasons = "watch_list_seasons"
	// POST /api/assistant/recommendations existe : l'assistant recommande quoi
	// regarder, sur le serveur ou à demander (ADR
	// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder). Il s'ouvre aux
	// mêmes comptes que l'assistant de liste : GET /api/list-assistant.
	CapabilityRecommendations = "assistant_recommendations"
	// POST /api/settings/mediahub/test existe : le serveur vérifie lui-même
	// qu'il joint OnyxHub (ADR-0072).
	CapabilityMediaHubLinkTest = "mediahub_link_test"
	// GET /api/library/tmdb-index existe, et l'app web ouvre une fiche depuis
	// ?movie=ID ou ?show=ID (ADR-0073).
	CapabilityLibraryTMDBIndex = "library_tmdb_index"
	// GET /api/library/shows/:tmdb/episodes rend les épisodes lisibles d'une série par
	// identifiant TMDB (ADR-0082).
	CapabilityLibraryShowEpisodes = "library_show_episodes"
	// GET /api/requests/mine relaie les demandes du compte chez OnyxHub (ADR-0073).
	CapabilityMyRequests = "my_requests"
	// POST /api/integrations/onyxhub/imported avance l'indexation d'un import
	// annoncé par OnyxHub (ADR-0074).
	CapabilityOnyxHubImportSignal = "onyxhub_import_signal"
	// GET /api/requests/access et /api/requests/all, POST
	// /api/requests/moderation existent, et « mes demandes » vient en lots
	// avec leurs saisons, raisons et motifs de refus (ADR-0089).
	CapabilityMediaHubRequests = "mediahub_requests"
	// POST /api/integrations/mediahub/events reçoit les évènements signés de
	// MediaHub (ADR-0089).
	CapabilityMediaHubEvents = "mediahub_events"
	// PUT /api/me/avatar, POST /api/me/avatar/photo et
	// GET /api/users/:id/avatar existent : l'image de profil (ADR-0078).
	CapabilityAvatars = "avatars"
	// POST /api/integrations/mediahub/sso tire le code qui ouvre MediaHub
	// déjà connecté (ADR-0090).
	CapabilityMediaHubSSO = "mediahub_sso"
	// GET /api/integrations/mediahub/users, /movies, /shows et /link
	// s'ouvrent avec la clé d'intégration : MediaHub n'a plus besoin d'une
	// session d'administrateur Onyx (ADR-0102).
	CapabilityMediaHubDirectory = "mediahub_directory"
	// GET /api/integrations/mediahub/storage, GET|DELETE …/storage/:id : le
	// gestionnaire de stockage de MediaHub sur Onyx (ADR-0114).
	CapabilityMediaHubStorage = "mediahub_storage"
	// Le compagnon de demandes se choisit : MediaHub, Overseerr ou Jellyseerr
	// (request_service dans les réglages et le test de liaison, ADR-0136).
	CapabilityRequestServices = "request_services"
	// Une séance « Regarder ensemble » invite les comptes qui ont Onyx ouvert,
	// et l'app attend ses invitations (/api/me/watch-party-invites, ADR-0148).
	CapabilityWatchPartyInvites = "watch_party_invites"
	// GET /api/fs/browse, POST /api/settings/tmdb/test, GET /api/setup/state et
	// POST /api/setup/complete existent : l'assistant du premier lancement
	// (ADR-0164).
	CapabilitySetupWizard = "setup_wizard"
	// /api/v1/stream/:id/start comprend auto=1 : en Auto, le serveur peut
	// descendre le barreau que sa machine ne tient pas, et la réponse dit le
	// barreau servi, celui demandé et capacity_warning. Sans auto=1, le
	// barreau demandé est toujours servi (budget et admission, phase 3 de
	// docs/transcodage-adaptatif.md).
	CapabilityTranscodeCapacity = "transcode_capacity"
	// GET /api/peers/suggested liste les serveurs liés mutuellement approuvés
	// par les administrateurs (nom, identifiant, adresse) pour l'ajout client.
	CapabilitySuggestedPeers = "suggested_peers"
	// GET /api/me/retro, GET /api/me/retro/:year et POST
	// /api/me/retro/:year/seen existent : le Rétro de fin d'année.
	CapabilityRetro = "retro"
	// GET /api/calendar et PUT/DELETE /api/calendar/follows/:tmdbId
	// existent : le calendrier « À venir » (ADR
	// 2026-11-27-tsuky-calendrier-sorties-serveur).
	CapabilityCalendar = "calendar"
	// POST /api/requests/mine/withdraw existe : chacun supprime ses propres
	// demandes, sans le droit de modérer.
	CapabilityRequestWithdraw = "request_withdraw"
	// PUT /api/me/username, PUT /api/me/profile-pin et POST
	// /api/me/profile-pin/verify existent, et le compte dit created_at et
	// profile_locked (ADR 2026-12-02-tsuky-mon-compte-et-son-profil).
	CapabilityAccountProfile = "account_profile"
	// GET /api/admin/activity/live?since=… tient la requête jusqu'à ce qu'une
	// lecture en cours change, et dit où chacune en est à l'instant de la
	// réponse (activity_live.go).
	CapabilityActivityLive = "activity_live"
	// GET /api/me/remote/devices et /inbox existent : envoyer un média sur un
	// autre appareil du compte et le piloter.
	CapabilityRemoteControl = "remote_control"
	// L'appareil publie son état (PUT /api/me/remote/state) et la
	// télécommande l'attend (GET /api/me/remote/devices/:id/state) ; les ordres
	// passer l'intro, épisode suivant, pistes, ±N s et réponse aux questions
	// existent ; la boîte écoute aussi un compte non affiché (shown=0).
	CapabilityRemoteState = "remote_state"
	// PUT /api/users/:id/child-mode et GET|PUT /api/media/:id/age existent :
	// un compte peut être un profil enfant, qui ne voit que les titres de son
	// âge (ADR 2026-12-18-fytroz-profil-enfant).
	CapabilityChildProfiles = "child_profiles"
	// PUT /api/users/:id/guardians et /api/media/:id/children existent : un
	// profil enfant a des parents, qui lui ajoutent des titres (ADR
	// 2026-12-18-fytroz-parent-d-un-profil-enfant).
	CapabilityChildGuardians = "child_guardians"
	// /api/me/children/:id, GET /api/me/screen-time et
	// PUT /api/media/:id/children/:child/hidden existent : un parent gère son
	// enfant depuis une page, avec son temps d'écran (ADR
	// 2026-12-18-fytroz-la-page-de-l-enfant).
	CapabilityChildPage = "child_page"
	// GET, PUT et DELETE /api/me/push existent : le serveur envoie des
	// notifications instantanées (ADR
	// 2026-12-24-tsuky-notifications-web-push-et-relais-iphone). Absente quand
	// PUSH_NOTIFICATIONS les coupe.
	CapabilityPush = "push"
	// GET /api/me/notifications et ses réglages, /api/notification-groups : la
	// cloche du serveur et les groupes de notifications (ADR
	// 2026-12-25-fytroz-notifications-par-groupes).
	CapabilityNotificationCenter = "notification_center"
	// Un groupe de notifications est la liste de ce que ses comptes reçoivent,
	// sorte par sorte (ADR
	// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
	CapabilityNotificationKinds = "notification_kinds"
	// GET et POST /api/users/:id/password-reset existent : un administrateur
	// envoie de quoi choisir un nouveau mot de passe (ADR
	// 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe).
	CapabilityPasswordReset = "password_reset"
	// PUT /api/me/push/live accepte le fil « downloads » : une seule carte en
	// direct sur l'iPhone, avec toutes les demandes (ADR
	// 2026-12-30-fytroz-une-seule-carte-en-direct-pour-toutes-les-demandes).
	CapabilityLiveDownloads = "live_downloads"
	// GET /api/collections?query= existe : une recherche trouve aussi les sagas.
	// POST /api/collection/:id/assistant existe aussi : l'assistant ajoute ce
	// qui entoure une saga, aux comptes que GET /api/list-assistant accepte (ADR
	// 2026-12-30-fytroz-la-saga-dans-la-recherche).
	CapabilityCollections = "collections"
	// POST /api/collection/:id/request existe : demander d'un coup les titres
	// absents d'une saga (ADR 2026-12-30-fytroz-demander-une-saga-d-un-coup).
	CapabilityCollectionRequest = "collection_request"
	// GET /api/tonight et POST /api/tonight/next existent : un film proposé
	// chaque soir (ADR 2026-12-25-fytroz-une-idee-pour-ce-soir).
	CapabilityTonight = "tonight"
	// GET /api/admin/history filtre par période, appareil, méthode, titre et
	// problème, et dit l'état de chaque lecture ; /api/admin/history-filters et
	// /api/admin/history/:id/title existent (ADR
	// 2027-01-02-fytroz-l-historique-en-fiche-et-liste).
	CapabilityHistoryDetails = "history_details"
	// GET /api/admin/activity/live dit aussi qui a l'app ouverte (online), et
	// GET /api/admin/visits rend le journal des connexions (ADR
	// 2027-01-02-fytroz-qui-est-connecte-en-ce-moment).
	CapabilityPresence = "presence"
	// Le profil par défaut des comptes qui arrivent (/api/account-defaults) et
	// les droits de plusieurs comptes d'un coup (PUT /api/account-rights), ADR
	// 2027-01-02-fytroz-un-profil-par-defaut-et-plusieurs-comptes-d-un-coup.
	CapabilityAccountRights = "account_rights"
)

type pingResponse struct {
	Status  string `json:"status"`
	Message string `json:"message"`
	// PlaybackTicketVersion précède les capacités : les apps déjà publiées
	// lisent cette clé pour savoir si la lecture exige un ticket. Elle reste.
	PlaybackTicketVersion int      `json:"playback_ticket_version"`
	Version               string   `json:"version"`
	Capabilities          []string `json:"capabilities"`
}

func pingPayload() pingResponse {
	ping := pingResponse{
		Status:                "ok",
		Message:               "Project Player Server is running",
		PlaybackTicketVersion: 1,
		Version:               buildinfo.Version,
		Capabilities: []string{
			CapabilityPlaybackTickets,
			CapabilityProgressLongPoll,
			CapabilityMediaLanguage,
			CapabilityWatchedByCredits,
			CapabilityLibraries,
			CapabilityAnnouncements,
			CapabilityPosterPicker,
			CapabilityWatchLists,
			CapabilityWatchListMembers,
			CapabilityWatchListMemberRoles,
			CapabilityWatchListSections,
			CapabilityListAssistant,
			CapabilityWatchListSeasons,
			CapabilityRecommendations,
			CapabilityMediaHubLinkTest,
			CapabilityLibraryTMDBIndex,
			CapabilityLibraryShowEpisodes,
			CapabilityMyRequests,
			CapabilityOnyxHubImportSignal,
			CapabilityAvatars,
			CapabilityMediaHubRequests,
			CapabilityMediaHubEvents,
			CapabilityMediaHubSSO,
			CapabilityMediaHubDirectory,
			CapabilityMediaHubStorage,
			CapabilityRequestServices,
			CapabilityWatchPartyInvites,
			CapabilitySetupWizard,
			CapabilityTranscodeCapacity,
			CapabilitySuggestedPeers,
			CapabilityRetro,
			CapabilityCalendar,
			CapabilityRequestWithdraw,
			CapabilityAccountProfile,
			CapabilityActivityLive,
			CapabilityRemoteControl,
			CapabilityRemoteState,
			CapabilityChildProfiles,
			CapabilityChildGuardians,
			CapabilityChildPage,
			CapabilityTonight,
			CapabilityNotificationCenter,
			CapabilityNotificationKinds,
			CapabilityPasswordReset,
			CapabilityLiveDownloads,
			CapabilityCollections,
			CapabilityCollectionRequest,
			CapabilityHistoryDetails,
			CapabilityPresence,
			CapabilityAccountRights,
		},
	}
	if config.PushEnabled() {
		ping.Capabilities = append(ping.Capabilities, CapabilityPush)
	}
	return ping
}

// Ping dit que le serveur répond, quelle version il est et ce qu'il sait
// faire (GET /api/ping). Publique : c'est ce qu'une app interroge avant d'avoir
// un compte, et elle n'expose rien de la médiathèque.
func Ping(w http.ResponseWriter, _ *http.Request, _ httprouter.Params) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(pingPayload())
}
