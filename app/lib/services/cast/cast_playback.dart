import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/media_subtitle_track.dart';
import '../../models/media_tracks.dart';
import '../api_client.dart';
import '../playback_access.dart';
import 'cast_preparation.dart';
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
      {required this.progressEvery, this.startLimit = defaultStartLimit});

  /// Ce qu'un écran AirPlay a pour faire avancer l'image avant qu'on le tienne
  /// pour incapable de lire ce flux. L'encodage d'un film 4K met quelques
  /// secondes à partir : au-dessous, on accuserait l'écran à la place du
  /// serveur.
  static const Duration defaultStartLimit = Duration(seconds: 12);

  /// La diffusion en cours, ou null. Une seule à la fois.
  static final ValueNotifier<CastPlayback?> current =
      ValueNotifier<CastPlayback?>(null);

  final ApiClient _api;
  final CastReceiver receiver;
  final CastMedia media;
  final Duration progressEvery;
  final Duration startLimit;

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

  /// Le récepteur a reçu notre flux. Avant, ce qu'il dit parle de ce qu'il
  /// lisait encore ([replace]).
  bool _loaded = false;

  /// Un écran AirPlay qui refuse un flux ne le dit pas toujours : il reste en
  /// attente. [_startTimer] le constate, et la session suivante est
  /// [_compatible].
  Timer? _startTimer;
  bool _started = false;
  bool _compatible = false;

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

  /// Ce que la télécommande propose ([CastProfile.subtitles]).
  List<MediaSubtitleTrack> get subtitleChoices =>
      CastProfile.subtitles(receiver.kind, subtitleTracks);

  /// Lance [media] sur [receiver], à [startSeconds] secondes du fichier.
  ///
  /// [audioIndex] est la position dans la liste des pistes du serveur, comme
  /// dans le lecteur. Remplace la diffusion en cours, s'il y en a une.
  ///
  /// [preparation] : ce que l'appelant a demandé d'avance au serveur ; il le
  /// rend lui-même. [audioIndex] et [subtitleLang] sont alors les siens.
  static Future<CastPlayback> start({
    required ApiClient api,
    required CastReceiver receiver,
    required CastMedia media,
    int startSeconds = 0,
    int? audioIndex,
    String? subtitleLang,
    CastPreparation? preparation,
    Duration progressEvery = const Duration(seconds: 10),
    Duration startLimit = defaultStartLimit,
  }) async {
    final previous = current.value;
    if (previous != null) {
      await previous._end(
          keepReceiver: identical(previous.receiver, receiver));
    }
    final playback = CastPlayback._(api, receiver, media,
        progressEvery: progressEvery, startLimit: startLimit);
    current.value = playback;
    try {
      await playback._begin(
          startSeconds,
          preparation ??
              CastPreparation(
                api: api,
                mediaId: media.id,
                audioIndex: audioIndex,
                subtitleLang: subtitleLang,
              ));
    } catch (_) {
      await playback.stop();
      rethrow;
    }
    return playback;
  }

  /// Lance [media] à la place de ce que lit le téléviseur, sans s'en
  /// déconnecter.
  Future<CastPlayback> replace(CastMedia media, {int startSeconds = 0}) async {
    if (_closed) throw StateError('la diffusion est arrêtée');
    return start(
      api: _api,
      receiver: receiver,
      media: media,
      startSeconds: startSeconds,
      progressEvery: progressEvery,
      startLimit: startLimit,
    );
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
    playback._loaded = true;
    current.value = playback;
    playback._listen();
    unawaited(playback._adoptTracks());
    return playback;
  }

  Future<void> _begin(int startSeconds, CastPreparation preparation) async {
    _position = startSeconds;
    _listen();
    preparation.warm();
    final choices = await preparation.choose(receiver.kind);
    _tracks = choices.tracks;
    _audioIndex = choices.audioIndex;
    _subtitle = choices.subtitle;
    _access = await preparation.takeAccess();
    final ready = await preparation.takeSession(receiver.kind, startSeconds);
    await _open(startSeconds, ready: ready);
  }

  Future<void> _adoptTracks() async {
    _tracks = await CastPreparation.loadTracks(_api, media.id);
    if (!_closed) notifyListeners();
  }

  void _listen() {
    _statuses = receiver.statuses.listen(_onStatus);
    _progressTimer = Timer.periodic(progressEvery, (_) => _report());
  }

  /// Ouvre une session qui commence à [startSeconds] et la donne au récepteur.
  ///
  /// [newTicket] : après un échec du récepteur. Un serveur redémarré a oublié
  /// ses tickets, et l'app croit encore le sien valide. [ready] : la session
  /// déjà ouverte pendant que l'on choisissait l'écran.
  Future<void> _open(int startSeconds,
      {bool newTicket = false, HlsSession? ready}) async {
    if (newTicket) {
      unawaited(_access?.close());
      _access = null;
    }
    final access = await _freshAccess();
    final previousId = _sessionId;
    final session = ready ??
        await openCastSession(
          _api,
          media.id,
          kind: receiver.kind,
          startSeconds: startSeconds,
          audioIndex: _audioIndex,
          subtitle: _subtitle,
          access: access,
          compatible: _compatible,
        );
    if (_closed) {
      await _api.destroyHlsSession(media.id, session.sessionId,
          access: access);
      await access.close();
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
    _loaded = true;
    _watchStart();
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

  /// Laisse [startLimit] à un écran AirPlay pour faire avancer l'image, puis
  /// lui donne une session que tous savent lire ; si elle n'avance pas non
  /// plus, la diffusion a échoué. Un Chromecast, lui, dit ses échecs, et
  /// reçoit déjà ce que tous lisent.
  void _watchStart() {
    _startTimer?.cancel();
    if (receiver.kind != CastKind.airplay) return;
    _startTimer = Timer(startLimit, () {
      if (_closed || _reopening || _phase == CastPhase.paused) return;
      debugPrint('CastPlayback: nothing plays after ${startLimit.inSeconds}s, '
          'compatible=$_compatible');
      if (_compatible) {
        _phase = CastPhase.failed;
        notifyListeners();
        return;
      }
      _compatible = true;
      unawaited(_reopen(_position));
    });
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
    if (!_loaded) return;
    if (!_reopening) {
      _position = _sessionStart + status.position.inSeconds;
      _phase = status.phase;
      if (status.phase == CastPhase.playing) {
        // Il relit : une panne plus tard aura droit à sa relance, elle aussi.
        _rescued = false;
        // L'horloge avance vraiment : un écran qui refuse le flux passe lui
        // aussi par « lecture » un instant.
        if (status.position > const Duration(milliseconds: 500)) {
          _started = true;
          _startTimer?.cancel();
        }
      }
    }
    if (status.phase == CastPhase.ended && !_reopening) {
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
      // Il n'a jamais rien lu : c'est le flux qu'il refuse, pas une session
      // fermée.
      if (receiver.kind == CastKind.airplay && !_started) _compatible = true;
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
  Future<void> stop() => _end();

  /// [keepReceiver] : une autre lecture prend la suite sur le même téléviseur,
  /// qui reste connecté.
  Future<void> _end({bool keepReceiver = false}) async {
    if (_closed) return;
    // Fermée d'abord : ce que le téléviseur dirait pendant l'envoi de la
    // position (« terminé », quand un autre titre arrive) ne compte plus.
    _closed = true;
    final reported = _report();
    _progressTimer?.cancel();
    _startTimer?.cancel();
    await _statuses?.cancel();
    if (keepReceiver) {
      // La suivante prend sa place dans [current] : la télécommande n'annonce
      // pas une fin entre les deux, et n'attend pas le ménage de celle-ci.
      unawaited(reported);
      unawaited(_release());
      return;
    }
    if (identical(current.value, this)) current.value = null;
    try {
      await receiver.stop();
    } catch (_) {
      // Le téléviseur est peut-être déjà parti : il n'y a rien à arrêter.
    }
    await reported;
    await _release();
    notifyListeners();
  }

  /// Ferme la session et rend le ticket.
  Future<void> _release() async {
    final sessionId = _sessionId;
    final access = _access;
    if (sessionId != null && access != null) {
      await _api.destroyHlsSession(media.id, sessionId, access: access);
    }
    await access?.close();
  }
}
