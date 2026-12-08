import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/media_subtitle_track.dart';
import '../../models/media_tracks.dart';
import '../api_client.dart';
import '../media_tracks_cache.dart';
import '../playback_access.dart';
import '../playback_preferences_storage.dart';
import 'cast_profile.dart';
import 'cast_receiver.dart';
import 'cast_seek.dart';

/// Ce que la télécommande dit du film diffusé.
@immutable
class CastMedia {
  const CastMedia({
    required this.id,
    required this.title,
    this.subtitle,
    this.posterUrl,
    this.durationSeconds = 0,
  });

  final int id;
  final String title;

  /// La ligne sous le titre : l'épisode d'une série.
  final String? subtitle;
  final String? posterUrl;

  /// 0 quand on ne le sait pas encore : la session le dira.
  final int durationSeconds;

  /// Ce que le récepteur garde du média, pour qu'une app rouverte pendant la
  /// diffusion sache ce qu'il lit ([CastPlayback.adopt]).
  Map<String, Object?> toResumeData(int sessionStart, int duration) => {
        'onyx_media': id,
        'onyx_title': title,
        if (subtitle != null) 'onyx_subtitle': subtitle,
        if (posterUrl != null) 'onyx_poster': posterUrl,
        'onyx_start': sessionStart,
        'onyx_duration': duration,
      };
}

/// Une diffusion en cours : le téléphone est la télécommande d'un téléviseur
/// qui lit une session HLS du serveur (ADR 2026-12-08-fytroz-diffusion-cast-
/// et-airplay).
///
/// Le serveur tient le « vu » et la progression : c'est le téléphone qui la
/// lui rapporte, comme le lecteur, à partir de la position que donne le
/// récepteur. Il ne décide rien lui-même.
class CastPlayback extends ChangeNotifier {
  CastPlayback._(this._api, this.receiver, this.media,
      {required this.progressEvery});

  /// La diffusion en cours, ou null. Une seule à la fois.
  static final ValueNotifier<CastPlayback?> current =
      ValueNotifier<CastPlayback?>(null);

  final ApiClient _api;
  final CastReceiver receiver;
  final CastMedia media;
  final Duration progressEvery;

  PlaybackAccess? _access;
  String? _sessionId;
  int _sessionStart = 0;
  int _sessionDuration = 0;
  MediaTracks? _tracks;
  StreamSubscription<CastReceiverStatus>? _statuses;
  Timer? _progressTimer;
  bool _closed = false;
  bool _rescued = false;
  bool _finishedReported = false;

  CastPhase _phase = CastPhase.loading;
  int _position = 0;
  int _audioIndex = 0;
  MediaSubtitleTrack? _subtitle;
  bool _reopening = false;

  CastPhase get phase => _phase;

  /// En secondes du fichier.
  int get position => _position;

  int get duration =>
      media.durationSeconds > 0 ? media.durationSeconds : _sessionDuration;

  /// Une session neuve se prépare (saut lointain, autre piste audio).
  bool get reopening => _reopening;
  bool get closed => _closed;
  List<MediaAudioTrack> get audioTracks => _tracks?.audio ?? const [];
  int get audioIndex => _audioIndex;
  List<MediaSubtitleTrack> get subtitleTracks =>
      _tracks?.subtitles ?? const [];
  MediaSubtitleTrack? get subtitle => _subtitle;

  /// Ce que la télécommande propose. Une Apple TV n'a que les sous-titres
  /// image, incrustés par le serveur : la session HLS ne publie pas de piste
  /// texte qu'AirPlay sache choisir, et le serveur n'incruste jamais le texte.
  List<MediaSubtitleTrack> get subtitleChoices =>
      receiver.kind == CastKind.airplay
          ? subtitleTracks.where((track) => track.image).toList()
          : subtitleTracks;

  /// Lance [media] sur [receiver], à [startSeconds] secondes du fichier.
  ///
  /// [audioIndex] est la position dans la liste des pistes du serveur, comme
  /// dans le lecteur. Remplace la diffusion en cours, s'il y en a une.
  static Future<CastPlayback> start({
    required ApiClient api,
    required CastReceiver receiver,
    required CastMedia media,
    int startSeconds = 0,
    int? audioIndex,
    String? subtitleLang,
    Duration progressEvery = const Duration(seconds: 10),
  }) async {
    await current.value?.stop();
    final playback =
        CastPlayback._(api, receiver, media, progressEvery: progressEvery);
    current.value = playback;
    try {
      await playback._begin(startSeconds, audioIndex, subtitleLang);
    } catch (_) {
      await playback.stop();
      rethrow;
    }
    return playback;
  }

