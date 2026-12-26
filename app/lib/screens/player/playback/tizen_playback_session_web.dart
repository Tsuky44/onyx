import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../../../services/tizen_host.dart';
import '../playback_profile.dart';
import '../web/web_playback.dart';
import 'playback_session.dart';
import 'tizen_avplay_bridge_web.dart';
import 'tizen_avplay_parser.dart';
import 'webos_playback_session_web.dart';

PlaybackSession createTizenPlaybackSession() => TizenPlaybackSession();

/// [PlaybackSession] d'un téléviseur Samsung (Tizen).
///
/// Deux chemins selon la source :
/// - **Direct Play** (fichier brut sur un téléviseur exposant `webapis.avplay`) :
///   le flux est confié au lecteur matériel AVPlay via `<object
///   type="application/avplayer">`. Il décode le Matroska, le HEVC 10 bits,
///   le HDR10/HDR10+ et change de piste audio à la volée sans ré-encodage, tout
///   en libérant explicitement le décodeur (`stop` + `close`) et en gérant la
///   mise en veille (`suspend` / `restore`) comme l'exige la QA Samsung.
/// - **Repli HLS** (`.m3u8` produit par le transcodeur JIT d'Onyx, ou test sur
///   un navigateur sans `$WEBAPIS`) : délégué à [WebOSPlaybackSession]
///   (`<video>` + `hls.js` local embarqué dans le `.wgt` via `WebPlayback`).
class TizenPlaybackSession implements PlaybackSession {
  TizenPlaybackSession() : _avViewType = 'onyx-tizen-avplay-${_nextView++}' {
    _avObject = web.document.createElement('object') as web.HTMLObjectElement
      ..id = 'av-player'
      ..type = 'application/avplayer';
    _avObject.style
      ..width = '100%'
      ..height = '100%'
      ..position = 'fixed'
      ..top = '0'
      ..left = '0'
      ..backgroundColor = 'transparent'
      ..pointerEvents = 'none';
    ui_web.platformViewRegistry
        .registerViewFactory(_avViewType, (int _) => _avObject);
    _listenVisibility();
  }

  static int _nextView = 0;

  final String _avViewType;
  late final web.HTMLObjectElement _avObject;

  WebOSPlaybackSession? _fallback;
  final List<StreamSubscription<dynamic>> _fallbackSubs = [];
  StreamSubscription<web.Event>? _visibilitySub;

  final _positions = StreamController<Duration>.broadcast();
  final _durations = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _completions = StreamController<void>.broadcast();
  final _tracks = StreamController<void>.broadcast();
  final _videoParams = StreamController<PlaybackVideoParams>.broadcast();
  final _firstFrames = StreamController<void>.broadcast();
  final _failures = StreamController<PlaybackFailure>.broadcast();

  bool _usingAvPlay = false;
  bool _avOpen = false;
  bool _avPrepared = false;
  bool _avSuspended = false;
  bool _avPlaying = false;
  bool _avBuffering = false;
  bool _firstFrameSent = false;
  bool _disposed = false;

  Duration _avPosition = Duration.zero;
  Duration _avDuration = Duration.zero;
  Duration? _pendingStart;

  /// Le point de reprise confié à AVPlay avant la préparation, tant que la
  /// première position rapportée ne l'a pas confirmé.
  Duration? _expectedStart;

  /// Distingue la recherche en cours de celles qu'elle remplace : la réponse
  /// d'une ancienne n'éteint pas l'attente de la nouvelle.
  int _seekGeneration = 0;
  double _volume = 100;
  BoxFit _fit = BoxFit.contain;
  PlaybackVideoParams _avVideoParams = PlaybackVideoParams.unknown;
  List<PlaybackTrack> _avAudioTracks = const [];
  PlaybackTrack? _avCurrentAudio;
  List<String> _preferredLanguages = const [];

  /// Compteur incrémenté à chaque ouverture/arrêt pour ignorer les callbacks
  /// asynchrones (`prepareAsync`) d'une source déjà remplacée.
  int _openGeneration = 0;

  // --- Surface -----------------------------------------------------------

