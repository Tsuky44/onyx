import '../l10n/tr.dart';
import 'media_details.dart' show EpisodeAirRef;
import 'tmdb_image_url.dart';

enum RequestMediaType { movie, tv }

enum RequestMediaStatus { unknown, available, partial, pending, processing }

RequestMediaStatus _statusFromJson(String? value) {
  return RequestMediaStatus.values.firstWhere(
    (status) => status.name == value,
    orElse: () => RequestMediaStatus.unknown,
  );
}

/// MediaHub rules: only seasons with status [unknown] can be requested.
/// Available, partial, pending and processing seasons are excluded.
extension RequestMediaStatusX on RequestMediaStatus {
  bool get canRequest => this == RequestMediaStatus.unknown;

  bool get blocksSeasonRequest =>
      this == RequestMediaStatus.available ||
      this == RequestMediaStatus.partial ||
      this == RequestMediaStatus.pending ||
      this == RequestMediaStatus.processing;
}

/// Demandé mais pas encore sorti : OnyxHub le dit « en attente de sortie »
/// (pastille blanche). Le lot de disponibilités que lit le serveur ne porte
/// que le statut ; la date de sortie TMDB suffit à le retrouver. Pur
/// affichage : la demande reste ce que le serveur en dit.
bool requestAwaitingRelease(
  RequestMediaStatus status,
  String? releaseDate, [
  DateTime? now,
]) {
  if (status != RequestMediaStatus.pending &&
      status != RequestMediaStatus.processing) {
    return false;
  }
  final release = DateTime.tryParse(releaseDate ?? '');
  if (release == null) return false;
  final today = now ?? DateTime.now();
  return release.isAfter(DateTime(today.year, today.month, today.day));
}

class RequestMediaItem {
  final int id;
  final RequestMediaType mediaType;
  final String title;
  final String overview;
  final String? posterPath;
  final String? backdropPath;
  final String? releaseDate;
  final double rating;
  final RequestMediaStatus status;

  const RequestMediaItem({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.overview,
    required this.posterPath,
    required this.backdropPath,
    required this.releaseDate,
    required this.rating,
    required this.status,
  });

  factory RequestMediaItem.fromJson(Map<String, dynamic> json) {
    return RequestMediaItem(
      id: json['id'] as int,
      mediaType: json['mediaType'] == 'tv'
          ? RequestMediaType.tv
          : RequestMediaType.movie,
      title: json['title'] as String? ?? tr('Sans titre'),
      overview: json['overview'] as String? ?? '',
      posterPath: json['posterPath'] as String?,
      backdropPath: json['backdropPath'] as String?,
      releaseDate: json['releaseDate'] as String?,
      rating: (json['rating'] as num? ?? 0).toDouble(),
      status: _statusFromJson(json['status'] as String?),
    );
  }

  String? get posterUrl => tmdbImageUrl(posterPath, 'w500');
  String? get backdropUrl => backdropPath == null || backdropPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/original$backdropPath';
  String? get year => releaseDate != null && releaseDate!.length >= 4
      ? releaseDate!.substring(0, 4)
      : null;

  /// Demandé mais pas encore sorti (voir [requestAwaitingRelease]).
  bool isAwaitingRelease([DateTime? now]) =>
      requestAwaitingRelease(status, releaseDate, now);
}

class RequestCatalogPage {
  final int page;
  final int totalPages;
  final List<RequestMediaItem> results;

  const RequestCatalogPage(
      {required this.page, required this.totalPages, required this.results});