  /// Reprend la main sur un téléviseur qui lit déjà : l'app a été fermée
  /// pendant la diffusion, et rouverte. [data] est ce que
  /// [CastMedia.toResumeData] avait confié au récepteur ; null s'il lit autre
  /// chose.
  ///
  /// Le ticket d'avant est perdu avec l'app (il ne se garde jamais sur
  /// l'appareil) : la session en cours finit sur le sien, que le téléviseur
  /// prolonge en lisant, et le premier saut lointain en ouvre une neuve.
  static CastPlayback? adopt({
    required ApiClient api,
    required CastReceiver receiver,
    required Map<String, Object?>? data,
    Duration progressEvery = const Duration(seconds: 10),
  }) {
    final id = data?['onyx_media'];
    final title = data?['onyx_title'];
    if (current.value != null || id is! int || title is! String) return null;
    final duration = data?['onyx_duration'];
    final start = data?['onyx_start'];
    final playback = CastPlayback._(
      api,
      receiver,
      CastMedia(
        id: id,
        title: title,
        subtitle: data?['onyx_subtitle'] as String?,
        posterUrl: data?['onyx_poster'] as String?,
        durationSeconds: duration is int ? duration : 0,
      ),
      progressEvery: progressEvery,
    );
    playback._sessionStart = start is int ? start : 0;
    playback._position = playback._sessionStart;
    current.value = playback;
    playback._listen();
    unawaited(playback._loadTracks());
    return playback;
  }

  Future<void> _begin(
      int startSeconds, int? audioIndex, String? subtitleLang) async {
    _position = startSeconds;
    await _loadTracks();
    _audioIndex = audioIndex ??
        PlaybackPreferencesStorage.pickAudioIndex(audioTracks,
            await PlaybackPreferencesStorage().loadDefaultAudioLang());
    if (subtitleLang != null) {
      for (final track in subtitleChoices) {
        if (track.lang == subtitleLang) _subtitle = track;
      }
    }
    _listen();
    await _open(startSeconds);
  }

  Future<void> _loadTracks() async {
    try {
      _tracks = await MediaTracksCache.load(_api, media.id);
      if (!_closed) notifyListeners();
    } catch (_) {
      // Sans la liste des pistes, la diffusion part sur la première piste
      // audio du fichier et sans sous-titres : mieux qu'aucune image.
      _tracks = null;
    }
  }

  void _listen() {
    _statuses = receiver.statuses.listen(_onStatus);
    _progressTimer = Timer.periodic(progressEvery, (_) => _report());
  }

  /// Ouvre une session qui commence à [startSeconds] et la donne au récepteur.
  ///
  /// [newTicket] : après un échec du récepteur. Un serveur redémarré a oublié
  /// ses tickets, et l'app croit encore le sien valide.
  Future<void> _open(int startSeconds, {bool newTicket = false}) async {
    if (newTicket) {
      unawaited(_access?.close());
      _access = null;
    }
    final access = await _freshAccess();
    final burn = (_subtitle?.image ?? false) ? _subtitle!.typedIndex : -1;
    final previousId = _sessionId;
    final session = await _api.startHlsSession(
      media.id,
      CastProfile.quality(receiver.kind),
      startSeconds: startSeconds,
      audioIndex: _audioIndex,
      burnSubtitleIndex: burn,
      access: access,
      capabilities: CastProfile.capabilities(receiver.kind),
      purge: false,
    );
    if (_closed) {
      await _api.destroyHlsSession(media.id, session.sessionId,
          access: access);
      return;
    }
    _sessionId = session.sessionId;
    _finishedReported = false;
    _sessionStart = session.startOffset;
    _sessionDuration = session.totalDuration.round();
    if (previousId != null && previousId != session.sessionId) {
      unawaited(_api.destroyHlsSession(media.id, previousId, access: access));
    }
    final texts = _textTracks(access);
    final wanted = _subtitle;
    final active = wanted == null || wanted.image
        ? null
        : texts.where((t) => t.language == wanted.lang).firstOrNull?.id;
    _position = _sessionStart;
    final left = _sessionDuration - _sessionStart;
    await receiver.load(CastLoad(
      url: session.masterUrl,
      title: media.title,
      subtitle: media.subtitle,
      duration: left > 0 ? Duration(seconds: left) : null,
      textTracks: texts,
      activeTextTrack: active,
      fmp4: CastProfile.fmp4(receiver.kind),
      resumeData: media.toResumeData(_sessionStart, duration),
    ));
  }

  /// Les sous-titres texte du fichier, en WebVTT décalé sur le début de la
  /// session. Les sous-titres image n'y sont pas : la session les incruste.
  List<CastTextTrack> _textTracks(PlaybackAccess access) {
    final tracks = <CastTextTrack>[];
    for (final track in subtitleTracks) {
      if (track.image) continue;
      tracks.add(CastTextTrack(
        id: tracks.length + 1,
        url: _api.getSubtitleUrl(media.id, track.lang,
            start: _sessionStart, access: access),
        name: track.name,
        // La clé de la piste, pas sa langue : deux pistes de même langue
        // (normale et forcée) restent distinctes.
        language: track.lang,
      ));
    }
    return tracks;
  }