  @override
  Widget buildSurface({
    Key? key,
    required BoxFit fit,
    double? aspectRatio,
    Rect? activeArea,
  }) {
    _fit = fit;
    if (_usingAvPlay) {
      _applyDisplayMethod(fit);
      return SizedBox.expand(
        key: key,
        child: HtmlElementView(viewType: _avViewType),
      );
    }
    return _ensureFallback().buildSurface(
      key: key,
      fit: fit,
      aspectRatio: aspectRatio,
      activeArea: activeArea,
    );
  }

  /// Les sous-titres sont peints au-dessus par `LiveSubtitleLayer` (comme sur
  /// webOS), ce qui fonctionne à l'identique en AVPlay et en HLS.
  @override
  void setSubtitlePadding(EdgeInsets padding,
      {Duration duration = Duration.zero}) {}

  // --- Commandes ---------------------------------------------------------

  @override
  Future<void> prepare() async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _visibilitySub?.cancel();
    _visibilitySub = null;
    for (final sub in _fallbackSubs) {
      await sub.cancel();
    }
    _fallbackSubs.clear();
    await _fallback?.dispose();
    _fallback = null;
    _avObject.remove();
    TizenHost.setVideoPlaneTransparent(false);
    for (final controller in <StreamController<dynamic>>[
      _positions,
      _durations,
      _playing,
      _buffering,
      _completions,
      _tracks,
      _videoParams,
      _firstFrames,
      _failures,
    ]) {
      await controller.close();
    }
  }

  @override
  Future<void> open(String url, {Duration? start, bool play = false}) async {
    final gen = ++_openGeneration;
    await _stopAvPlay();
    WebPlayback.releaseAllHlsSessions();

    final isHls = url.contains('.m3u8');
    final useAv = !isHls && TizenHost.hasAvPlay;

    if (!useAv) {
      _usingAvPlay = false;
      TizenHost.setVideoPlaneTransparent(false);
      await _ensureFallback().open(url, start: start, play: play);
      return;
    }

    await _fallback?.stop();
    _usingAvPlay = true;
    _avPrepared = false;
    _avSuspended = false;
    _firstFrameSent = false;
    _avPosition = start ?? Duration.zero;
    _avDuration = Duration.zero;
    _avAudioTracks = const [];
    _avCurrentAudio = null;
    _avVideoParams = PlaybackVideoParams.unknown;
    _pendingStart = (start != null && start > Duration.zero) ? start : null;
    _setAvBuffering(true);
    TizenHost.setVideoPlaneTransparent(true);

    final av = avPlayObject();
    if (av == null) {
      _emitFailure(
        PlaybackFailureKind.unknown,
        'AVPlay: webapis.avplay unavailable on open',
      );
      return;
    }

    try {
      av.callMethod('open'.toJS, url.toJS);
      _avOpen = true;
      _applyDisplayRect(av);
      _applyDisplayMethod(_fit);
      _attachAvListeners(av, gen);

      // Avant la préparation : AVPlay remplit alors son tampon au point de
      // reprise, au lieu de charger le début du film pour le jeter.
      final early = _pendingStart;
      if (early != null && _startAt(av, early)) {
        _pendingStart = null;
        _expectedStart = early;
      }

      final completer = Completer<void>();
      final onSuccess = () {
        if (!completer.isCompleted) completer.complete();
      }.toJS;
      final onError = (JSAny? err) {
        if (!completer.isCompleted) {
          completer.completeError(err?.toString() ?? 'AVPlay prepareAsync error');
        }
      }.toJS;
      av.callMethod('prepareAsync'.toJS, onSuccess, onError);
      await completer.future;

      if (_disposed || gen != _openGeneration) return;
      _avPrepared = true;
      _readAvMetadata(av);

      final seekStart = _pendingStart;
      _pendingStart = null;
      if (seekStart != null && seekStart > Duration.zero) {
        // Samsung demande d'attendre la réponse avant toute autre commande :
        // `play` part juste après.
        _expectedStart = null;
        await _callAvSeek(av, seekStart);
        if (_disposed || gen != _openGeneration) return;
      }

      if (play) {
        av.callMethod('play'.toJS);
        _setAvPlaying(true);
      }
      _setAvBuffering(false);
    } catch (error) {
      if (_disposed || gen != _openGeneration) return;
      final message = error.toString();
      debugPrint('TizenAVPlay: échec ouverture ($message)');
      _emitFailure(classifyAvPlayError(message), 'AVPlay: $message');
    }
  }

  @override
  Future<void> play() async {
    if (!_usingAvPlay) {
      await _fallback?.play();
      return;
    }
    final av = avPlayObject();
    if (av == null || !_avPrepared) return;
    try {
      av.callMethod('play'.toJS);
      _setAvPlaying(true);
    } catch (error) {
      debugPrint('TizenAVPlay: play() refusé ($error)');
    }
  }

  @override
  Future<void> pause() async {
    if (!_usingAvPlay) {
      await _fallback?.pause();
      return;
    }
    final av = avPlayObject();
    if (av == null || !_avPrepared) return;
    try {
      av.callMethod('pause'.toJS);
      _setAvPlaying(false);
    } catch (error) {
      debugPrint('TizenAVPlay: pause() refusé ($error)');
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (!_usingAvPlay) {
      await _fallback?.seek(position);
      return;
    }
    final av = avPlayObject();
    if (av == null || !_avPrepared) {
      _pendingStart = position;
      return;
    }
    _expectedStart = null;
    _setAvBuffering(true);
    _avPosition = position;
    _emit(_positions, position);
    unawaited(_callAvSeek(av, position));
  }

  /// Sur un téléviseur Samsung, le volume matériel appartient à la télécommande
  /// (touches Volume+/Volume- du téléviseur). On mémorise la valeur pour
  /// l'interface sans altérer la sortie TV.
  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0, 100);
    if (!_usingAvPlay) await _fallback?.setVolume(_volume);
  }

  @override
  Future<void> setGain(double gain) async {
    if (!_usingAvPlay) await _fallback?.setGain(gain);
  }

  @override
  Future<void> setRate(double rate) async {
    if (!_usingAvPlay) {
      await _fallback?.setRate(rate);
      return;
    }
    final av = avPlayObject();
    if (av == null || !_avPrepared) return;
    try {
      // AVPlay accepte des vitesses positives (1, 2, 4…) ; 1 est la normale.
      av.callMethod('setSpeed'.toJS, rate.toJS);
    } catch (error) {
      debugPrint('TizenAVPlay: setSpeed($rate) refusé ($error)');
    }
  }

  @override
  Future<void> setAudioTrack(PlaybackTrack track) async {
    if (!_usingAvPlay) {
      await _fallback?.setAudioTrack(track);
      return;
    }
    final av = avPlayObject();
    final index = int.tryParse(track.id);
    if (av == null || !_avPrepared || index == null) return;
    try {
      av.callMethod('setSelectTrack'.toJS, 'AUDIO'.toJS, index.toJS);
      _avCurrentAudio = track;
      _emit(_tracks, null);
    } catch (error) {
      debugPrint('TizenAVPlay: setSelectTrack(AUDIO, $index) refusé ($error)');
    }
  }

  @override
  Future<void> setSubtitles(SubtitleSelection selection) async {
    if (!_usingAvPlay) {
      await _fallback?.setSubtitles(selection);
    }
  }

  @override
  Future<void> stop() async {
    _openGeneration++;
    await _stopAvPlay();
    await _fallback?.stop();
    TizenHost.setVideoPlaneTransparent(false);
  }

  // --- État --------------------------------------------------------------

  @override
  bool get isPlaying =>
      _usingAvPlay ? _avPlaying : (_fallback?.isPlaying ?? false);

  @override
  bool get isBuffering =>
      _usingAvPlay ? _avBuffering : (_fallback?.isBuffering ?? false);

  @override
  Duration get position =>
      _usingAvPlay ? _avPosition : (_fallback?.position ?? Duration.zero);

  @override
  Duration get duration =>
      _usingAvPlay ? _avDuration : (_fallback?.duration ?? Duration.zero);

  @override
  Duration get bufferedAhead =>
      _usingAvPlay ? Duration.zero : (_fallback?.bufferedAhead ?? Duration.zero);

  @override
  Future<int?> receivingBps() async => null;

  @override
  double get volume => _usingAvPlay ? _volume : (_fallback?.volume ?? _volume);

  @override
  PlaybackVideoParams get videoParams => _usingAvPlay
      ? _avVideoParams
      : (_fallback?.videoParams ?? PlaybackVideoParams.unknown);

  @override
  List<PlaybackTrack> get audioTracks =>
      _usingAvPlay ? _avAudioTracks : (_fallback?.audioTracks ?? const []);

  @override
  List<PlaybackTrack> get subtitleTracks => const [];

  @override
  PlaybackTrack? get currentAudioTrack =>
      _usingAvPlay ? _avCurrentAudio : _fallback?.currentAudioTrack;

  @override
  PlaybackTrack? get currentSubtitleTrack => null;

  // --- Flux --------------------------------------------------------------

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<Duration> get durations => _durations.stream;

  @override
  Stream<bool> get playingChanges => _playing.stream;

  @override
  Stream<bool> get bufferingChanges => _buffering.stream;

  @override
  Stream<void> get completions => _completions.stream;

  @override
  Stream<void> get trackChanges => _tracks.stream;

  @override
  Stream<PlaybackVideoParams> get videoParamChanges => _videoParams.stream;

  @override
  Stream<void> get firstFrames => _firstFrames.stream;

  @override
  Stream<PlaybackFailure> get failures => _failures.stream;

  // --- Réglages propres au moteur ----------------------------------------

  @override
  Future<void> applyDirectPlayTuning(PlaybackProfile profile) async {}

  @override
  Future<void> applyStreamingTuning(PlaybackProfile profile,
      {bool sourceReady = false}) async {}

  @override
  Future<PlaybackDiagnostics> readDiagnostics() async {
    if (!_usingAvPlay && _fallback != null) {
      final diag = await _fallback!.readDiagnostics();
      return PlaybackDiagnostics(
        hardwareDecoder: 'tizen (hls.js)',
        droppedByDecoder: diag.droppedByDecoder,
        renderedFrames: diag.renderedFrames,
        estimatedFps: diag.estimatedFps,
      );
    }
    return const PlaybackDiagnostics(hardwareDecoder: 'tizen (avplay)');
  }

  @override
  Future<void> setPreferredAudioLanguages(List<String> priorities) async {
    _preferredLanguages = [for (final p in priorities) p.toLowerCase()];
    await _fallback?.setPreferredAudioLanguages(priorities);
  }

  @override
  Future<void> setExactSeek(bool exact) async {}

  @override
  Future<void> overrideDuration(Duration total) async {
    if (_usingAvPlay && _avDuration == Duration.zero && total > Duration.zero) {
      _avDuration = total;
      _emit(_durations, total);
    }
  }

  /// Le réseau de ce moteur n'a pas de connexion à préparer à part.
  @override
  Future<void> warmConnection(String origin) async {}

  @override
  Future<void> onPictureLive() async {}

  @override
  Future<void> useDolbyVisionOutput() async {}

  // --- Interne AVPlay ----------------------------------------------------

  void _applyDisplayRect(JSObject av) {
    try {
      final width = web.window.innerWidth > 0 ? web.window.innerWidth : 1920;
      final height = web.window.innerHeight > 0 ? web.window.innerHeight : 1080;
      av.callMethod(
        'setDisplayRect'.toJS,
        0.toJS,
        0.toJS,
        width.toJS,
        height.toJS,
      );
    } catch (error) {
      debugPrint('TizenAVPlay: setDisplayRect refusé ($error)');
    }
  }

  void _applyDisplayMethod(BoxFit fit) {
    final av = avPlayObject();
    if (av == null || !_avOpen) return;
    try {
      av.callMethod('setDisplayMethod'.toJS, avPlayDisplayMethod(fit).toJS);
    } catch (error) {
      debugPrint('TizenAVPlay: setDisplayMethod refusé ($error)');
    }
  }

  void _attachAvListeners(JSObject av, int gen) {
    final listener = JSObject();
    listener.setProperty(
      'onbufferingstart'.toJS,
      () {
        if (_disposed || gen != _openGeneration) return;
        _setAvBuffering(true);
      }.toJS,
    );
    listener.setProperty(
      'onbufferingprogress'.toJS,
      (JSNumber _) {
        if (_disposed || gen != _openGeneration) return;
        _setAvBuffering(true);
      }.toJS,
    );
    listener.setProperty(
      'onbufferingcomplete'.toJS,
      () {
        if (_disposed || gen != _openGeneration) return;
        _setAvBuffering(false);
        // Seulement lecture lancée : le tampon se remplit aussi pendant la
        // préparation, sans image. Le cache se levait sur du noir, et une
        // panne survenue ensuite n'ouvrait plus le repli du démarrage.
        if (!_firstFrameSent && _avPlaying) {
          _firstFrameSent = true;
          _emit(_firstFrames, null);
        }
      }.toJS,
    );
    listener.setProperty(
      'oncurrentplaytime'.toJS,
      (JSNumber ms) {
        if (_disposed || gen != _openGeneration) return;
        final pos = Duration(milliseconds: ms.toDartInt);
        final expected = _expectedStart;
        if (expected != null && pos > Duration.zero) {
          _expectedStart = null;
          if (avPlayMissedStart(target: expected, position: pos)) {
            // Ce téléviseur a ignoré le point donné avant la préparation.
            debugPrint('TizenAVPlay: reprise ignorée, saut à $expected');
            _setAvBuffering(true);
            unawaited(_callAvSeek(av, expected));
            return;
          }
        }
        _avPosition = pos;
        _emit(_positions, pos);
        if (!_firstFrameSent && pos > Duration.zero) {
          _firstFrameSent = true;
          _emit(_firstFrames, null);
        }
      }.toJS,
    );
    listener.setProperty(
      'onstreamcompleted'.toJS,
      () {
        if (_disposed || gen != _openGeneration) return;
        _setAvPlaying(false);
        _emit(_completions, null);
      }.toJS,
    );
    listener.setProperty(
      'onerror'.toJS,
      (JSAny? errorType) {
        if (_disposed || gen != _openGeneration) return;
        final code = errorType?.toString() ?? 'PLAYER_ERROR_GENERIC';
        debugPrint('TizenAVPlay: onerror($code)');
        _setAvBuffering(false);
        _emitFailure(classifyAvPlayError(code), 'AVPlay $code');
      }.toJS,
    );
    av.callMethod('setListener'.toJS, listener);
  }

  void _readAvMetadata(JSObject av) {
    try {
      final rawDuration = av.callMethod('getDuration'.toJS);
      if (rawDuration != null && !rawDuration.isUndefinedOrNull) {
        final ms = (rawDuration as JSNumber).toDartInt;
        if (ms > 0) {
          _avDuration = Duration(milliseconds: ms);
          _emit(_durations, _avDuration);
        }
      }
    } catch (error) {
      debugPrint('TizenAVPlay: getDuration indisponible ($error)');
    }

    try {
      final rawTracks = readAvPlayTracks(av);
      _avAudioTracks = parseAvPlayAudioTracks(rawTracks);
      _avVideoParams = parseAvPlayVideoParams(rawTracks);
      if (_avVideoParams.width != null) {
        _emit(_videoParams, _avVideoParams);
      }
      final preferred =
          pickPreferredAvPlayAudioTrack(_avAudioTracks, _preferredLanguages);
      if (preferred != null) {
        final idx = int.tryParse(preferred.id);
        if (idx != null) {
          av.callMethod('setSelectTrack'.toJS, 'AUDIO'.toJS, idx.toJS);
          _avCurrentAudio = preferred;
        }
      } else if (_avAudioTracks.isNotEmpty) {
        _avCurrentAudio = _avAudioTracks.first;
      }
      _emit(_tracks, null);
    } catch (error) {
      debugPrint('TizenAVPlay: lecture des pistes impossible ($error)');
    }
  }

  /// Donne à AVPlay son point de départ avant `prepareAsync`. Faux s'il le
  /// refuse : la reprise se fera par une recherche, une fois prêt.
  bool _startAt(JSObject av, Duration start) {
    try {
      av.callMethod('seekTo'.toJS, start.inMilliseconds.toJS);
      return true;
    } catch (error) {
      debugPrint('TizenAVPlay: reprise avant préparation refusée ($error)');
      return false;
    }
  }

  /// Cherche [target] ; se termine à la réponse d'AVPlay, ou après cinq
  /// secondes si elle ne vient pas.
  Future<void> _callAvSeek(JSObject av, Duration target) async {
    final seek = ++_seekGeneration;
    final gen = _openGeneration;
    bool current() =>
        !_disposed && seek == _seekGeneration && gen == _openGeneration;
    final answered = Completer<void>();
    void answer() {
      if (current()) _setAvBuffering(false);
      if (!answered.isCompleted) answered.complete();
    }

    try {
      final onSuccess = answer.toJS;
      final onError = (JSAny? err) {
        debugPrint('TizenAVPlay: seekTo refusé ($err)');
        answer();
      }.toJS;
      av.callMethod(
        'seekTo'.toJS,
        target.inMilliseconds.toJS,
        onSuccess,
        onError,
      );
    } catch (error) {
      debugPrint('TizenAVPlay: seekTo impossible ($error)');
      answer();
    }
    await answered.future.timeout(const Duration(seconds: 5), onTimeout: () {});
  }

  /// Libère systématiquement le décodeur matériel Samsung (`stop` puis `close`).
  Future<void> _stopAvPlay() async {
    _avPlaying = false;
    _avBuffering = false;
    _avPrepared = false;
    _avSuspended = false;
    _pendingStart = null;
    _expectedStart = null;
    if (!_avOpen) return;
    _avOpen = false;
    final av = avPlayObject();
    if (av == null) return;
    try {
      av.callMethod('stop'.toJS);
    } catch (error) {
      debugPrint('TizenAVPlay: stop() ignoré ($error)');
    }
    try {
      av.callMethod('close'.toJS);
    } catch (error) {
      debugPrint('TizenAVPlay: close() ignoré ($error)');
    }
  }

  /// Gestion obligatoire du multitâche / mise en veille Tizen (QA Samsung) :
  /// suspend AVPlay quand l'app passe en arrière-plan et le restaure au retour.
  void _listenVisibility() {
    _visibilitySub =
        const web.EventStreamProvider<web.Event>('visibilitychange')
            .forTarget(web.document)
            .listen((_) {
      if (!_usingAvPlay || !_avOpen) return;
      final av = avPlayObject();
      if (av == null) return;
      if (web.document.hidden) {
        try {
          av.callMethod('suspend'.toJS);
          _avSuspended = true;
          _setAvPlaying(false);
        } catch (error) {
          debugPrint('TizenAVPlay: suspend() refusé ($error)');
        }
      } else if (_avSuspended) {
        _avSuspended = false;
        try {
          av.callMethod('restore'.toJS);
          // `restore` rend l'état d'avant la mise en veille : le lire plutôt
          // que de rester sur « en pause » devant un film qui défile.
          final state = av.callMethod('getState'.toJS)?.dartify();
          _setAvPlaying(state == 'PLAYING');
        } catch (error) {
          debugPrint('TizenAVPlay: restore() refusé ($error)');
        }
      }
    });
  }

  WebOSPlaybackSession _ensureFallback() {
    final existing = _fallback;
    if (existing != null) return existing;
    final session = WebOSPlaybackSession();
    _fallback = session;
    _fallbackSubs.addAll([
      session.positions.listen((v) {
        if (!_usingAvPlay) _emit(_positions, v);
      }),
      session.durations.listen((v) {
        if (!_usingAvPlay) _emit(_durations, v);
      }),
      session.playingChanges.listen((v) {
        if (!_usingAvPlay) _emit(_playing, v);
      }),
      session.bufferingChanges.listen((v) {
        if (!_usingAvPlay) _emit(_buffering, v);
      }),
      session.completions.listen((_) {
        if (!_usingAvPlay) _emit(_completions, null);
      }),
      session.trackChanges.listen((_) {
        if (!_usingAvPlay) _emit(_tracks, null);
      }),
      session.videoParamChanges.listen((v) {
        if (!_usingAvPlay) _emit(_videoParams, v);
      }),
      session.failures.listen((v) {
        if (!_usingAvPlay) _emit(_failures, v);
      }),
    ]);
    return session;
  }

  void _setAvPlaying(bool playing) {
    if (_avPlaying == playing) return;
    _avPlaying = playing;
    _emit(_playing, playing);
  }

  void _setAvBuffering(bool buffering) {
    if (_avBuffering == buffering) return;
    _avBuffering = buffering;
    _emit(_buffering, buffering);
  }

  void _emitFailure(PlaybackFailureKind kind, String message) {
    _emit(_failures, PlaybackFailure(kind, message));
  }

  void _emit<T>(StreamController<T> controller, T value) {
    if (!controller.isClosed) controller.add(value);
  }
}