  factory RequestCatalogPage.fromJson(Map<String, dynamic> json) {
    final results = json['results'] as List<dynamic>? ?? const [];
    return RequestCatalogPage(
      page: json['page'] as int? ?? 1,
      totalPages: json['totalPages'] as int? ?? 1,
      results: results
          .map(
              (item) => RequestMediaItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class RequestSeason {
  final int number;
  final String name;
  final int episodeCount;
  final String? posterPath;
  final RequestMediaStatus status;

  /// Date de première diffusion (AAAA-MM-JJ), quand TMDB la donne.
  final String? airDate;

  /// Le résumé de la saison, vide quand TMDB n'en a pas.
  final String overview;

  /// Les épisodes que la bibliothèque détient déjà.
  final int availableEpisodes;

  /// Les épisodes que le compte a finis dans la bibliothèque.
  final int watchedEpisodes;

  /// MediaHub suit déjà la saison : « partielle » ne veut alors pas dire
  /// qu'il reste à la demander (une saison qui sort reçoit ses épisodes
  /// d'elle-même).
  final bool requested;

  /// Demandée, mais jamais partie chez le gestionnaire de téléchargement : le
  /// serveur propose de la redemander, ce qui l'y envoie.
  final bool resendable;

  const RequestSeason({
    required this.number,
    required this.name,
    required this.episodeCount,
    required this.posterPath,
    required this.status,
    this.airDate,
    this.overview = '',
    this.availableEpisodes = 0,
    this.watchedEpisodes = 0,
    this.requested = false,
    this.resendable = false,
  });

  factory RequestSeason.fromJson(Map<String, dynamic> json) {
    return RequestSeason(
      number: json['number'] as int,
      name: json['name'] as String? ?? '',
      episodeCount: json['episodeCount'] as int? ?? 0,
      posterPath: json['posterPath'] as String?,
      status: _statusFromJson(json['status'] as String?),
      airDate: json['airDate'] as String?,
      overview: json['overview'] as String? ?? '',
      availableEpisodes: json['availableEpisodes'] as int? ?? 0,
      watchedEpisodes: json['watchedEpisodes'] as int? ?? 0,
      requested: json['requested'] as bool? ?? false,
      resendable: json['resendable'] as bool? ?? false,
    );
  }

  /// Les épisodes encore à venir, comme MediaHub : ceux de la saison moins
  /// ceux que la bibliothèque détient. Rien pour une saison qui n'attend
  /// rien (inconnue, disponible) ni quand TMDB n'en compte aucun.
  int? get remainingEpisodes {
    final waiting = status == RequestMediaStatus.pending ||
        status == RequestMediaStatus.processing ||
        status == RequestMediaStatus.partial;
    if (!waiting || episodeCount <= 0) return null;
    final left = episodeCount - availableEpisodes;
    return left > 0 ? left : null;
  }

  /// La part de la saison déjà vue (0 à 1), pour le tour de sa bulle.
  double get watchedFraction => episodeCount <= 0
      ? 0
      : (watchedEpisodes / episodeCount).clamp(0.0, 1.0);

  /// L'année de première diffusion, sous le nom de la saison.
  int? get year => airDate == null || airDate!.length < 4
      ? null
      : int.tryParse(airDate!.substring(0, 4));

  String? get posterUrl => posterPath == null || posterPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w300$posterPath';
}

class RequestEpisode {
  final int id;
  final int number;
  final String name;
  final String overview;
  final String? stillPath;
  final String? airDate;
  final int runtime;
  final double rating;

  /// Le compte a fini cet épisode dans la bibliothèque.
  final bool watched;

  const RequestEpisode({
    required this.id,
    required this.number,
    required this.name,
    required this.overview,
    required this.stillPath,
    required this.airDate,
    required this.runtime,
    required this.rating,
    this.watched = false,
  });

  factory RequestEpisode.fromJson(Map<String, dynamic> json) {
    return RequestEpisode(
      id: json['id'] as int? ?? 0,
      number: json['number'] as int? ?? 0,
      name: json['name'] as String? ?? '',
      overview: json['overview'] as String? ?? '',
      stillPath: json['stillPath'] as String?,
      airDate: json['airDate'] as String?,
      runtime: json['runtime'] as int? ?? 0,
      rating: (json['rating'] as num? ?? 0).toDouble(),
      watched: json['watched'] as bool? ?? false,
    );
  }

  String? get stillUrl => stillPath == null || stillPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w500$stillPath';
}

class RequestCastMember {
  final int tmdbId;
  final String name;
  final String character;
  final String? profileUrl;

  const RequestCastMember({
    required this.tmdbId,
    required this.name,
    required this.character,
    required this.profileUrl,
  });

  factory RequestCastMember.fromJson(Map<String, dynamic> json) {
    return RequestCastMember(
      tmdbId: json['tmdbId'] as int? ?? 0,
      name: json['name'] as String? ?? '',
      character: json['character'] as String? ?? '',
      profileUrl: json['profileUrl'] as String?,
    );
  }
}

/// Ce que la fiche d'un titre propose d'envoyer à MediaHub.
enum RequestOffer {
  /// Rien à demander : tout est là, demandé, ou le compte ne peut pas.
  none,

  /// Rien n'est encore demandé : « Demander ».
  request,

  /// Une série déjà là ou demandée en partie, dont des saisons manquent
  /// encore : « Compléter », à côté de « Lire ».
  complete,
}

extension RequestMediaDetailsOffer on RequestMediaDetails {
  /// Les saisons qu'une demande peut encore viser : celles que personne n'a
  /// demandées, et celles que la bibliothèque n'a qu'à moitié sans que
  /// MediaHub les suive (une saison qui sort, déjà demandée, est « partielle »
  /// aussi : [RequestSeason.requested] la retire). Les épisodes spéciaux
  /// (saison 0) ne comptent pas : MediaHub ne les télécharge pas d'office.
  List<RequestSeason> get requestableSeasons => [
        for (final season in seasons)
          if (season.number > 0 &&
              (season.status.canRequest ||
                  (season.status == RequestMediaStatus.partial &&
                      !season.requested)))
            season,
      ];

  /// Les saisons que « Redemander » renvoie : demandées, jamais parties. Vide
  /// pour un film, et pour une série demandée sans dire ses saisons.
  List<RequestSeason> get resendableSeasons => [
        for (final season in seasons)
          if (season.resendable) season,
      ];

  RequestOffer get offer {
    final touched = status != RequestMediaStatus.unknown ||
        seasons.any((season) => season.status != RequestMediaStatus.unknown);
    if (!touched) return RequestOffer.request;
    if (mediaType == RequestMediaType.movie) return RequestOffer.none;
    return requestableSeasons.isEmpty
        ? RequestOffer.none
        : RequestOffer.complete;
  }
}

class RequestMediaDetails extends RequestMediaItem {
  final int? runtime;
  final List<String> genres;
  final List<RequestSeason> seasons;
  final String? originalTitle;
  final String? tagline;
  final String? logoPath;
  final List<String> studios;
  final List<String> countries;
  final String? originalLanguage;
  final String? tmdbStatus;
  final String? director;
  final List<String> writers;
  final List<String> editors;
  final List<String> keywords;
  final String? trailerKey;
  final int? budget;
  final int? revenue;
  final List<RequestCastMember> cast;
  final int? numberOfSeasons;
  final int? numberOfEpisodes;
  final EpisodeAirRef? nextEpisodeToAir;
  final EpisodeAirRef? lastEpisodeToAir;
  final List<RequestMediaItem> recommendations;
  final List<RequestMediaItem> similar;

  /// Why the request has no download yet (already in French), or null.
  final String? waitingMessage;

  /// Demandé, mais jamais parti chez le gestionnaire de téléchargement (une
  /// demande faite avant qu'il ne remplace Radarr, par exemple) : la fiche le
  /// dit en attente et propose « Redemander ». Faux avec un serveur ou un
  /// MediaHub plus ancien, et avec OnyxHub ou Seerr.
  final bool resendable;

  /// MediaHub est réglé mais n'a pas répondu : [status] ne dit alors que ce
  /// que la bibliothèque détient, pas où en est la demande. La fiche garde
  /// le statut qu'elle montrait. Faux avec un serveur plus ancien.
  final bool companionUnreachable;

  const RequestMediaDetails({
    required super.id,
    required super.mediaType,
    required super.title,
    required super.overview,
    required super.posterPath,
    required super.backdropPath,
    required super.releaseDate,
    required super.rating,
    required super.status,
    required this.runtime,
    required this.genres,
    required this.seasons,
    this.originalTitle,
    this.tagline,
    this.logoPath,
    this.studios = const [],
    this.countries = const [],
    this.originalLanguage,
    this.tmdbStatus,
    this.director,
    this.writers = const [],
    this.editors = const [],
    this.keywords = const [],
    this.trailerKey,
    this.budget,
    this.revenue,
    this.cast = const [],
    this.numberOfSeasons,
    this.numberOfEpisodes,
    this.nextEpisodeToAir,
    this.lastEpisodeToAir,
    this.recommendations = const [],
    this.similar = const [],
    this.waitingMessage,
    this.resendable = false,
    this.companionUnreachable = false,
  });

  factory RequestMediaDetails.fromJson(Map<String, dynamic> json) {
    final base = RequestMediaItem.fromJson(json);
    final seasons = json['seasons'] as List<dynamic>? ?? const [];
    final cast = json['cast'] as List<dynamic>? ?? const [];
    final recommendations =
        json['recommendations'] as List<dynamic>? ?? const [];
    final similar = json['similar'] as List<dynamic>? ?? const [];
    return RequestMediaDetails(
      id: base.id,
      mediaType: base.mediaType,
      title: base.title,
      overview: base.overview,
      posterPath: base.posterPath,
      backdropPath: base.backdropPath,
      releaseDate: base.releaseDate,
      rating: base.rating,
      status: base.status,
      runtime: json['runtime'] as int?,
      genres: (json['genres'] as List<dynamic>? ?? const []).cast<String>(),
      seasons: seasons
          .map((season) =>
              RequestSeason.fromJson(season as Map<String, dynamic>))
          .toList(),
      originalTitle: json['originalTitle'] as String?,
      tagline: json['tagline'] as String?,
      logoPath: json['logoPath'] as String?,
      studios: (json['studios'] as List<dynamic>? ?? const []).cast<String>(),
      countries:
          (json['countries'] as List<dynamic>? ?? const []).cast<String>(),
      originalLanguage: json['originalLanguage'] as String?,
      tmdbStatus:
          (json['tmdbStatus'] as String?) ?? (json['status'] as String?),
      director: json['director'] as String?,
      writers: (json['writers'] as List<dynamic>? ?? const []).cast<String>(),
      editors: (json['editors'] as List<dynamic>? ?? const []).cast<String>(),
      keywords: (json['keywords'] as List<dynamic>? ?? const []).cast<String>(),
      trailerKey: json['trailerKey'] as String?,
      budget: (json['budget'] as num?)?.toInt(),
      revenue: (json['revenue'] as num?)?.toInt(),
      cast: cast
          .map((member) =>
              RequestCastMember.fromJson(member as Map<String, dynamic>))
          .toList(),
      numberOfSeasons: json['numberOfSeasons'] as int?,
      numberOfEpisodes: json['numberOfEpisodes'] as int?,
      nextEpisodeToAir: _parseEpisodeAir(
          json['nextEpisodeToAir'] ?? json['next_episode_to_air']),
      lastEpisodeToAir: _parseEpisodeAir(
          json['lastEpisodeToAir'] ?? json['last_episode_to_air']),
      waitingMessage:
          (json['waiting'] as Map<String, dynamic>?)?['message'] as String?,
      resendable: json['resendable'] as bool? ?? false,
      companionUnreachable: json['companionUnreachable'] as bool? ?? false,
      recommendations: recommendations
          .map(
              (item) => RequestMediaItem.fromJson(item as Map<String, dynamic>))
          .toList(),
      similar: similar
          .map(
              (item) => RequestMediaItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }

  String? get logoUrl => logoPath == null || logoPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/original$logoPath';

  String get formattedRuntime {
    final minutes = runtime ?? 0;
    if (minutes <= 0) return '';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h <= 0) return '${m}m';
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }
}

EpisodeAirRef? _parseEpisodeAir(dynamic raw) {
  if (raw is Map) {
    return EpisodeAirRef.fromJson(Map<String, dynamic>.from(raw));
  }
  return null;
}
