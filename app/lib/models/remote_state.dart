import 'remote_control.dart';

// Les bornes de `server/handlers/remote_state.go` : un état qui les dépasse
// est refusé en entier. Un titre trop long se coupe plutôt que de priver la
// télécommande de tout le reste.
const _maxTextRunes = 300;
const _maxTracks = 64;
const _maxUrlBytes = 2048;
const _maxRate = 4.0;
const _maxPromptSeconds = 600;

String _text(String value) {
  final runes = value.runes;
  return runes.length <= _maxTextRunes
      ? value
      : String.fromCharCodes(runes.take(_maxTextRunes));
}

/// Une adresse trop longue ne se coupe pas : elle ne mènerait nulle part.
String _url(String value) => value.length > _maxUrlBytes ? '' : value;

/// Où en est le lecteur d'un appareil.
enum RemotePlayerPhase {
  /// Aucun lecteur ouvert.
  idle('idle'),

  /// Le lecteur s'ouvre ou change de titre.
  starting('starting'),
  playing('playing'),
  paused('paused'),
  buffering('buffering');

  const RemotePlayerPhase(this.wire);

  final String wire;

  /// La phase d'un lecteur ouvert : [ready] quand la première image est là,
  /// [wantsPlay] la dernière demande, [waiting] le moteur qui cherche ou
  /// remplit son tampon.
  ///
  /// La demande prime sur le moteur : un lecteur en pause qui cherche reste
  /// « en pause ». Dit « en tampon », il montrait au téléphone le bouton
  /// pause, et l'appui suivant, voulu comme « lecture », repartait en pause
  /// (essais du 2026-12-03 : +10 s puis lecture, la télé restait arrêtée).
  static RemotePlayerPhase of({
    required bool ready,
    required bool wantsPlay,
    required bool waiting,
  }) {
    if (!ready) return starting;
    if (!wantsPlay) return paused;
    return waiting ? buffering : playing;
  }

  static RemotePlayerPhase parse(Object? wire) {
    for (final value in values) {
      if (value.wire == wire) return value;
    }
    return idle;
  }
}

/// Le titre qu'un appareil lit, tel que sa télécommande le montre.
class RemoteMediaInfo {
  const RemoteMediaInfo({
    required this.id,
    required this.title,
    this.showTitle = '',
    this.season = 0,
    this.episode = 0,
    this.posterUrl = '',
    this.backdropUrl = '',
  });

  final int id;
  final String title;

  /// Vide pour un film.
  final String showTitle;
  final int season;
  final int episode;
  final String posterUrl;
  final String backdropUrl;

  factory RemoteMediaInfo.fromJson(Map<String, dynamic> json) =>
      RemoteMediaInfo(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        showTitle: json['show_title'] as String? ?? '',
        season: (json['season'] as num?)?.toInt() ?? 0,
        episode: (json['episode'] as num?)?.toInt() ?? 0,
        posterUrl: json['poster_url'] as String? ?? '',
        backdropUrl: json['backdrop_url'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': _text(title),
        'show_title': _text(showTitle),
        'season': season < 0 ? 0 : season,
        'episode': episode < 0 ? 0 : episode,
        'poster_url': _url(posterUrl),
        'backdrop_url': _url(backdropUrl),
      };
}

/// L'épisode précédent ou suivant que le lecteur propose.
class RemoteEpisodeRef {
  const RemoteEpisodeRef({required this.id, required this.title});

  final int id;
  final String title;

  static RemoteEpisodeRef? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = (json['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return null;
    return RemoteEpisodeRef(id: id, title: json['title'] as String? ?? '');
  }

  Map<String, dynamic> toJson() => {'id': id, 'title': _text(title)};
}

/// Une piste audio ou de sous-titres que le lecteur propose.
class RemoteTrack {
  const RemoteTrack({
    required this.id,
    required this.label,
    this.selected = false,
  });

  /// Court et sans espace : `[A-Za-z0-9._:-]{1,64}` (voir
  /// `remotecast.ValidTrack`).
  final String id;
  final String label;
  final bool selected;

  factory RemoteTrack.fromJson(Map<String, dynamic> json) => RemoteTrack(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        selected: json['selected'] == true,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'label': _text(label), 'selected': selected};

  /// Au plus [_maxTracks], et une seule choisie : la première.
  static List<Map<String, dynamic>> listToJson(List<RemoteTrack> tracks) {
    var chosen = false;
    return [
      for (final track in tracks.take(_maxTracks))
        {
          ...track.toJson(),
          'selected': track.selected && !chosen && (chosen = true),
        },
    ];
  }

