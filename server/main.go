package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"project-player/server/buildinfo"
	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/devline"
	"project-player/server/handlers"
	"project-player/server/i18n"
	"project-player/server/indexer"
	"project-player/server/libraries"
	"project-player/server/logging"
	"project-player/server/middleware"
	"project-player/server/models"
	"project-player/server/releasedl"
	"project-player/server/streaming"
	"project-player/server/webui"

	"github.com/julienschmidt/httprouter"
)

func main() {
	port := flag.String("port", "8080", "Port to run the server on")
	dbPath := flag.String("db", "./data/player.db", "Path to SQLite database file")
	scanOnStartup := flag.Bool("scan-startup", true, "Trigger a media scan on startup")
	flag.Parse()
	logging.Setup()

	log.Println("Starting Project Player Media Server...")

	// Resolve database path
	absDbPath, err := filepath.Abs(*dbPath)
	if err != nil {
		log.Fatalf("Failed to resolve database path: %v", err)
	}

	// Initialize database
	db, err := database.InitDB(absDbPath)
	if err != nil {
		log.Fatalf("Failed to initialize database: %v", err)
	}
	defer db.Close()
	config.LoadCache()

	// Les installeurs de l'app viennent de la Release de la version du serveur
	// (ADR-0062), gardés à côté de la base. Une image de test n'a pas de Release
	// à elle : elle suit aussi les préversions. RELEASE_REPO=off les coupe, pour
	// un serveur sans accès à GitHub.
	if repo := strings.TrimSpace(os.Getenv("RELEASE_REPO")); repo != "off" {
		source := releasedl.New(releasedl.Config{
			Version:     buildinfo.Version,
			Prereleases: buildinfo.TestImage(),
			Repo:        repo,
			CacheDir:    filepath.Join(filepath.Dir(absDbPath), "release-cache"),
			Prefetch:    handlers.UpdaterInstaller,
		})
		source.Warm()
		handlers.SetReleaseSource(source)
	}

	if err := handlers.InitStream(); err != nil {
		log.Fatalf("Failed to initialize stream handler: %v", err)
	}

	// Un serveur sans compte annonce son code d'installation : l'inscription
	// du propriétaire depuis Internet le demande.
	handlers.AnnounceSetupCode()

	// Expired login tokens used to live forever. Sweep them in the background;
	// RequireAuth rejects them on read either way.
	handlers.StartSessionReaper()

	// Unclaimed TV pairing codes are short-lived; sweep the dead rows.
	handlers.StartDevicePairingReaper()
	handlers.StartAccessRequestReaper()
	// L'avancement des spectateurs d'un lien expiré ne servira plus.
	handlers.StartShareProgressReaper()
	playbackContext, stopPlaybackReaper := context.WithCancel(context.Background())
	defer stopPlaybackReaper()
	startBackground(playbackContext, filepath.Dir(absDbPath))

	// Initialize router
	router := httprouter.New()

	// Global middleware: CORS on the outside, then the language of the error
	// messages (ADR-0138), the body limit, and gzip for the JSON API.
	handler := i18n.Middleware(middleware.LimitBodies(middleware.Gzip(router)))
	corsRouter := setupCORS(handler)

	// Base API route
	router.GET("/api/ping", handlers.Ping)

	// Intro/outro inspection and forced re-detection. These were open to anyone
	// "for easier debugging", which made detect-show a free way for an
	// unauthenticated caller to pin the CPU: it runs ffprobe over every episode
	// of a season. They read and rewrite library metadata, so manage_library is
	// the permission that matches what they do.
	router.GET("/api/debug/intro-outro", handlers.RequirePermission(models.PermManageLibrary, handlers.DebugIntroOutro))
	router.POST("/api/debug/detect-show/:id", handlers.RequirePermission(models.PermManageLibrary, handlers.DetectShowIntroOutro))

	// 1. Authentication Routes
	// Register is not open sign-up: it only succeeds on a pristine server (that
	// account becomes the owner) or with a valid invitation token.
	router.POST("/api/auth/register", handlers.RateLimited(handlers.SignupLimiter, handlers.Register))
	router.GET("/api/auth/state", handlers.GetAuthState)
	router.POST("/api/auth/login", handlers.RateLimited(handlers.LoginLimiter, handlers.Login))
	router.POST("/api/auth/logout", handlers.Logout)
	router.GET("/api/auth/me", handlers.RequireAuth(handlers.Me))
	router.POST("/api/playback/tickets", handlers.RequireAuth(handlers.CreatePlaybackTicket))
	router.PUT("/api/playback/tickets", handlers.RequireAuth(handlers.UpdatePlaybackTicket))
	router.DELETE("/api/playback/tickets", handlers.RequireAuth(handlers.UpdatePlaybackTicket))
	router.POST("/api/auth/password", handlers.RequireAuth(handlers.ChangePassword))
	// Supprimer son propre compte : la session suffit pour demander, le mot de
	// passe est revérifié dans le handler, et le propriétaire est refusé.
	router.POST("/api/auth/account/delete", handlers.RequireAuth(handlers.DeleteOwnAccount))
	// Mot de passe oublié : publiques, la personne ne peut plus se connecter.
	// Elles n'acceptent qu'un jeton de trente minutes ouvert par un administrateur.
	router.POST("/api/auth/password-reset/check", handlers.RateLimited(handlers.LoginLimiter, handlers.CheckPasswordReset))
	router.POST("/api/auth/password-reset", handlers.RateLimited(handlers.LoginLimiter, handlers.CompletePasswordReset))
	// Validation en deux étapes (ADR-0041). otp/login est publique comme
	// login : elle n'accepte qu'un jeton d'étape qu'un mot de passe correct a
	// obtenu, et elle ne révèle rien d'autre que « code juste ou non ».
	router.POST("/api/auth/otp/login", handlers.RateLimited(handlers.LoginLimiter, handlers.VerifyLoginOTP))
	router.GET("/api/auth/otp", handlers.RequireAuth(handlers.GetOTPStatus))
	router.POST("/api/auth/otp/setup", handlers.RequireAuth(handlers.StartOTPSetup))
	router.POST("/api/auth/otp/enable", handlers.RequireAuth(handlers.EnableOTP))
	router.POST("/api/auth/otp/disable", handlers.RequireAuth(handlers.DisableOTP))
	router.POST("/api/auth/otp/recovery-codes", handlers.RequireAuth(handlers.RegenerateOTPRecoveryCodes))

	// TV pairing (RFC 8628-shaped device flow). start/poll are unauthenticated
	// because the caller is a television that has no account yet; both only ever
	// speak in random codes, and nothing is minted until a signed-in phone
	// approves. approve/deny run as the user whose account the TV inherits.
	router.POST("/api/auth/device/start", handlers.RateLimited(handlers.SignupLimiter, handlers.StartDevicePairing))
	router.POST("/api/auth/device/poll", handlers.RateLimited(handlers.PollLimiter, handlers.PollDevicePairing))
	router.GET("/api/auth/device/pending", handlers.RequireAuth(handlers.LookupDevicePairing))
	router.POST("/api/auth/device/approve", handlers.RequireAuth(handlers.ApproveDevicePairing))
	router.POST("/api/auth/device/deny", handlers.RequireAuth(handlers.DenyDevicePairing))
	// Direct linking: the phone mints a session for a television that never
	// reached this server, and delivers it over the local network itself.
	router.POST("/api/auth/device/session", handlers.RequireAuth(handlers.CreateDeviceSession))

	// Demandes d'accès : le pendant tiré de l'invitation. request/poll sont
	// ouvertes parce que le demandeur n'a pas de compte ici — c'est tout
	// l'objet — et ne parlent qu'en codes aléatoires ; rien n'est créé tant
	// qu'un administrateur n'a pas approuvé. Voir ADR-0013.
	router.POST("/api/auth/access/request", handlers.RateLimited(handlers.SignupLimiter, handlers.RequestAccess))
	router.POST("/api/auth/access/poll", handlers.RateLimited(handlers.PollLimiter, handlers.PollAccessRequest))

	// User administration & invitations (lot A).
	router.GET("/api/users", handlers.RequirePermission(models.PermManageUsers, handlers.ListUsers))
	router.PUT("/api/users/:id/permissions", handlers.RequirePermission(models.PermManageUsers, handlers.UpdateUserPermissions))
	router.POST("/api/users/:id/password", handlers.RequirePermission(models.PermManageUsers, handlers.ResetUserPassword))
	router.GET("/api/users/:id/password-reset", handlers.RequirePermission(models.PermManageUsers, handlers.GetPasswordResetPhones))
	router.POST("/api/users/:id/password-reset", handlers.RequirePermission(models.PermManageUsers, handlers.CreatePasswordReset))
	router.DELETE("/api/users/:id/otp", handlers.RequirePermission(models.PermManageUsers, handlers.ResetUserOTP))
	router.DELETE("/api/users/:id", handlers.RequirePermission(models.PermManageUsers, handlers.DeleteUser))
	// Faire d'un compte un profil enfant, ou lui rendre ses droits (ADR
	// 2026-12-18-fytroz-profil-enfant) : c'est changer ce qu'il peut faire,
	// donc manage_users comme ses permissions. L'enfant n'a aucun droit et ne
	// peut pas s'en défaire.
	router.PUT("/api/users/:id/child-mode", handlers.RequirePermission(models.PermManageUsers, handlers.SetChildMode))
	// Qui sont ses parents décide de qui peut lui ouvrir un titre : même garde.
	router.PUT("/api/users/:id/guardians", handlers.RequirePermission(models.PermManageUsers, handlers.SetChildGuardians))
	router.PUT("/api/users/:id/tonight", handlers.RequirePermission(models.PermManageUsers, handlers.SetUserTonight))
	// Ownership transfer is owner-only; the handler checks that itself.
	router.POST("/api/users/:id/transfer-ownership", handlers.RequirePermission(models.PermManageUsers, handlers.TransferOwnership))

	// Invitations: invite_users is enough. Holding manage_users widens the list
	// from "my links" to "every link", inside the handlers.
	invitePerms := []models.Permission{models.PermInviteUsers, models.PermManageUsers}
	router.GET("/api/invitations", handlers.RequireAnyPermission(invitePerms, handlers.ListInvitations))
	router.POST("/api/invitations", handlers.RequireAnyPermission(invitePerms, handlers.CreateInvitation))
	router.DELETE("/api/invitations/:token", handlers.RequireAnyPermission(invitePerms, handlers.RevokeInvitation))

	// Accepter une demande, c'est ce que fait déjà un lien d'invitation, donc
	// invite_users suffit — et le gabarit borne ce que cela accorde, exactement
	// comme pour un lien.
	router.GET("/api/access-requests", handlers.RequireAnyPermission(invitePerms, handlers.ListAccessRequests))
	router.POST("/api/access-requests/:id/approve", handlers.RequireAnyPermission(invitePerms, handlers.ApproveAccessRequest))
	router.POST("/api/access-requests/:id/deny", handlers.RequireAnyPermission(invitePerms, handlers.DenyAccessRequest))

	// Settings (MediaHub, TMDB, OTP policy). Writing rewrites API keys, so it
	// needs manage_settings; GET is gated too, since no other screen consumes
	// the snapshot.
	router.GET("/api/settings", handlers.RequirePermission(models.PermManageSettings, handlers.GetSettings))
	router.PUT("/api/settings", handlers.RequirePermission(models.PermManageSettings, handlers.UpdateSettings))
	// Le test de la liaison avec OnyxHub (ADR-0072) fait appeler au serveur une
	// adresse saisie et y présente la clé : manage_settings, comme l'écriture.
	router.POST("/api/settings/mediahub/test", handlers.RequirePermission(models.PermManageSettings, handlers.TestMediaHubLink))
	// Le test de la clé TMDB (ADR-0164) fait appeler TMDB au serveur avec une
	// clé saisie : manage_settings, comme l'écriture de cette clé.
	router.POST("/api/settings/tmdb/test", handlers.RequirePermission(models.PermManageSettings, handlers.TestTMDBKey))
	// Le test de l'assistant de liste fait appeler au serveur un fournisseur de
	// modèles avec une clé saisie : manage_settings, comme l'écriture de la clé.
	router.POST("/api/settings/list-assistant/test", handlers.RequirePermission(models.PermManageSettings, handlers.TestListAssistant))
	// La liste des modèles d'un service, lue avec sa clé enregistrée : même
	// accès que le test.
	router.GET("/api/settings/list-assistant/models", handlers.RequirePermission(models.PermManageSettings, handlers.ListAssistantModels))
	// L'état en direct des services de l'assistant : qui répond, qui se
	// repose. Rien de secret, mais c'est la page des réglages : manage_settings.
	router.GET("/api/settings/list-assistant/status", handlers.RequirePermission(models.PermManageSettings, handlers.GetListAssistantStatus))

	// L'assistant du premier lancement (ADR-0164) : où en est l'installation,
	// et « c'est terminé ». Elles ne montrent que des booléens et des
	// comptes, mais c'est l'administration du serveur : manage_settings.
	router.GET("/api/setup/state", handlers.RequirePermission(models.PermManageSettings, handlers.GetSetupState))
	router.POST("/api/setup/complete", handlers.RequirePermission(models.PermManageSettings, handlers.CompleteSetup))

	// Le message aux utilisateurs (ADR-0069). L'écrire parle à tous les comptes
	// du serveur : c'est manage_settings, comme le reste des réglages. Chaque
	// compte ne lit et ne ferme que ce qui lui reste à voir.
	router.GET("/api/announcement", handlers.RequirePermission(models.PermManageSettings, handlers.GetAnnouncement))
	router.PUT("/api/announcement", handlers.RequirePermission(models.PermManageSettings, handlers.PublishAnnouncement))
	router.DELETE("/api/announcement", handlers.RequirePermission(models.PermManageSettings, handlers.ClearAnnouncement))
	router.GET("/api/me/announcement", handlers.RequireAuth(handlers.GetPendingAnnouncement))
	router.POST("/api/me/announcement/seen", handlers.RequireAuth(handlers.MarkAnnouncementSeen))

	// Bibliothèques (ADR-0058). La liste est lue par tout compte : ce sont les
	// onglets de l'app, et elle n'y montre que des noms — le dossier n'est
	// joint que pour manage_settings. Créer, repointer ou supprimer une
	// bibliothèque fait lire un autre dossier du disque au serveur : c'est
	// manage_settings, comme l'étaient les deux chemins de /api/settings.
	router.GET("/api/libraries", handlers.RequireAuth(handlers.ListLibraries))
	// Les dossiers que le conteneur monte, pour préremplir une bibliothèque
	// (ADR-0155) : c'est le plan du disque du serveur, réservé à qui peut en
	// créer une.
	router.GET("/api/libraries/folders", handlers.RequirePermission(models.PermManageSettings, handlers.ListLibraryFolders))
	// L'explorateur de dossiers de l'assistant (ADR-0164) : le même plan du
	// disque, descendu dossier par dossier mais confiné à /media. Même droit.
	router.GET("/api/fs/browse", handlers.RequirePermission(models.PermManageSettings, handlers.BrowseFolders))
	router.POST("/api/libraries", handlers.RequirePermission(models.PermManageSettings, handlers.CreateLibrary))
	router.PUT("/api/libraries/:id", handlers.RequirePermission(models.PermManageSettings, handlers.UpdateLibrary))
	router.DELETE("/api/libraries/:id", handlers.RequirePermission(models.PermManageSettings, handlers.DeleteLibrary))

	// Listes du compte (ADR-0070) : « à regarder plus tard » et les siennes.
	// Tout compte en a ; chacun n'écrit que dans les siennes, et ne lit d'un
	// autre que ce qu'il a choisi de partager — le package watchlists tranche.
	router.GET("/api/lists", handlers.RequireAuth(handlers.ListWatchLists))
	router.POST("/api/assistant/recommendations", handlers.RequireAuth(handlers.AskRecommendations))
	router.GET("/api/list-seasons", handlers.RequireAuth(handlers.ListWatchListSeasons))
	router.POST("/api/lists", handlers.RequireAuth(handlers.CreateWatchList))
	router.GET("/api/lists/:id", handlers.RequireAuth(handlers.GetWatchList))
	router.PUT("/api/lists/:id", handlers.RequireAuth(handlers.UpdateWatchList))
	router.DELETE("/api/lists/:id", handlers.RequireAuth(handlers.DeleteWatchList))
	router.POST("/api/lists/:id/items", handlers.RequireAuth(handlers.AddWatchListItem))
	router.DELETE("/api/lists/:id/items/:item", handlers.RequireAuth(handlers.RemoveWatchListItem))
	// Catégories et ordre d'une liste : qui peut la remplir la range, le
	// package tranche là aussi.
	router.PUT("/api/lists/:id/items", handlers.RequireAuth(handlers.ArrangeWatchListItems))
	router.POST("/api/lists/:id/sections", handlers.RequireAuth(handlers.CreateWatchListSection))
	router.PUT("/api/lists/:id/sections", handlers.RequireAuth(handlers.OrderWatchListSections))
	router.PUT("/api/lists/:id/sections/:section", handlers.RequireAuth(handlers.RenameWatchListSection))
	router.DELETE("/api/lists/:id/sections/:section", handlers.RequireAuth(handlers.DeleteWatchListSection))
	router.GET("/api/list-people", handlers.RequireAuth(handlers.ListWatchListPeople))
	router.PUT("/api/lists/:id/members/:user", handlers.RequireAuth(handlers.AddWatchListMember))
	router.DELETE("/api/lists/:id/members/:user", handlers.RequireAuth(handlers.RemoveWatchListMember))
	// L'assistant de liste et l'ajout groupé (ADR
	// 2026-12-07-fytroz-un-assistant-compose-une-liste). Tout compte connecté :
	// c'est le réglage de l'assistant qui dit à qui il répond, et le package
	// watchlists qui dit quelle liste se remplit. Une demande appelle un
	// fournisseur avec la clé du serveur : la limite par personne et par jour
	// la borne.
	router.GET("/api/list-assistant", handlers.RequireAuth(handlers.GetListAssistantAccess))
	router.POST("/api/lists/:id/assistant", handlers.RequireAuth(handlers.AskListAssistant))
	router.POST("/api/lists/:id/batch", handlers.RefuseChild(handlers.AddWatchListBatch))
	router.POST("/api/lists/:id/batch/undo", handlers.RequireAuth(handlers.UndoWatchListBatch))
	// Demander d'un coup les titres d'une liste (ADR
	// 2026-12-08-fytroz-demander-une-liste-d-un-coup) : même droit que demander
	// un titre du catalogue, sur une liste que le compte voit. Le compagnon juge
	// encore chaque demande.
	router.POST("/api/lists/:id/request", handlers.RequirePermission(models.PermRequestMedia, handlers.RequestWatchListTitles))

	// Réglages de lecture du compte (saut d'intro, langue audio), partagés par
	// tous ses appareils. Chacun ne lit et n'écrit que les siens. Voir ADR-0043.
	// L'image de profil (ADR-0078) : chacun change la sienne. La photo d'un
	// compte se lit avec n'importe quelle session du serveur — une séance
	// commune ou « Qui regarde ? » affichent celle des autres —, jamais sans.
	router.PUT("/api/me/avatar", handlers.RequireAuth(handlers.SetMyAvatar))
	// Les notifications de l'appareil : chaque session n'abonne qu'elle-même.
	router.GET("/api/me/push", handlers.RequireAuth(handlers.GetPushKey))
	router.PUT("/api/me/push", handlers.RequireAuth(handlers.SavePushSubscription))
	router.DELETE("/api/me/push", handlers.RequireAuth(handlers.DeletePushSubscription))
	registerNoticeRoutes(router)
	router.POST("/api/me/avatar/photo", handlers.RequireAuth(handlers.UploadMyAvatarPhoto))
	router.GET("/api/users/:id/avatar", handlers.RequireAuth(handlers.GetUserAvatar))
	// Son nom et le code de son profil (ADR 2026-12-02-tsuky-mon-compte-et-
	// son-profil) : chacun ne change que les siens. La vérification du code
	// est bornée par adresse et, dans le handler, par compte.
	router.PUT("/api/me/username", handlers.RequireAuth(handlers.RenameMe))
	router.PUT("/api/me/profile-pin", handlers.RequireAuth(handlers.SetProfilePin))
	router.POST("/api/me/profile-pin/verify", handlers.RateLimited(handlers.LoginLimiter, handlers.RequireAuth(handlers.VerifyProfilePin)))
	router.GET("/api/me/playback-preferences", handlers.RequireAuth(handlers.GetPlaybackPreferences))
	router.PUT("/api/me/playback-preferences", handlers.RequireAuth(handlers.UpdatePlaybackPreferences))

	// 2. Dashboard & Progress Routes
	router.GET("/api/home", handlers.RequireAuth(handlers.Home))
	// « Une idée pour ce soir » : chacun la sienne, bornée à ce qu'il peut voir.
	router.GET("/api/tonight", handlers.RequireAuth(handlers.GetTonight))
	router.POST("/api/tonight/next", handlers.RequireAuth(handlers.NextTonight))
	router.PUT("/api/me/tonight", handlers.RequireAuth(handlers.SetMyTonight))
	router.GET("/api/media-identities", handlers.RequireAuth(handlers.GetMediaIdentities))
	router.POST("/api/media-resolve", handlers.RequireAuth(handlers.ResolveMedia))
	// Ce que la bibliothèque a, par identifiant TMDB, pour OnyxHub (ADR-0073) :
	// tout compte voit déjà toute la bibliothèque, RequireAuth suffit.
	router.GET("/api/library/tmdb-index", handlers.RequireAuth(handlers.GetLibraryTMDBIndex))
	router.GET("/api/library/shows/:tmdb/episodes", handlers.RequireAuth(handlers.GetLibraryShowEpisodes))
	router.GET("/api/progress/sync", handlers.RequireAuth(handlers.ExportProgress))
	router.POST("/api/progress/sync", handlers.RequireAuth(handlers.NotifiesProgress(handlers.ImportProgress)))

	// Un import annoncé par OnyxHub (ADR-0074). Publique côté comptes : OnyxHub
	// présente la clé d'intégration, et la route ne fait qu'avancer un parcours
	// que le moniteur ferait de toute façon. Limitée comme un sondage : les
	// webhooks d'une saison entière passent, un balayage de clés non.
	router.POST("/api/integrations/onyxhub/imported", handlers.RateLimited(handlers.PollLimiter, handlers.OnyxHubImported))
	// Les évènements de MediaHub (ADR-0089) : même raison d'être publique, mais
	// MediaHub signe en plus le corps avec la clé, et la route n'en fait pas
	// plus qu'oublier un cache et avancer le moniteur.
	router.POST("/api/integrations/mediahub/events", handlers.RateLimited(handlers.PollLimiter, handlers.MediaHubEvents))
	// Ouvrir MediaHub déjà connecté (ADR-0090) : l'app tire un code court, le
	// serveur MediaHub le rachète avec la clé d'intégration. Le rachat est
	// limité comme une connexion, puisqu'il en ouvre une chez MediaHub.
	router.POST("/api/integrations/mediahub/sso", handlers.RefuseChild(handlers.IssueMediaHubSSO))
	router.POST("/api/integrations/mediahub/sso/redeem", handlers.RateLimited(handlers.LoginLimiter, handlers.RedeemMediaHubSSO))
	// Ce que MediaHub lisait avec la session d'un administrateur Onyx
	// (ADR-0102) : la clé d'intégration suffit, puisque c'est déjà elle qui
	// fait agir MediaHub au nom de chaque compte. Les comptes, la bibliothèque
	// (avec la progression du compte d'X-Player-Id), ses totaux et l'adresse
	// de MediaHub.
	// Limitées comme un sondage : un balayage de clés ne passe pas.
	router.GET("/api/integrations/mediahub/users", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubAccounts)))
	router.GET("/api/integrations/mediahub/movies", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.GetMovies)))
	router.GET("/api/integrations/mediahub/shows", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.GetShows)))
	router.GET("/api/integrations/mediahub/counts", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubLibraryCounts)))
	router.GET("/api/integrations/mediahub/link", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.GetMediaHubLink)))
	router.PUT("/api/integrations/mediahub/link", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.UpdateMediaHubLink)))
	// Ce que la bibliothèque détient des titres que MediaHub nomme, tout ou
	// rien : il supprime une demande sur cette réponse (ADR
	// 2026-12-01-fytroz-ce-qu-onyx-detient-tout-ou-rien). Une lecture, en POST
	// parce que la liste ne tient pas dans une adresse.
	router.POST("/api/integrations/mediahub/holdings", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubHoldings)))
	// Le gestionnaire de stockage de MediaHub (ADR-0114) : tailles, dernière
	// lecture et activité par compte, et la suppression du disque, comme
	// MediaHub le fait avec Emby. La clé ouvre là une écriture : voir l'ADR.
	router.GET("/api/integrations/mediahub/storage", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubStorage)))
	router.GET("/api/integrations/mediahub/storage/:id", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubStorageDetails)))
	router.GET("/api/integrations/mediahub/storage/:id/deletable", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubCheckDeletableStorage)))
	router.DELETE("/api/integrations/mediahub/storage/:id", handlers.RateLimited(handlers.PollLimiter, handlers.RequireMediaHubKey(handlers.MediaHubDeleteStorage)))
	// Le même gestionnaire dans l'administration de l'app (ADR-0115) : la
	// liste dit qui regarde quoi et la page supprime du disque, donc tout
	// passe par delete_media, le droit de faire de la place.
	router.GET("/api/admin/storage", handlers.RequirePermission(models.PermDeleteMedia, handlers.AdminStorage))
	router.GET("/api/admin/storage/:id", handlers.RequirePermission(models.PermDeleteMedia, handlers.MediaHubStorageDetails))
	router.DELETE("/api/admin/storage/:id", handlers.RequirePermission(models.PermDeleteMedia, handlers.AdminDeleteStorage))

	// Serveurs liés (ADR-0017) : la progression passe d'un serveur à l'autre
	// sans dépendre d'une app ouverte.
	router.GET("/api/federation/info", handlers.GetFederationInfo)
	router.POST("/api/federation/claim", handlers.RateLimited(handlers.LoginLimiter, handlers.ClaimAccountLink))
	router.POST("/api/federation/approval", handlers.RequirePeer(handlers.PeerApproval))
	router.POST("/api/federation/progress", handlers.RequirePeer(handlers.PeerProgress))
	router.POST("/api/federation/unlink", handlers.RequirePeer(handlers.PeerUnlink))
	router.POST("/api/federation/forget", handlers.RequirePeer(handlers.PeerForget))
	router.GET("/api/links", handlers.RequireAuth(handlers.ListAccountLinks))
	router.POST("/api/links", handlers.RequireAuth(handlers.CreateAccountLink))
	router.POST("/api/links/code", handlers.RequireAuth(handlers.CreateLinkCode))
	router.DELETE("/api/links/:id", handlers.RequireAuth(handlers.DeleteAccountLink))
	// Serveurs mutuellement acceptés par les administrateurs : n'expose que
	// nom, identifiant et adresse publique à un utilisateur déjà connecté.
	router.GET("/api/peers/suggested", handlers.RequireAuth(handlers.ListSuggestedPeerServers))
	// Synchronisation de la progression avec un compte Emby de l'utilisateur.
	router.GET("/api/me/emby", handlers.RequireAuth(handlers.GetEmbyLink))
	router.PUT("/api/me/emby", handlers.RequireAuth(handlers.LinkEmby))
	router.DELETE("/api/me/emby", handlers.RequireAuth(handlers.UnlinkEmby))
	router.POST("/api/me/emby/sync", handlers.RequireAuth(handlers.SyncEmbyNow))
	router.GET("/api/peers", handlers.RequirePermission(models.PermManageSettings, handlers.ListPeerServers))
	router.PUT("/api/peers/:id", handlers.RequirePermission(models.PermManageSettings, handlers.UpdatePeerServer))
	router.DELETE("/api/peers/:id", handlers.RequirePermission(models.PermManageSettings, handlers.RemovePeerServer))
	router.POST("/api/peers/:id/approve", handlers.RequirePermission(models.PermManageSettings, handlers.ApprovePeerServer))
	router.GET("/api/progress", handlers.RequireAuth(handlers.GetProgress))
	router.POST("/api/progress", handlers.RequireAuth(handlers.NotifiesProgress(handlers.UpdateProgress)))
	// Attendu par les écrans ouverts pour suivre en direct ce que le compte
	// regarde ailleurs (long-poll). Chacun ne lit que son propre jeton ; les
	// routes qui écrivent la progression portent NotifiesProgress pour les
	// réveiller.
	router.GET("/api/progress/revision", handlers.RequireAuth(handlers.GetProgressRevision))
	router.POST("/api/continue-watching/hide", handlers.RequireAuth(handlers.NotifiesProgress(handlers.HideFromContinueWatching)))
	router.POST("/api/media/:id/watched", handlers.RequireVisibleMedia(handlers.NotifiesProgress(handlers.SetMediaWatched)))
	// Une saison entière d’un coup : le client envoie les épisodes, le
	// serveur tranche en une transaction.
	router.POST("/api/progress/watched", handlers.RequireAuth(handlers.NotifiesProgress(handlers.SetMediaWatchedBatch)))

	// Activité : le lecteur signale ce qu'il lit, les administrateurs voient
	// qui regarde quoi, l'historique et les statistiques. Voir activity.go.
	router.POST("/api/playing", handlers.RequireAuth(handlers.ReportPlayback))
	router.GET("/api/playing/handoff", handlers.RequireAuth(handlers.GetPlaybackHandoff))
	router.GET("/api/me/now-playing", handlers.RequireAuth(handlers.GetMyRemotePlaybacks))
	// Le journal du client pour la lecture en cours, envoyé avant son arrêt.
	router.POST("/api/playing/logs", handlers.RequireAuth(handlers.AttachPlaybackLogs))
	// Regarder ensemble : une séance partagée entre plusieurs appareils et
	// comptes, synchronisée par long-polling (handlers/watch_party.go).
	router.POST("/api/watch-parties", handlers.RequireAuth(handlers.CreateWatchParty))
	router.GET("/api/watch-parties/:code", handlers.RequireAuth(handlers.PollWatchParty))
	router.POST("/api/watch-parties/:code/join", handlers.RequireAuth(handlers.JoinWatchParty))
	router.POST("/api/watch-parties/:code/state", handlers.RequireAuth(handlers.UpdateWatchParty))
	router.POST("/api/watch-parties/:code/leave", handlers.RequireAuth(handlers.LeaveWatchParty))
	router.GET("/api/watch-parties/:code/invitees", handlers.RequireAuth(handlers.ListWatchPartyInvitees))
	router.POST("/api/watch-parties/:code/invite", handlers.RequireAuth(handlers.InviteToWatchParty))
	router.GET("/api/me/watch-party-invites", handlers.RequireAuth(handlers.PollWatchPartyInvites))
	router.POST("/api/me/watch-party-invites/:id/decline", handlers.RequireAuth(handlers.DeclineWatchPartyInvite))
	// Liens de partage publics (ADR-0037). Les créer fait lire le serveur par
	// un inconnu : c'est un droit à part, share_media.
	router.GET("/api/shares", handlers.RequirePermission(models.PermShareMedia, handlers.ListMediaShares))
	router.POST("/api/shares", handlers.RequirePermission(models.PermShareMedia, handlers.CreateMediaShare))
	router.DELETE("/api/shares/:id", handlers.RequirePermission(models.PermShareMedia, handlers.DeleteMediaShare))
	// Le visiteur du lien, sans compte. Publiques parce qu'un lien s'ouvre sans
	// compte ; elles ne parlent qu'en code aléatoire (128 bits, porté dans le
	// corps), et n'exposent que le média de ce lien. L'ouverture, qui vérifie
	// le mot de passe, a la limite de la connexion ; les autres suivent le
	// rythme d'une lecture.
	router.POST("/api/shared/info", handlers.RateLimited(handlers.PollLimiter, handlers.SharedMediaInfo))
	router.POST("/api/shared/open", handlers.RateLimited(handlers.LoginLimiter, handlers.OpenSharedMedia))
	// Vérifie aussi le mot de passe, pour lister les épisodes d'une saison ou
	// d'une série partagée : même limite que l'ouverture.
	router.POST("/api/shared/contents", handlers.RateLimited(handlers.LoginLimiter, handlers.SharedMediaContents))
	router.POST("/api/shared/renew", handlers.RateLimited(handlers.PollLimiter, handlers.RenewSharedMedia))
	router.POST("/api/shared/progress", handlers.RateLimited(handlers.PollLimiter, handlers.ReportSharedMediaProgress))
	// L'avancement d'un spectateur sous son prénom (ADR-0066) : vérifie le mot
	// de passe comme /contents, même limite.
	router.POST("/api/shared/resume", handlers.RateLimited(handlers.LoginLimiter, handlers.SharedMediaResume))
	router.POST("/api/shared/close", handlers.RateLimited(handlers.PollLimiter, handlers.CloseSharedMedia))
	router.POST("/api/shared/tracks", handlers.RateLimited(handlers.PollLimiter, handlers.SharedMediaTracks))
	// La page du lien, /share#code, est l'app web elle-même (webui, plus bas) :
	// elle ouvre le lecteur Onyx en invité. Le code reste dans le fragment.
	router.GET("/api/me/stats", handlers.RequireAuth(handlers.GetMyPlaybackStats))
	// Le Rétro de fin d'année : chacun ne lit que le sien. Sa place sur le
	// serveur n'y est qu'en agrégats (total, rang, titre le plus partagé).
	router.GET("/api/me/retro", handlers.RequireAuth(handlers.GetMyRetroStatus))
	router.GET("/api/me/retro/:year", handlers.RequireAuth(handlers.GetMyRetro))
	router.POST("/api/me/retro/:year/seen", handlers.RequireAuth(handlers.MarkMyRetroSeen))
	// Le calendrier « À venir » : chacun ne lit que ses séries (regardées,
	// suivies, demandées) et celles que la bibliothèque reçoit. Pas de
	// permission dédiée : il ne montre rien que le compte ne voie déjà, et
	// ses demandes ne remontent que s'il en a faites.
	router.GET("/api/calendar", handlers.RequireAuth(handlers.GetCalendar))
	router.PUT("/api/calendar/follows/:tmdbId", handlers.RequireAuth(handlers.FollowCalendarShow))
	router.DELETE("/api/calendar/follows/:tmdbId", handlers.RequireAuth(handlers.UnfollowCalendarShow))
	router.GET("/api/me/devices", handlers.RequireAuth(handlers.ListMyDevices))
	router.DELETE("/api/me/devices/:id", handlers.RequireAuth(handlers.RevokeMyDevice))
	// Envoyer un média sur un autre appareil et le piloter. Une simple session
	// suffit : on ne voit et on ne commande que les appareils de son compte, et
	// ceux d'un enfant dont on est un parent.
	router.GET("/api/me/remote/inbox", handlers.RequireAuth(handlers.PollRemoteInbox))
	router.GET("/api/me/remote/devices", handlers.RequireAuth(handlers.ListRemoteDevices))
	router.GET("/api/me/remote/devices/:id", handlers.RequireAuth(handlers.GetRemoteDevice))
	router.POST("/api/me/remote/devices/:id/commands", handlers.RequireAuth(handlers.SendRemoteCommand))
	// L'état que l'appareil montre à ses télécommandes : chacun ne publie que
	// le sien et n'attend que celui des appareils qu'il peut commander.
	router.PUT("/api/me/remote/state", handlers.RequireAuth(handlers.PublishRemoteState))
	router.GET("/api/me/remote/devices/:id/state", handlers.RequireAuth(handlers.WaitRemoteDeviceState))
	router.GET("/api/admin/activity", handlers.RequirePermission(models.PermManageUsers, handlers.ListNowPlaying))
	// Attendu par le tableau de bord ouvert (long-poll) : le même droit que la
	// liste, dont c'est la version en direct.
	router.GET("/api/admin/activity/live", handlers.RequirePermission(models.PermManageUsers, handlers.GetActivityLive))
	router.GET("/api/admin/history", handlers.RequirePermission(models.PermManageUsers, handlers.ListPlaybackHistory))
	router.DELETE("/api/admin/history", handlers.RequirePermission(models.PermManageUsers, handlers.ClearPlaybackHistory))
	router.GET("/api/admin/history/:id/logs", handlers.RequirePermission(models.PermManageUsers, handlers.GetPlaybackLogs))
	router.GET("/api/admin/playback-logs.zip", handlers.RequirePermission(models.PermManageUsers, handlers.ExportPlaybackLogs))
	router.GET("/api/admin/stats", handlers.RequirePermission(models.PermManageUsers, handlers.GetPlaybackStats))
	router.GET("/api/admin/devices", handlers.RequirePermission(models.PermManageUsers, handlers.ListAllDevices))
	router.DELETE("/api/admin/devices/:id", handlers.RequirePermission(models.PermManageUsers, handlers.RevokeAnyDevice))
	adminPerms := []models.Permission{models.PermManageSettings, models.PermManageLibrary, models.PermManageUsers}
	router.GET("/api/admin/server", handlers.RequireAnyPermission(adminPerms, handlers.GetServerInfo))

	// 3. Media Browsing Routes. RequireVisibleMedia est RequireAuth pour une
	// fiche nommée par :id, qu'un profil enfant ne reçoit que si elle est de son
	// âge ; les listes se filtrent dans leur handler.
	router.GET("/api/movies", handlers.RequireAuth(handlers.GetMovies))
	router.GET("/api/shows", handlers.RequireAuth(handlers.GetShows))
	router.GET("/api/shows/:id/seasons", handlers.RequireVisibleMedia(handlers.GetShowSeasons))
	router.GET("/api/shows/:id/seasons/:num/episodes", handlers.RequireVisibleMedia(handlers.GetShowSeasonEpisodes))
	router.GET("/api/shows/:id/resume", handlers.RequireVisibleMedia(handlers.GetShowResumeEpisode))
	router.GET("/api/seasons/:id/episodes", handlers.RequireVisibleMedia(handlers.GetSeasonEpisodes))
	router.GET("/api/episodes/:id/next", handlers.RequireVisibleMedia(handlers.GetNextEpisode))
	router.GET("/api/episodes/:id/timestamps", handlers.RequireVisibleMedia(handlers.GetEpisodeTimestamps))
	router.GET("/api/episodes/:id/chapters", handlers.RequireVisibleMedia(handlers.GetEpisodeChapters))
	router.GET("/api/episodes/:id/track-preferences", handlers.RequireVisibleMedia(handlers.GetShowTrackPreferences))
	router.PUT("/api/episodes/:id/track-preferences", handlers.RequireVisibleMedia(handlers.UpdateShowTrackPreferences))
	router.GET("/api/media/:id/tracks", handlers.RequireVisibleMedia(handlers.GetMediaTracks))
	router.GET("/api/media/:id/details", handlers.RequireVisibleMedia(handlers.GetMediaDetails))
	router.GET("/api/person/:id", handlers.RequireAuth(handlers.GetPersonDetails))
	router.GET("/api/collection/:id", handlers.RequireAuth(handlers.GetCollectionDetails))
	router.POST("/api/collection/:id/assistant", handlers.RequireAuth(handlers.CompleteCollection))
	router.POST("/api/collection/:id/request", handlers.RequirePermission(models.PermRequestMedia, handlers.RequestCollectionTitles))
	router.GET("/api/collections", handlers.RequireAuth(handlers.SearchCollections))
	// Browsing the request catalog is part of request_media: an account that may
	// not ask for a title has no use for the catalog either.
	router.GET("/api/requests/catalog", handlers.RequirePermission(models.PermRequestMedia, handlers.TmdbRequestCatalog))
	router.GET("/api/requests/filter-options", handlers.RequirePermission(models.PermRequestMedia, handlers.TmdbRequestFilterOptions))
	router.GET("/api/requests/watch-providers", handlers.RequirePermission(models.PermRequestMedia, handlers.TmdbRequestWatchProviders))
	router.GET("/api/requests/media/:id/seasons/:num/episodes", handlers.RequirePermission(models.PermRequestMedia, handlers.TmdbRequestSeasonEpisodes))
	router.GET("/api/requests/media/:id", handlers.RequirePermission(models.PermRequestMedia, handlers.TmdbRequestDetails))
	router.POST("/api/requests", handlers.RequirePermission(models.PermRequestMedia, handlers.MediaHubRequest))
	// Les demandes du compte, lues chez le compagnon (ADR-0073) : même droit que les envoyer.
	router.GET("/api/requests/mine", handlers.RequirePermission(models.PermRequestMedia, handlers.MediaHubMyRequests))
	// Retirer ses propres demandes : même droit que les envoyer. Onyx vérifie
	// que chaque ligne est au compte avant de la supprimer chez le compagnon.
	router.POST("/api/requests/mine/withdraw", handlers.RequirePermission(models.PermRequestMedia, handlers.MediaHubWithdrawRequests))
	// Les droits du compte chez MediaHub (ADR-0089) : même droit que demander.
	router.GET("/api/requests/access", handlers.RequirePermission(models.PermRequestMedia, handlers.MediaHubRequestAccess))
	// Le téléchargement et l'import d'un titre, lus chez MediaHub : même droit
	// que demander, puisque l'écran de détail d'une demande les montre.
	router.GET("/api/requests/progress", handlers.RequirePermission(models.PermRequestMedia, handlers.MediaHubProgress))
	// Toutes les demandes et leur modération (ADR-0089) : MediaHub juge le droit
	// d'après le rôle du compte de même nom, et Onyx exige en plus
	// manage_settings, comme pour le flux. Un nom pris par hasard à
	// l'inscription ne suffit pas à modérer.
	router.GET("/api/requests/all", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubAllRequests))
	router.POST("/api/requests/moderation", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubModerateRequests))
	// La recherche interactive (ADR-0098) : choisir soi-même la release d'une
	// saison ou d'un épisode. Même garde que la modération, parce qu'elle
	// déclenche un téléchargement.
	router.GET("/api/requests/releases", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubReleases))
	router.POST("/api/requests/releases/grab", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubGrabRelease))
	// Relancer un import échoué est un geste sur le gestionnaire de
	// téléchargement : réservé à qui règle le serveur, comme le choix d'une release.
	router.POST("/api/requests/transfers/:id/import", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubRetryImport))
	// Les demandes de tous les comptes, pour la notification « Nouvelle
	// demande » (ADR-0077) : réservé à qui administre les réglages, comme
	// OnyxHub, qui fait de manage_settings son administrateur.
	router.GET("/api/requests/feed", handlers.RequirePermission(models.PermManageSettings, handlers.MediaHubRequestFeed))

	// External subtitles (sidecar files or OpenSubtitles downloads), served as
	// WebVTT. Unauthenticated so media_kit/mpv can fetch the track directly.
	router.GET("/api/v1/media/:id/subtitles", handlers.GetMediaSubtitle)
	router.OPTIONS("/api/v1/media/:id/subtitles", handlers.GetMediaSubtitle)
	// Preferred form: URL ends in ".vtt" so libmpv detects the subtitle parser.
	router.GET("/api/v1/media/:id/subtitles/:file", handlers.GetMediaSubtitle)
	router.OPTIONS("/api/v1/media/:id/subtitles/:file", handlers.GetMediaSubtitle)

	// 4. Indexer Scan Routes — all behind manage_library.
	router.POST("/api/indexer/scan", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerScan))
	router.POST("/api/indexer/dedupe", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerShowDedupe))
	router.POST("/api/indexer/metadata/backfill", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerMetadataBackfill))
	router.POST("/api/indexer/metadata/redetect-all", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerRedetectAll))
	router.POST("/api/indexer/probe/backfill", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerProbeBackfill))
	router.POST("/api/media/:id/metadata/enrich", handlers.RequirePermission(models.PermManageLibrary, handlers.EnrichMediaMetadata))
	router.POST("/api/media/:id/metadata/redetect", handlers.RequirePermission(models.PermManageLibrary, handlers.RedetectMediaMetadata))
	router.POST("/api/media/:id/metadata/rematch", handlers.RequirePermission(models.PermManageLibrary, handlers.RematchMediaMetadata))
	router.GET("/api/tmdb/search", handlers.RequirePermission(models.PermManageLibrary, handlers.SearchTMDBMetadata))
	// Choisir l'affiche d'une fiche parmi celles de TMDB et Fanart.tv (ADR-0068) :
	// c'est réécrire la médiathèque de toute la maison, donc manage_library,
	// que les administrateurs ont toujours.
	router.GET("/api/media/:id/images/posters", handlers.RequirePermission(models.PermManageLibrary, handlers.GetRemotePosters))
	router.PUT("/api/media/:id/poster", handlers.RequirePermission(models.PermManageLibrary, handlers.SetMediaPoster))
	router.DELETE("/api/media/:id/poster", handlers.RequirePermission(models.PermManageLibrary, handlers.ResetMediaPoster))
	// L'âge conseillé d'un titre, quand TMDB se tait ou se trompe : il décide de
	// ce que voient les profils enfants, et décrit la bibliothèque comme
	// l'affiche, donc manage_library.
	router.GET("/api/media/:id/age", handlers.RequirePermission(models.PermManageLibrary, handlers.GetTitleAge))
	router.PUT("/api/media/:id/age", handlers.RequirePermission(models.PermManageLibrary, handlers.SetTitleAge))
	// Un parent ajoute un titre à son enfant, ou le lui reprend. Aucun droit
	// n'est demandé : être son parent (PUT /api/users/:id/guardians) suffit, et
	// les handlers le vérifient. Cela n'ouvre rien aux autres comptes.
	router.GET("/api/media/:id/children", handlers.RefuseChild(handlers.GetTitleChildren))
	router.PUT("/api/media/:id/children/:child", handlers.RefuseChild(handlers.AddTitleForChild))
	router.DELETE("/api/media/:id/children/:child", handlers.RefuseChild(handlers.RemoveTitleForChild))
	router.PUT("/api/media/:id/children/:child/hidden", handlers.RefuseChild(handlers.HideTitleForChild))
	// La page de l'enfant chez son parent, même règle ; et le temps d'écran que
	// l'enfant lit pour lui-même.
	router.GET("/api/me/children/:id", handlers.RefuseChild(handlers.GetChildPage))
	router.PUT("/api/me/children/:id", handlers.RefuseChild(handlers.SetChildView))
	router.PUT("/api/me/children/:id/screen-time", handlers.RefuseChild(handlers.SetChildScreenTime))
	router.POST("/api/me/children/:id/extra-time", handlers.RefuseChild(handlers.GiveChildTime))
	router.GET("/api/me/screen-time", handlers.RequireAuth(handlers.GetMyScreenTime))
	router.POST("/api/indexer/subtitles/extract", handlers.RequirePermission(models.PermManageLibrary, handlers.TriggerSubtitleExtract))
	// Scan status is read-only progress, shown wherever a scan can be watched.
	router.GET("/api/indexer/status", handlers.RequireAuth(handlers.GetScanStatus))
	// Detailed scan accounting (skipped files, unmatched items) for library admins.
	router.GET("/api/indexer/report", handlers.RequirePermission(models.PermManageLibrary, handlers.GetScanReport))
	// Persistent queue of indexed movies/shows with no match or incomplete metadata.
	router.GET("/api/indexer/review", handlers.RequirePermission(models.PermManageLibrary, handlers.GetMediaReviewQueue))
	router.POST("/api/media/:id/subtitles/extract", handlers.RequirePermission(models.PermManageLibrary, handlers.ForceMediaSubtitleExtract))

	// Delete a show and all its data (episodes, subtitles). Formerly unauthenticated
	// as a re-index debug helper: it is the most destructive route on the server,
	// so it now sits behind delete_media like any other deletion.
	router.POST("/api/indexer/debug/delete-show", handlers.RequirePermission(models.PermDeleteMedia, handlers.DebugDeleteShow))
	router.POST("/api/indexer/debug/delete-show/:id", handlers.RequirePermission(models.PermDeleteMedia, handlers.DebugDeleteShow))

	// Client apps (APK / DMG / EXE) baked into the image by publish-image.sh.
	// Unauthenticated: this is how a new user gets the app before they have an
	// account, and a browser download cannot carry an Authorization header.
	router.GET("/api/downloads", handlers.ListDownloads)
	router.GET("/api/downloads/:file", handlers.ServeDownload)
	// Download managers probe with HEAD before starting a 100 MB transfer.
	router.HEAD("/api/downloads/:file", handlers.ServeDownload)
	// Adresses courtes (/apk, /exe, /dmg…) qui redirigent vers l'installeur du
	// moment, publiques elles aussi.
	for _, shortcut := range handlers.DownloadShortcuts() {
		router.GET(shortcut, handlers.ServeDownloadShortcut)
		router.HEAD(shortcut, handlers.ServeDownloadShortcut)
	}
	// Plus d'envoi ni de suppression d'installeur par l'API : déposer un
	// exécutable que tous les appareils proposent ensuite d'installer était le
	// plus court chemin d'un compte administrateur vers chaque client. Les
	// installeurs viennent de la Release (ADR-0062) ou du dossier, posés à la
	// main sur la machine.

	// Développement seulement : régler en cours de route le débit de la ligne
	// que devline simule. La route n'existe pas sans ONYX_DEV_LINE_KBPS.
	if devline.Enabled() {
		router.GET("/api/dev/line", handlers.RequirePermission(models.PermManageSettings, devline.Handle))
		router.PUT("/api/dev/line", handlers.RequirePermission(models.PermManageSettings, devline.Handle))
	}

	// 5. Temporary query tickets work with native players without custom headers.
	router.GET("/stream", handlers.StreamMedia)
	router.HEAD("/stream", handlers.StreamMedia)
	router.OPTIONS("/stream", handlers.StreamMedia)

	// 6. HLS sessions require the same ticket on start, playlists and segments.
	// Dispatch parses the path manually to avoid httprouter wildcard conflicts.
	hlsHandler := streaming.NewHandler(db, handlers.PlaybackTickets)
	// Le profil matériel, avant de servir : lu du cache sans rien relancer,
	// ou, au premier démarrage, l'encodeur, la chaîne VAAPI et le périphérique
	// Vulkan choisis comme avant (leur verdict au journal avant la première
	// lecture, pas au premier spectateur), puis la mesure en arrière-plan.
	hlsHandler.StartCapacity(filepath.Dir(absDbPath), buildinfo.Version)
	handlers.ActiveTranscodes = hlsHandler.ActiveSessions
	// Le menu Qualité de /tracks porte la tenue de chaque barreau, qui dépend
	// du profil et de la charge que ce gestionnaire connaît.
	handlers.QualityLadder = hlsHandler.QualityLadder
	router.POST("/api/v1/stream/*path", hlsHandler.Dispatch)
	router.GET("/api/v1/stream/*path", hlsHandler.Dispatch)
	router.DELETE("/api/v1/stream/*path", hlsHandler.Dispatch)
	router.OPTIONS("/api/v1/stream/*path", hlsHandler.Dispatch)

	// Timeline previews (the still above the scrubber). Same ticket as the
	// stream itself; generation only starts once the client asks, after its
	// first frame.
	router.POST("/api/v1/media/:id/previews", hlsHandler.PreviewManifest)
	router.OPTIONS("/api/v1/media/:id/previews", hlsHandler.PreviewManifest)
	router.GET("/api/v1/media/:id/previews/:file", hlsHandler.PreviewImage)
	router.OPTIONS("/api/v1/media/:id/previews/:file", hlsHandler.PreviewImage)

	// 7. Web UI — the Flutter bundle embedded in the binary. Registered as the
	// router's NotFound handler so it picks up every path the API did not claim,
	// which is what lets client-side routes survive a reload or a shared link.
	if webui.Available() {
		webHandler, err := webui.New()
		if err != nil {
			log.Fatalf("Failed to initialize web UI: %v", err)
		}
		router.NotFound = webHandler
	} else {
		log.Println("WebUI: no bundle embedded — run scripts/build-web.sh before building to serve the web client.")
	}

	// Watch the library, so new files are indexed as they land instead of at
	// the next scan. Started before the startup scan, which hands it the folder
	// map — see indexer/monitor.go.
	indexer.StartLibraryMonitor(indexer.MonitorOptions{
		Watch:        envBool("LIBRARY_WATCH", true),
		PollInterval: envDuration("LIBRARY_POLL_INTERVAL", 5*time.Minute),
		Roots:        libraries.Current,
		Bootstrap:    !*scanOnStartup,
	})

	// Les langues audio des médias sondés avant que le serveur en tienne le
	// registre (ADR-0057). Sans ffprobe, et sans effet une fois rattrapé.
	indexer.BackfillAudioLanguagesAsync()

	// Trigger startup scan if configured
	if *scanOnStartup {
		libs := libraries.Current()
		log.Printf("Triggering startup scan on %d library(ies): %s", len(libs), strings.Join(libraries.Paths(libs), ", "))
		indexer.ScanMedia(libs)
	} else if config.TMDBAPIKey() != "" {
		indexer.BackfillMissingMetadataAsync()
		indexer.BackfillMissingProbesAsync()
	}

	if config.TMDBAPIKey() == "" {
		log.Println("WARNING: TMDB API key is not set — movie/show posters will not be fetched.")
		log.Println("         Configure it in Paramètres, or set TMDB_API_KEY in the environment.")
	}

	// Start server with generous timeouts for large Range responses.
	addr := ":" + *port
	log.Printf("Server listening on http://localhost%s", addr)
	server := &http.Server{
		Addr:         addr,
		Handler:      corsRouter,
		ReadTimeout:  30 * time.Second,
		WriteTimeout: 0, // no write deadline — long video ranges
		IdleTimeout:  120 * time.Second,
	}

	// Arrêt propre. Le processus s'arrêtait sur le signal sans rien fermer :
	// les FFmpeg des sessions lui survivaient, leurs segments restaient sur le
	// disque, et la base était fermée par le système plutôt que par nous.
	signals, stopSignals := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stopSignals()
	served := make(chan error, 1)
	// HTTPS sans proxy inverse : TLS_CERT_FILE et TLS_KEY_FILE désignent le
	// certificat. Sans eux, le serveur parle HTTP comme avant, et mots de
	// passe comme jetons circulent en clair hors d'un réseau de confiance.
	listen := server.ListenAndServe
	certFile, keyFile := os.Getenv("TLS_CERT_FILE"), os.Getenv("TLS_KEY_FILE")
	if certFile != "" && keyFile != "" {
		log.Printf("TLS: serving HTTPS with %s", certFile)
		listen = func() error { return server.ListenAndServeTLS(certFile, keyFile) }
	}
	go func() { served <- listen() }()

	select {
	case err := <-served:
		if !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("Server failed to start: %v", err)
		}
	case <-signals.Done():
		log.Println("Shutting down...")
	}

	// Les sessions d'abord : leurs requêtes en cours échouent aussitôt, au
	// lieu de tenir l'arrêt ouvert. Cinq secondes ensuite pour les autres —
	// l'arrêt d'un conteneur en laisse dix avant de tout tuer.
	hlsHandler.Close()
	stopPlaybackReaper()
	handlers.ProgressWatchers.Shutdown()
	shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := server.Shutdown(shutdown); err != nil {
		// Un flux Direct Play ne devient jamais inactif de lui-même.
		log.Printf("Shutdown: closing %v", err)
		_ = server.Close()
	}
	log.Println("Server stopped.")
}

