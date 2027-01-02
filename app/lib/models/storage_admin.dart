/// Le gestionnaire de stockage de l'administration (ADR-0115) : ce que
/// chaque film ou série occupe sur le disque, qui l'a demandé, qui le regarde
/// et depuis quand personne ne l'a lancé.
library;

DateTime? _date(Object? raw) {
  final text = raw?.toString() ?? '';
  return text.isEmpty ? null : DateTime.tryParse(text)?.toLocal();
}

int _int(Object? raw) => (raw as num?)?.toInt() ?? 0;

List<int> _ints(Object? raw) => [
      for (final value in raw as List? ?? const []) (value as num).toInt(),
    ];

/// Une demande MediaHub du titre : une par compte, saisons comprises.
class StorageRequest {
  const StorageRequest({
    required this.requester,
    required this.status,
    this.requestedAt,
    this.seasons = const [],
  });

  final String requester;
  final String status;
  final DateTime? requestedAt;
  final List<int> seasons;

  factory StorageRequest.fromJson(Map<String, dynamic> json) => StorageRequest(
        requester: json['requester']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        requestedAt: _date(json['requested_at']),
        seasons: _ints(json['seasons']),
      );
}

/// Une ligne de la liste : un film, ou une série avec tous ses épisodes.
class StorageItem {
  const StorageItem({
    required this.id,
    required this.isShow,
    required this.title,
    required this.size,
    this.tmdbId = 0,
    this.path = '',
    this.posterUrl,
    this.episodeCount = 0,
    this.addedAt,
    this.lastPlayedAt,
    this.requests = const [],
    this.playingBy = const [],
    this.releaseDate = '',
    this.durationSeconds = 0,
    this.seasonCount = 0,
    this.seenByRequesters,
  });

  final int id;
  final bool isShow;
  final String title;
  final int size;

  /// « 2017-12-01 » ; vide si inconnue, ou chez un serveur qui ne la dit pas
  /// encore dans la liste. De même pour les deux suivants.
  final String releaseDate;

  /// La durée d'un film.
  final int durationSeconds;

  /// Les saisons d'une série qui ont un fichier.
  final int seasonCount;

  /// Tous ceux qui l'ont demandé l'ont fini. Nul : ce serveur ne le sait pas.
  final bool? seenByRequesters;
  final int tmdbId;
  final String path;
  final String? posterUrl;
  final int episodeCount;
  final DateTime? addedAt;

  /// La dernière lecture, tous comptes confondus. Nulle : jamais lancé.
  final DateTime? lastPlayedAt;
  final List<StorageRequest> requests;

  /// Les comptes qui le regardent à l'instant où la liste a été lue. Vide
  /// aussi chez un serveur qui ne le dit pas encore : il refuse alors
  /// lui-même (`409`).
  final List<String> playingBy;

  /// Un titre en cours de lecture ne se supprime pas.
  bool get isPlaying => playingBy.isNotEmpty;

  /// La date « Demandé » d'un titre : la plus récente de ses demandes, comme
  /// dans MediaHub. Nulle : jamais demandé, ou demandé sans date connue.
  DateTime? get requestedAt {
    DateTime? latest;
    for (final request in requests) {
      final date = request.requestedAt;
      if (date == null) continue;
      if (latest == null || date.isAfter(latest)) latest = date;
    }
    return latest;
  }

  /// Qui l'a demandé, chacun une fois, dans l'ordre des demandes.
  List<String> get requesters => [
        ...{
          for (final request in requests)
            if (request.requester.isNotEmpty) request.requester,
        },
      ];

  factory StorageItem.fromJson(Map<String, dynamic> json) => StorageItem(
        id: _int(json['id']),
        isShow: json['type'] == 'show',
        title: json['title']?.toString() ?? '',
        size: _int(json['size']),
        tmdbId: _int(json['tmdb_id']),
        path: json['path']?.toString() ?? '',
        posterUrl: json['poster_url']?.toString(),
        episodeCount: _int(json['episode_count']),
        addedAt: _date(json['added_at']),
        lastPlayedAt: _date(json['last_played_at']),
        requests: [
          for (final r in json['requests'] as List? ?? const [])
            StorageRequest.fromJson(Map<String, dynamic>.from(r as Map)),
        ],
        playingBy: [
          for (final name in json['playing_by'] as List? ?? const [])
            if ('$name'.isNotEmpty) '$name',
        ],
        releaseDate: json['release_date']?.toString() ?? '',
        durationSeconds: _int(json['duration']),
        seasonCount: _int(json['season_count']),
        seenByRequesters: json['seen_by_requesters'] as bool?,
      );
}

/// La place des disques où se rangent films et séries.
class StorageSpace {
  const StorageSpace({required this.totalBytes, required this.freeBytes});