  /// Le ticket de diffusion, ou un neuf si le téléphone a dormi plus que ce
  /// qu'il en sait : le serveur a pu le prolonger sans qu'il le voie, mais
  /// une URL ne se signe qu'avec un ticket que l'app croit valide.
  Future<PlaybackAccess> _freshAccess() async {
    final access = _access;
    if (access != null) {
      try {
        // `query` lève quand l'échéance connue de l'app est passée.
        if (access.query.isNotEmpty || access.isLegacy) return access;
      } on StateError {
        unawaited(access.close());
      }
    }
    final opened = await _api.openPlaybackAccess(media.id, forCast: true);
    _access = opened;
    return opened;
  }

  void _onStatus(CastReceiverStatus status) {
    if (_closed) return;
    if (!status.connected) {
      unawaited(stop());
      return;
    }
    if (!_reopening) {
      _position = _sessionStart + status.position.inSeconds;
      _phase = status.phase;
      // Il relit : une panne plus tard aura droit à sa relance, elle aussi.
      if (status.phase == CastPhase.playing) _rescued = false;
    }
    if (status.phase == CastPhase.ended) {
      // Un récepteur redit « terminé » tant qu'on ne lui donne rien d'autre :
      // le « vu » ne part qu'une fois par session.
      if (!_finishedReported) {
        _finishedReported = true;
        unawaited(_report(finished: true));
      }
    } else if (status.phase == CastPhase.failed && !_rescued && !_reopening) {
      // Une session reprise après une longue pause a pu être fermée par le
      // serveur (ADR-0033) : une seule nouvelle tentative, là où on en était,
      // tant qu'il n'a pas relu.
      _rescued = true;
      unawaited(_reopen(_position, newTicket: true));
    }
    notifyListeners();
  }

  Future<void> _report({bool finished = false}) async {
    if (!finished &&
        (_position <= 0 ||
            (_phase != CastPhase.playing && _phase != CastPhase.paused))) {
      return;
    }
    final total = duration;
    try {
      await _api.sendProgress(
        mediaId: media.id,
        currentPositionSeconds: finished && total > 0 ? total : _position,
        duration: total,
        isFinished: finished,
      );
    } catch (_) {
      // Le battement suivant renvoie la position : une coupure du réseau ne
      // perd que dix secondes de progression.
    }
  }

  Future<void> _reopen(int startSeconds, {bool newTicket = false}) async {
    _reopening = true;
    _phase = CastPhase.loading;
    _position = startSeconds;
    notifyListeners();
    try {
      await _open(startSeconds, newTicket: newTicket);
    } catch (_) {
      _phase = CastPhase.failed;
    } finally {
      _reopening = false;
      if (!_closed) notifyListeners();
    }
  }

  // --- Télécommande ----------------------------------------------------------

  Future<void> togglePlay() =>
      _phase == CastPhase.playing ? receiver.pause() : receiver.play();

  Future<void> seekTo(int target) async {
    final clamped = duration > 1 ? target.clamp(0, duration - 1) : target;
    final plan = CastSeekPlan.of(
      target: clamped,
      sessionStart: _sessionStart,
      playing: _position,
    );
    switch (plan) {
      case CastSeekWithin(:final offset):
        _position = clamped;
        notifyListeners();
        await receiver.seek(Duration(seconds: offset));
      case CastSeekReopen(:final start):
        await _reopen(start);
    }
  }

  Future<void> seekBy(int seconds) => seekTo(_position + seconds);

  /// La piste audio [index] de [audioTracks] : une session neuve, là où on en
  /// est. La session ne publie au récepteur que la piste demandée en premier,
  /// et un récepteur Cast ne dit pas toujours les autres.
  Future<void> chooseAudio(int index) async {
    if (index == _audioIndex || index < 0 || index >= audioTracks.length) {
      return;
    }
    _audioIndex = index;
    await _reopen(_position);
  }

  /// [track] parmi [subtitleChoices], ou aucun. Un sous-titre image
  /// s'incruste dans l'image : il demande une session neuve, comme le retirer.
  Future<void> chooseSubtitle(MediaSubtitleTrack? track) async {
    final wasBurned = _subtitle?.image ?? false;
    _subtitle = track;
    notifyListeners();
    final access = _access;
    if ((track?.image ?? false) || wasBurned || access == null) {
      await _reopen(_position);
      return;
    }
    final id = track == null
        ? null
        : _textTracks(access)
            .where((t) => t.language == track.lang)
            .firstOrNull
            ?.id;
    if (!await receiver.setTextTrack(id)) await _reopen(_position);
  }

  /// Arrête la diffusion, rapporte où on en était et rend le ticket.
  Future<void> stop() async {
    if (_closed) return;
    await _report();
    _closed = true;
    _progressTimer?.cancel();
    await _statuses?.cancel();
    if (identical(current.value, this)) current.value = null;
    try {
      await receiver.stop();
    } catch (_) {
      // Le téléviseur est peut-être déjà parti : il n'y a rien à arrêter.
    }
    final sessionId = _sessionId;
    final access = _access;
    if (sessionId != null && access != null) {
      await _api.destroyHlsSession(media.id, sessionId, access: access);
    }
    await access?.close();
    notifyListeners();
  }
}
