/// Le détail par séance de « Mes stats » : `personal.sessions` de
/// `GET /api/me/stats`. Chaque lecture désigne son titre et son appareil par
/// leur rang, pour ne pas répéter mille fois la même affiche.
///
/// Un serveur plus ancien ne l'envoie pas ; la page garde alors sa forme
/// d'avant, sans filtres croisés (ADR 2027-01-02-fytroz-mes-stats-en-mosaique).
class PlaySessions {
  final List<SessionTitle> titles;
  final List<SessionDevice> devices;

  /// Dans l'ordre du temps. Elles remontent une période plus tôt que les
  /// autres chiffres, sauf « Depuis le début ».
  final List<PlaySession> plays;

  const PlaySessions({
    required this.titles,
    required this.devices,
    required this.plays,
  });

  static PlaySessions? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final titles = _objects(json['titles'], SessionTitle.fromJson);
    final devices = _objects(json['devices'], SessionDevice.fromJson);
    return PlaySessions(
      titles: titles,
      devices: devices,
      plays: [
        for (final play in _objects(json['plays'], PlaySession.tryParse))
          // Un rang hors des listes ne se rattache à rien.
          if (play != null &&
              play.title >= 0 &&
              play.title < titles.length &&
              play.device >= 0 &&
              play.device < devices.length)
            play,
      ],
    );
  }
}

class SessionTitle {
  /// La fiche à ouvrir ; nul quand le titre a quitté le catalogue.
  final int? id;
  final String title;
  final bool isMovie;
  final String posterUrl;

  /// L'année de sortie, 0 si le catalogue ne la connaît pas.
  final int year;

  /// Identifiants TMDB, que l'app nomme dans sa langue.
  final List<int> genres;
  final int episodesSeen;
  final int episodesTotal;

  /// Où en est un film commencé et pas fini, en pour cent ; 0 sinon.
  final int percent;

  const SessionTitle({
    this.id,
    required this.title,
    this.isMovie = false,
    this.posterUrl = '',
    this.year = 0,
    this.genres = const [],
    this.episodesSeen = 0,
    this.episodesTotal = 0,
    this.percent = 0,
  });

  /// Une série vue jusqu'au bout.
  bool get finished => episodesTotal > 0 && episodesSeen >= episodesTotal;

  factory SessionTitle.fromJson(Map<String, dynamic> json) => SessionTitle(
        id: json['id'] is num ? _int(json['id']) : null,
        title: _str(json['title']),
        isMovie: json['movie'] == true,
        posterUrl: _str(json['poster_url']),
        year: _int(json['year']),
        genres: [
          if (json['genres'] case final List<dynamic> ids)
            for (final id in ids)
              if (id is num) id.toInt(),
        ],
        episodesSeen: _int(json['episodes_seen']),
        episodesTotal: _int(json['episodes_total']),
        percent: _int(json['percent']),
      );
}

class SessionDevice {
  final String name;

  /// L'application, sans sa version.
  final String client;
  const SessionDevice(this.name, this.client);
  factory SessionDevice.fromJson(Map<String, dynamic> json) =>
      SessionDevice(_str(json['name']), _str(json['client']));
}

class PlaySession {
  final int title;
  final int device;

  /// Distingue deux épisodes d'une même série.
  final int media;

  /// L'heure de l'appareil, portée par une date UTC : elle se lit telle
  /// quelle, et un passage à l'heure d'été ne la décale pas.
  final DateTime at;
  final int watchedSeconds;

  const PlaySession({
    required this.title,
    required this.device,
    required this.media,
    required this.at,
    required this.watchedSeconds,
  });

  static PlaySession? tryParse(Map<String, dynamic> json) {
    final at = DateTime.tryParse('${_str(json['at'])}Z');
    if (at == null) return null;
    return PlaySession(
      title: _int(json['title']),
      device: _int(json['device']),
      media: _int(json['media']),
      at: at,
      watchedSeconds: _int(json['watched_seconds']),
    );
  }
}

int _int(Object? v) => v is num ? v.toInt() : 0;
String _str(Object? v) => v is String ? v : '';
List<T> _objects<T>(Object? v, T Function(Map<String, dynamic>) parse) => [
      if (v is List)
        for (final e in v)
          if (e is Map<String, dynamic>) parse(e),
    ];