  final int totalBytes;
  final int freeBytes;

  /// La place une fois [bytes] effacés. Jamais plus que le disque : deux titres
  /// peuvent partager un même fichier (liens physiques).
  StorageSpace freeing(int bytes) => StorageSpace(
        totalBytes: totalBytes,
        freeBytes: (freeBytes + bytes).clamp(0, totalBytes),
      );

  static StorageSpace? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final total = _int(raw['total_bytes']);
    if (total <= 0) return null;
    return StorageSpace(
      totalBytes: total,
      freeBytes: _int(raw['free_bytes']).clamp(0, total),
    );
  }
}

class StorageList {
  const StorageList({
    required this.items,
    required this.requestsAvailable,
    this.trackingChoice = false,
    this.deletionBlocked = '',
    this.space,
  });

  final List<StorageItem> items;

  /// Pourquoi aucune suppression n'aboutira, dit par le serveur et prêt à
  /// afficher (un MediaHub trop ancien). Vide : rien ne s'y oppose, ou le
  /// serveur est plus ancien et ne le sait pas d'avance.
  final String deletionBlocked;

  /// Le serveur sait supprimer sans arrêter le suivi (`stop_tracking=false`).
  /// Faux, la case « Arrêter le suivi » ne se montre pas : elle ne servirait
  /// à rien, et un serveur plus ancien arrête toujours le suivi.
  final bool trackingChoice;

  /// Faux quand MediaHub n'a pas répondu : « aucune demande » ne veut alors
  /// rien dire, et l'écran ne le prétend pas.
  final bool requestsAvailable;

  /// Nulle quand le serveur ne sait pas la mesurer, ou pas encore la dire.
  final StorageSpace? space;

  /// La liste sans les titres [ids], et la place qu'ils rendent.
  StorageList without(Set<int> ids) {
    final kept = <StorageItem>[];
    var freed = 0;
    for (final item in items) {
      if (ids.contains(item.id)) {
        freed += item.size;
      } else {
        kept.add(item);
      }
    }
    return StorageList(
      items: kept,
      requestsAvailable: requestsAvailable,
      trackingChoice: trackingChoice,
      deletionBlocked: deletionBlocked,
      space: space?.freeing(freed),
    );
  }

  factory StorageList.fromJson(Map<String, dynamic> json) => StorageList(
        items: [
          for (final item in json['items'] as List? ?? const [])
            StorageItem.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
        requestsAvailable: json['requests_available'] == true,
        trackingChoice: json['tracking_choice'] == true,
        deletionBlocked: json['deletion_blocked']?.toString() ?? '',
        space: StorageSpace.fromJson(json['space']),
      );
}

class StorageSeason {
  const StorageSeason({
    required this.id,
    required this.number,
    required this.title,
    required this.size,
    required this.episodeCount,
  });

  final int id;
  final int number;
  final String title;
  final int size;
  final int episodeCount;

  factory StorageSeason.fromJson(Map<String, dynamic> json) => StorageSeason(
        id: _int(json['id']),
        number: _int(json['number']),
        title: json['title']?.toString() ?? '',
        size: _int(json['size']),
        episodeCount: _int(json['episode_count']),
      );
}

/// L'épisode qu'un compte a lu en dernier : « où il en est ».
class StorageViewerEpisode {
  const StorageViewerEpisode({
    required this.season,
    required this.episode,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.finished,
  });

  final int season;
  final int episode;
  final int positionSeconds;
  final int durationSeconds;
  final bool finished;

  factory StorageViewerEpisode.fromJson(Map<String, dynamic> json) =>
      StorageViewerEpisode(
        season: _int(json['season']),
        episode: _int(json['episode']),
        positionSeconds: _int(json['position_seconds']),
        durationSeconds: _int(json['duration_seconds']),
        finished: json['finished'] == true,
      );
}

/// Où un compte en est d'une saison : épisodes vus sur le total.
class StorageViewerSeason {
  const StorageViewerSeason({
    required this.number,
    required this.total,
    required this.watched,
  });

  final int number;
  final int total;
  final int watched;

  /// De 0 à 1 ; 0 pour une saison sans épisode sur le disque.
  double get fraction => total <= 0 ? 0 : (watched / total).clamp(0.0, 1.0);

  factory StorageViewerSeason.fromJson(Map<String, dynamic> json) =>
      StorageViewerSeason(
        number: _int(json['number']),
        total: _int(json['total']),
        watched: _int(json['watched']),
      );
}

class StorageViewer {
  const StorageViewer({
    required this.userId,
    required this.username,
    required this.finished,
    this.lastPlayedAt,
    this.positionSeconds = 0,
    this.durationSeconds = 0,
    this.watchedEpisodes = 0,
    this.totalEpisodes = 0,
    this.currentEpisode,
    this.seasons = const [],
  });