// setupCORS wraps the handler chain to inject general CORS headers for all requests
func setupCORS(router http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "POST, GET, OPTIONS, PUT, DELETE")
		w.Header().Set("Access-Control-Allow-Headers", "Accept, Accept-Language, Content-Type, Content-Length, Accept-Encoding, X-CSRF-Token, Authorization, X-Onyx-Device, X-Onyx-Client")

		// Handle preflight OPTIONS request
		if r.Method == "OPTIONS" {
			w.WriteHeader(http.StatusOK)
			return
		}

		router.ServeHTTP(w, r)
	})
}

// envBool reads a boolean environment variable ("true", "0", …), falling back
// when it is unset or unreadable.
func envBool(key string, fallback bool) bool {
	value, err := strconv.ParseBool(strings.TrimSpace(os.Getenv(key)))
	if err != nil {
		return fallback
	}
	return value
}

// envDuration reads a duration environment variable ("5m", "30s"; "0" turns
// the feature off), falling back when it is unset or unreadable.
func envDuration(key string, fallback time.Duration) time.Duration {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return fallback
	}
	if raw == "0" {
		return 0
	}
	value, err := time.ParseDuration(raw)
	if err != nil || value < 0 {
		log.Printf("Warning: %s=%q is not a duration (e.g. 5m) — using %v", key, raw, fallback)
		return fallback
	}
	return value
}
