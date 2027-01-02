/// Ce qu'un serveur dit de lui-même sur `GET /api/ping` : qu'il répond, quelle
/// version il est, et ce qu'il sait faire.
///
/// La médiathèque peut être servie par plusieurs serveurs de versions
/// différentes (ADR-0013) : « le serveur est à jour » ne se suppose jamais.
/// Plutôt que de deviner à partir d'une route qui répond 404, l'app lit ici
/// les capacités que le serveur annonce — voir `server/handlers/ping.go`, où
/// chacune est nommée.
class ServerCapabilities {
  const ServerCapabilities({
    this.version,
    this.playbackTicketVersion,
    this.capabilities = const {},
  });

  /// Null pour un serveur d'avant cette annonce.
  final String? version;

  /// Null pour un serveur d'avant les tickets de lecture (ADR-0038), qui sert
  /// encore ses flux sur des adresses publiques.
  final int? playbackTicketVersion;

  final Set<String> capabilities;

  static const progressLongPoll = 'progress_long_poll';
  static const mediaLanguage = 'media_language';
  static const watchedByCredits = 'watched_by_credits';

  /// Le serveur liste ses bibliothèques (ADR-0058). Sans elle, il n'a que
  /// ses films et ses séries.
  static const libraries = 'libraries';

  /// Le message de l'administrateur à tous les comptes (ADR-0069).
  static const announcements = 'announcements';

  /// Le serveur propose les affiches de TMDB et Fanart.tv pour une fiche, et
  /// enregistre celle qu'on choisit (ADR-0068).
  static const posterPicker = 'poster_picker';

  /// « À regarder plus tard » et les listes du compte, partagées ou non
  /// (ADR-0070).
  static const watchLists = 'watch_lists';

  /// Le propriétaire d'une liste invite des comptes à y ajouter des titres
  /// (ADR-0127).
  static const watchListMembers = 'watch_list_members';

  /// Un invité peut seulement voir une liste, même privée (ADR-0129).
  static const watchListMemberRoles = 'watch_list_member_roles';

  /// Une liste se range par catégories et dans un ordre choisi à la main (ADR
  /// 2026-12-06-fytroz-les-listes-se-rangent-par-categories).
  static const watchListSections = 'watch_list_sections';

  /// Un assistant compose une liste à la demande, et les titres s'ajoutent
  /// par lots (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).
  static const listAssistant = 'list_assistant';

  /// Une saison d'une série se range seule dans une liste (ADR
  /// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).
  static const watchListSeasons = 'watch_list_seasons';

  /// L'assistant recommande quoi regarder, depuis l'onglet Demandes (ADR
  /// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
  static const assistantRecommendations = 'assistant_recommendations';

  /// Le serveur vérifie lui-même qu'il joint OnyxHub (ADR-0072).
  static const mediaHubLinkTest = 'mediahub_link_test';

  /// Le serveur relaie les demandes du compte chez OnyxHub (ADR-0073).
  static const myRequests = 'my_requests';

  /// Le serveur dit les droits du compte chez MediaHub, liste toutes les
  /// demandes et les modère (ADR-0089).
  static const mediaHubRequests = 'mediahub_requests';

  /// Le serveur tire le code qui ouvre MediaHub déjà connecté (ADR-0090).
  static const mediaHubSso = 'mediahub_sso';

  /// Chacun supprime ses propres demandes, sans le droit de modérer
  /// (`POST /api/requests/mine/withdraw`).
  static const requestWithdraw = 'request_withdraw';

  /// Le compagnon de demandes se choisit : MediaHub, Overseerr ou Jellyseerr
  /// (ADR-0136). Sans elle, le serveur ne connaît que MediaHub.
  static const requestServices = 'request_services';

  /// Une séance invite les comptes qui ont Onyx ouvert, et l'app attend ses
  /// invitations (ADR-0148).
  static const watchPartyInvites = 'watch_party_invites';