  static List<RemoteTrack> listFromJson(Object? json) => [
        if (json is List)
          for (final item in json)
            if (item is Map<String, dynamic>) RemoteTrack.fromJson(item),
      ];
}

/// Ce que le lecteur d'un appareil annonce à sa télécommande
/// (`PUT /api/me/remote/state`).
class RemotePlayerState {
  const RemotePlayerState({
    required this.playback,
    this.media,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.rate = 0,
    this.skipIntro = false,
    this.nextEpisode,
    this.previousEpisode,
    this.audio = const [],
    this.subtitles = const [],
    this.prompt,
    this.promptSeconds = 0,
  });

  /// Aucun lecteur ouvert.
  static const idle = RemotePlayerState(playback: RemotePlayerPhase.idle);

  final RemotePlayerPhase playback;
  final RemoteMediaInfo? media;

  /// La position au moment de la publication ; elle avance à [rate].
  final Duration position;
  final Duration duration;

  /// 1 en lecture, 0 en pause ou en attente.
  final double rate;

  /// Le bouton « Passer l'intro » est affiché.
  final bool skipIntro;
  final RemoteEpisodeRef? nextEpisode;
  final RemoteEpisodeRef? previousEpisode;
  final List<RemoteTrack> audio;
  final List<RemoteTrack> subtitles;

  /// La question affichée, et le temps qu'il lui reste ([promptSeconds]).
  final RemotePrompt? prompt;
  final int promptSeconds;

  factory RemotePlayerState.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    return RemotePlayerState(
      playback: RemotePlayerPhase.parse(json['playback']),
      media: media is Map<String, dynamic>
          ? RemoteMediaInfo.fromJson(media)
          : null,
      position:
          Duration(milliseconds: (json['position_ms'] as num?)?.toInt() ?? 0),
      duration:
          Duration(milliseconds: (json['duration_ms'] as num?)?.toInt() ?? 0),
      rate: (json['rate'] as num?)?.toDouble() ?? 0,
      skipIntro: json['skip_intro'] == true,
      nextEpisode: RemoteEpisodeRef.fromJson(json['next_episode']),
      previousEpisode: RemoteEpisodeRef.fromJson(json['previous_episode']),
      audio: RemoteTrack.listFromJson(json['audio']),
      subtitles: RemoteTrack.listFromJson(json['subtitles']),
      prompt: RemotePrompt.parse(json['prompt']),
      promptSeconds: (json['prompt_seconds'] as num?)?.toInt() ?? 0,
    );
  }

  /// Ce que le serveur accepte : sans titre, un lecteur n'a rien à montrer
  /// et part comme [idle].
  Map<String, dynamic> toJson() {
    final media = this.media;
    if (playback == RemotePlayerPhase.idle || media == null || media.id <= 0) {
      return {'playback': RemotePlayerPhase.idle.wire};
    }
    return {
      'playback': playback.wire,
      'media': media.toJson(),
      'position_ms': position.isNegative ? 0 : position.inMilliseconds,
      'duration_ms': duration.isNegative ? 0 : duration.inMilliseconds,
      'rate': rate.isNaN ? 0.0 : rate.clamp(0.0, _maxRate),
      'skip_intro': skipIntro,
      if (nextEpisode != null && nextEpisode!.id > 0)
        'next_episode': nextEpisode!.toJson(),
      if (previousEpisode != null && previousEpisode!.id > 0)
        'previous_episode': previousEpisode!.toJson(),
      'audio': RemoteTrack.listToJson(audio),
      'subtitles': RemoteTrack.listToJson(subtitles),
      'prompt': prompt?.wire ?? '',
      'prompt_seconds':
          prompt == null ? 0 : promptSeconds.clamp(0, _maxPromptSeconds),
    };
  }
}

/// Une réponse de `GET /api/me/remote/devices/:id/state` : l'état d'un
/// appareil et sa présence.
class RemoteStateUpdate {
  const RemoteStateUpdate({
    required this.version,
    required this.reachable,
    required this.otherProfile,
    required this.age,
    this.state,
  });

  /// À redonner pour attendre l'état suivant.
  final int version;
  final bool reachable;

  /// L'appareil affiche une autre personne : [state] est nul.
  final bool otherProfile;

  /// Depuis quand [state] a été publié : la position a avancé d'autant à
  /// [RemotePlayerState.rate].
  final Duration age;
  final RemotePlayerState? state;

  factory RemoteStateUpdate.fromJson(Map<String, dynamic> json) {
    final state = json['state'];
    return RemoteStateUpdate(
      version: (json['version'] as num?)?.toInt() ?? 0,
      reachable: json['reachable'] == true,
      otherProfile: json['other_profile'] == true,
      age: Duration(milliseconds: (json['age_ms'] as num?)?.toInt() ?? 0),
      state: state is Map<String, dynamic>
          ? RemotePlayerState.fromJson(state)
          : null,
    );
  }
}
