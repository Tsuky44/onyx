@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_player_controller.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/screens/player/playback_profile.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/playback_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ce qui se passe quand on quitte le Direct Play, ou qu'on y revient, et que
/// la suite échoue : le lecteur le dit, et ne reste pas à attendre.
class _Engine implements PlaybackSession {
  final failuresOut = StreamController<PlaybackFailure>.broadcast();
  final firstFramesOut = StreamController<void>.broadcast();
  final List<String> calls = [];
  bool refuseFile = false;

  @override
  bool isPlaying = true;
  @override
  bool isBuffering = false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => Duration.zero;
  @override
  Duration get bufferedAhead => Duration.zero;
  @override
  List<PlaybackTrack> get audioTracks => const [];
  @override
  List<PlaybackTrack> get subtitleTracks => const [];
  @override
  PlaybackTrack? get currentAudioTrack => null;
  @override
  PlaybackTrack? get currentSubtitleTrack => null;

  @override
  Stream<PlaybackFailure> get failures => failuresOut.stream;
  @override
  Stream<void> get firstFrames => firstFramesOut.stream;
  @override
  Stream<Duration> get positions => const Stream.empty();
  @override
  Stream<Duration> get durations => const Stream.empty();
  @override
  Stream<bool> get playingChanges => const Stream.empty();
  @override
  Stream<bool> get bufferingChanges => const Stream.empty();
  @override
  Stream<void> get completions => const Stream.empty();
  @override
  Stream<void> get trackChanges => const Stream.empty();
  @override
  Stream<PlaybackVideoParams> get videoParamChanges => const Stream.empty();

  @override
  Future<void> open(String url, {Duration? start, bool play = false}) async {
    calls.add('open $url');
    if (refuseFile && !url.contains('.m3u8')) throw StateError('refusé');
  }

  @override
  Future<void> applyDirectPlayTuning(PlaybackProfile profile) async {}
  @override
  Future<void> applyStreamingTuning(PlaybackProfile profile,
      {bool sourceReady = false}) async {}
  @override
  Future<PlaybackDiagnostics> readDiagnostics() async =>
      const PlaybackDiagnostics(hardwareDecoder: 'test');
  @override
  Future<int?> receivingBps() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Api extends ApiClient {
  _Api(this.log);

  final List<String> log;
  bool refuseHls = false;
  bool expired = false;
  final destroyed = Completer<void>();

  @override
  Future<PlaybackAccess> openPlaybackAccess(int mediaId,
          {bool forDownload = false, bool forCast = false}) async =>
      PlaybackAccess(
        origin: 'http://onyx.test',
        mediaId: mediaId,
        token: null,
        expiresAt: null,
        renew: () async => DateTime.now(),
        revoke: () async {},
      );

  @override
  String getStreamUrl(int mediaId, {PlaybackAccess? access}) {
    if (expired) throw StateError('ticket expiré');
    return 'http://onyx.test/stream';
  }

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) async =>
      throw StateError('pas de liste');

  @override
  Future<HlsSession> startHlsSession(int mediaId, String quality,
      {int startSeconds = 0,
      int audioIndex = 0,
      int burnSubtitleIndex = -1,
      PlaybackAccess? access,
      bool standby = false,
      Map<String, String>? capabilities,
      bool purge = true}) async {
    log.add('hls $quality');
    if (refuseHls) throw StateError('refusée');
    return HlsSession(
      sessionId: 's1',
      masterUrl: 'http://onyx.test/master.m3u8',
      totalDuration: 5400,
      startOffset: startSeconds,
    );
  }

  /// Un serveur qui n'en finit pas d'arrêter son transcodage.
  @override
  Future<void> destroyHlsSession(int mediaId, String sessionId,
      {PlaybackAccess? access}) {
    log.add('destroy $sessionId');
    return destroyed.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late _Engine engine;
  late _Api api;
  late PlayerController controller;
  late int failures;

  Future<void> start() async {
    engine = _Engine();
    api = _Api(engine.calls);
    controller = PlayerController(session: engine);
    failures = 0;
    addTearDown(controller.cancelStreams);
    await controller.init(
      media: Media.fromJson(
          const {'id': 7, 'type': 'movie', 'title': 'Film', 'duration': 5400}),
      apiClient: api,
      onCompleted: () {},
      onPositionChanged: () {},
      onDurationChanged: () {},
      onFailure: () => failures++,
    );
  }

  Future<void> settle() => pumpEventQueue(times: 50);

  const unsupported =
      PlaybackFailure(PlaybackFailureKind.unsupported, 'conteneur');

  test('un repli refusé par le serveur se dit tout de suite', () async {
    await start();
    api.refuseHls = true;
    engine.failuresOut.add(unsupported);
    await settle();

    expect(engine.calls, contains(startsWith('hls ')));
    expect(controller.startupFailure, unsupported,
        reason: 'Le refus passait pour une réussite : l’attente durait '
            'jusqu’au délai de vingt-cinq secondes.');
    expect(failures, 1);
  });

  test('un repli accepté ne montre aucune panne', () async {
    await start();
    engine.failuresOut.add(unsupported);
    await settle();

    expect(controller.currentQuality, isNotNull);
    expect(controller.startupFailure, isNull);
    expect(failures, 0);
  });

  group('le retour au Direct Play', () {
    Future<void> startOnServer() async {
      await start();
      await controller.switchToQuality('1080p');
      expect(controller.currentQuality, '1080p');
      controller.isSwitchingQuality = false;
      engine.calls.clear();
    }

    test('n’attend pas que le serveur ferme l’ancienne session', () async {
      await startOnServer();
      await controller.switchToDirectPlay().timeout(const Duration(seconds: 2));

      expect(engine.calls, ['open http://onyx.test/stream', 'destroy s1']);
      expect(controller.currentQuality, isNull);
      expect(controller.isSwitchingQuality, isFalse);
    });

    test('garde la session en cours quand le ticket ne vaut plus rien',
        () async {
      await startOnServer();
      api.expired = true;
      await controller.switchToDirectPlay();

      expect(controller.currentQuality, '1080p');
      expect(controller.isSwitchingQuality, isFalse);
      expect(engine.calls, isEmpty);
    });

    test('ne laisse pas l’anneau tourner quand le fichier ne s’ouvre pas',
        () async {
      await startOnServer();
      engine.refuseFile = true;
      api.refuseHls = true;
      await controller.switchToDirectPlay();
      await settle();

      expect(controller.isSwitchingQuality, isFalse);
      expect(controller.rescueExhausted, isTrue,
          reason: 'Rien ne s’ouvre plus : l’écran d’échec doit le dire.');
    });
  });
}