  /// `/start` comprend `auto=1` : en Auto, le serveur peut servir un barreau
  /// plus bas que celui demandé, s'il ne tient pas l'autre, et le dit
  /// ([HlsSession.capacityWarning]). Sans `auto=1`, le barreau demandé est
  /// toujours servi.
  static const transcodeCapacity = 'transcode_capacity';

  /// `GET /api/peers/suggested` liste les serveurs pairs mutuellement acceptés
  /// par les administrateurs, proposés lors de l'ajout d'un serveur.
  static const suggestedPeers = 'suggested_peers';

  /// `GET /api/me/retro`, `GET /api/me/retro/:year` et
  /// `POST /api/me/retro/:year/seen` : le Rétro de fin d'année.
  static const retro = 'retro';

  /// `GET /api/tonight` et `POST /api/tonight/next` : un film proposé chaque
  /// soir.
  static const tonight = 'tonight';

  /// `/api/me/notifications` et `/api/notification-groups` : la cloche et les
  /// réglages de notifications sont gardés par le serveur.
  static const notificationCenter = 'notification_center';

  /// Un groupe de notifications dit, sorte par sorte, ce que ses comptes
  /// reçoivent. Sans elle, il n'a qu'un niveau (serveur 1.3.15).
  static const notificationKinds = 'notification_kinds';

  /// `/api/users/:id/password-reset` : un administrateur envoie de quoi choisir
  /// un nouveau mot de passe, sans le voir.
  static const passwordReset = 'password_reset';

  /// Le serveur sait faire avancer une seule carte en direct de l'iPhone pour
  /// toutes les demandes (`PUT /api/me/push/live`, fil `downloads`).
  static const liveDownloads = 'live_downloads';

  /// `GET /api/collections?query=` trouve les sagas d'une recherche, et
  /// `POST /api/collection/:id/assistant` complète une saga avec l'assistant.
  static const collections = 'collections';

  /// `POST /api/collection/:id/request` demande d'un coup les titres absents
  /// d'une saga.
  static const collectionRequest = 'collection_request';

  /// `GET /api/calendar` et `PUT`/`DELETE /api/calendar/follows/:tmdbId` :
  /// le calendrier « À venir ».
  static const calendar = 'calendar';

  /// Le serveur tient une requête ouverte sur les lectures en cours
  /// (`GET /api/admin/activity/live`). Sans elle, le tableau de bord relit la
  /// liste toutes les cinq secondes et ne compte rien lui-même.
  static const activityLive = 'activity_live';

  /// `GET /api/me/remote/devices` et `/inbox` : envoyer un média sur un autre
  /// appareil du compte et le piloter.
  static const remoteControl = 'remote_control';

  /// L'appareil publie son état et la télécommande l'attend ; ordres passer
  /// l'intro, épisodes, pistes, ±N s, réponses ; écoute d'un compte non
  /// affiché.
  static const remoteState = 'remote_state';

  /// L'historique se filtre (période, appareil, méthode, titre, lectures à
  /// problème), dit comment chaque lecture s'est passée et compte celles d'un
  /// titre.
  static const historyDetails = 'history_details';

  /// `/api/account-defaults` et `PUT /api/account-rights` : le profil par défaut
  /// des comptes qui arrivent, et les droits de plusieurs comptes d'un coup.
  static const accountRights = 'account_rights';

  bool supports(String capability) => capabilities.contains(capability);

  /// Null quand la réponse n'est pas celle d'un serveur Onyx qui va bien.
  static ServerCapabilities? tryParse(dynamic data) {
    if (data is! Map || data['status'] != 'ok') return null;
    final capabilities = data['capabilities'];
    return ServerCapabilities(
      version: data['version'] as String?,
      playbackTicketVersion: (data['playback_ticket_version'] as num?)?.toInt(),
      capabilities: capabilities is List
          ? capabilities.whereType<String>().toSet()
          : const {},
    );
  }
}
