@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_player_controller.dart';
import 'package:onyx/screens/player/playback/audio_track_pairing.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/screens/player/player_playback_preferences.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/playback_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un moteur qui reconstruit sa session pour changer d'audio reçoit la piste
/// exacte avec l'ouverture, quand la liste est déjà là — et n'attend jamais
/// après elle.
class _Session implements PlaybackSession, ExactAudioOpening {
  int? _next;
  final opened = <int?>[];

  @override
  set openingAudioStream(int? streamIndex) => _next = streamIndex;

  @override
  Future<void> open(String url, {Duration? start, bool play = false}) async {
    opened.add(_next);
    _next = null;
  }

  @override
  bool get isPlaying => false;
  @override
  bool get isBuffering => false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => Duration.zero;
  @override
  Duration get bufferedAhead => Duration.zero;
  @override
  PlaybackVideoParams get videoParams => PlaybackVideoParams.unknown;
  @override
  List<PlaybackTrack> get audioTracks => const [];
  @override
  List<PlaybackTrack> get subtitleTracks => const [];
  @override
  PlaybackTrack? get currentAudioTrack => null;
  @override
  PlaybackTrack? get currentSubtitleTrack => null;
  @override
  Stream<PlaybackFailure> get failures => const Stream.empty();
  @override
  Stream<void> get firstFrames => const Stream.empty();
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
  Future<PlaybackDiagnostics> readDiagnostics() async =>
      PlaybackDiagnostics.none;
  @override
  Future<int?> receivingBps() async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Api extends ApiClient {
  _Api(this.tracks);

  final Future<MediaTracks> tracks;

  @override
  Future<PlaybackAccess> openPlaybackAccess(
    int mediaId, {
    bool forDownload = false,
    bool forCast = false,
  }) async =>
      PlaybackAccess(
        origin: 'http://onyx.test',
        mediaId: mediaId,
        token: 'x' * 43,
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        renew: () async => DateTime.now().add(const Duration(minutes: 15)),
        revoke: () async {},
      );

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) => tracks;
}

MediaAudioTrack _audio(int stream, String language) => MediaAudioTrack(
      index: stream,
      typedIndex: stream - 1,
      codec: 'eac3',
      language: language,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_Session> open(Future<MediaTracks> tracks) async {
    final session = _Session();
    final controller = PlayerController(session: session);
    addTearDown(controller.dispose);
    await controller.init(
      media: Media(
        id: 2,
        type: MediaType.movie,
        title: 'Deux',
        overview: '',
        posterUrl: '',
        filePath: '/b.mkv',
        duration: 2400,
        parentId: null,
        createdAt: DateTime(2026),
      ),
      apiClient: _Api(tracks),
      onCompleted: () {},
      onPositionChanged: () {},
      onDurationChanged: () {},
      inheritedPreferences: const PlayerPlaybackPreferences(
        audioIndex: 2,
        audioLang: 'fr',
        subtitlesOff: true,
      ),
      resumePositionFuture: Future.value(0),
      provisionalResumeSeconds: 0,
    );
    return session;
  }

  test('la deuxième piste française s’ouvre du premier coup', () async {
    final session = await open(
      Future.value(
        MediaTracks(
          audio: [_audio(1, 'eng'), _audio(2, 'fre'), _audio(3, 'fre')],
          subtitles: const [],
        ),
      ),
    );
    expect(session.opened, [3]);
  });

  test('une liste en retard ne retient pas l’ouverture', () async {
    final late = Completer<MediaTracks>();
    final session = await open(late.future);
    expect(session.opened, [null]);
    late.complete(MediaTracks(audio: const [], subtitles: const []));
  });
}