  final int userId;
  final String username;
  final bool finished;
  final DateTime? lastPlayedAt;
  final int positionSeconds;
  final int durationSeconds;
  final int watchedEpisodes;
  final int totalEpisodes;
  final StorageViewerEpisode? currentEpisode;

  /// L'avancement saison par saison ; vide pour un film.
  final List<StorageViewerSeason> seasons;

  /// De 0 à 1. Un titre marqué vu est plein, quelle que soit sa position : la
  /// lecture s'arrête souvent avant le générique.
  double get fraction {
    if (finished) return 1;
    if (totalEpisodes > 0) {
      return (watchedEpisodes / totalEpisodes).clamp(0.0, 1.0);
    }
    if (durationSeconds <= 0) return 0;
    return (positionSeconds / durationSeconds).clamp(0.0, 1.0);
  }

  factory StorageViewer.fromJson(Map<String, dynamic> json) => StorageViewer(
        userId: _int(json['user_id']),
        username: json['username']?.toString() ?? '',
        finished: json['finished'] == true,
        lastPlayedAt: _date(json['last_played_at']),
        positionSeconds: _int(json['position_seconds']),
        durationSeconds: _int(json['duration_seconds']),
        watchedEpisodes: _int(json['watched_episodes']),
        totalEpisodes: _int(json['total_episodes']),
        currentEpisode: json['current_episode'] is Map
            ? StorageViewerEpisode.fromJson(
                Map<String, dynamic>.from(json['current_episode'] as Map))
            : null,
        seasons: [
          for (final s in json['seasons'] as List? ?? const [])
            StorageViewerSeason.fromJson(Map<String, dynamic>.from(s as Map)),
        ],
      );
}

class StorageDetails {
  const StorageDetails({
    required this.id,
    required this.isShow,
    required this.title,
    this.path = '',
    this.overview = '',
    this.releaseDate = '',
    this.durationSeconds = 0,
    this.seasons = const [],
    this.viewers = const [],
  });

  final int id;
  final bool isShow;
  final String title;
  final String path;
  final String overview;

  /// « 2017-12-01 », tel que le serveur l'écrit ; vide si inconnue.
  final String releaseDate;
  final int durationSeconds;
  final List<StorageSeason> seasons;
  final List<StorageViewer> viewers;

  factory StorageDetails.fromJson(Map<String, dynamic> json) => StorageDetails(
        id: _int(json['id']),
        isShow: json['type'] == 'show',
        title: json['title']?.toString() ?? '',
        path: json['path']?.toString() ?? '',
        overview: json['overview']?.toString() ?? '',
        releaseDate: json['release_date']?.toString() ?? '',
        durationSeconds: _int(json['duration']),
        seasons: [
          for (final s in json['seasons'] as List? ?? const [])
            StorageSeason.fromJson(Map<String, dynamic>.from(s as Map)),
        ],
        viewers: [
          for (final v in json['viewers'] as List? ?? const [])
            StorageViewer.fromJson(Map<String, dynamic>.from(v as Map)),
        ],
      );
}

/// Ce que MediaHub a oublié du titre supprimé.
class StorageMediaHubRemoval {
  const StorageMediaHubRemoval({
    required this.manager,
    required this.managerRemoved,
    required this.requestsRemoved,
  });

  /// « sorraa » ou « arr » (Radarr/Sonarr).
  final String manager;
  final bool managerRemoved;
  final int requestsRemoved;

  factory StorageMediaHubRemoval.fromJson(Map<String, dynamic> json) =>
      StorageMediaHubRemoval(
        manager: json['manager']?.toString() ?? '',
        managerRemoved: json['managerRemoved'] == true,
        requestsRemoved: _int(json['requestsRemoved']),
      );
}

/// Ce qu'une suppression a libéré, et ce que MediaHub en a oublié (nul sans
/// MediaHub).
class StorageDeleteReport {
  const StorageDeleteReport({
    required this.filesRemoved,
    required this.bytesFreed,
    this.mediaHub,
  });

  final int filesRemoved;
  final int bytesFreed;
  final StorageMediaHubRemoval? mediaHub;

  factory StorageDeleteReport.fromJson(Map<String, dynamic> json) =>
      StorageDeleteReport(
        filesRemoved: _int(json['files_removed']),
        bytesFreed: _int(json['bytes_freed']),
        mediaHub: json['mediahub'] is Map
            ? StorageMediaHubRemoval.fromJson(
                Map<String, dynamic>.from(json['mediahub'] as Map))
            : null,
      );
}
