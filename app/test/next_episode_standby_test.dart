@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/prepared_playback.dart';
import 'package:onyx/screens/player/hooks/use_player_controller.dart';
import 'package:onyx/screens/player/playback/engine_standby.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';
import 'package:onyx/screens/player/playback_profile.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/playback_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'épisode suivant se prépare pendant le générique : le lecteur qui arrive
/// reprend ce qui est prêt sans le rouvrir, et ce que personne ne prend est
/// rendu — ticket, moteur et mémoire.
class _Session implements PlaybackSession {
  _Session({this.loaded = true});

  final bool loaded;
  final List<String> calls = [];

  @override
  bool isPlaying = false;
  @override
  bool get isBuffering => false;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration =>
      loaded ? const Duration(minutes: 40) : Duration.zero;
  @override
  Duration get bufferedAhead => Duration.zero;
  @override
  PlaybackVideoParams get videoParams =>
      const PlaybackVideoParams(width: 1920, height: 800, aspect: 2.4);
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
  Future<void> open(String url, {Duration? start, bool play = false}) async =>
      calls.add('open');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> dispose() async => calls.add('dispose');
  @override
  Future<void> applyDirectPlayTuning(PlaybackProfile profile) async =>
      calls.add('tuning');
  @override
  Future<PlaybackDiagnostics> readDiagnostics() async =>
      PlaybackDiagnostics.none;
  @override
  Future<int?> receivingBps() async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Engine implements EngineStandby {
  _Engine(this.session, {this.opening});

  @override
  final _Session session;
  final Future<void>? opening;
  int promoted = 0;
  int discarded = 0;

  @override
  Future<void> open(String url, {required List<String> audioPriorities}) =>
      opening ?? Future.value();
  @override
  Future<void> promote() async => promoted++;
  @override
  Future<void> discard() async => discarded++;
}

class _Api extends ApiClient {
  int tickets = 0;

  @override
  Future<PlaybackAccess> openPlaybackAccess(int mediaId,
      {bool forDownload = false, bool forCast = false}) async {
    tickets++;
    return _access(mediaId, () {});
  }

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) async =>
      throw StateError('pas de liste');
}

PlaybackAccess _access(int mediaId, void Function() onRevoke) => PlaybackAccess(
      origin: 'http://onyx.test',
      mediaId: mediaId,
      token: 'x' * 43,
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      renew: () async => DateTime.now().add(const Duration(minutes: 15)),
      revoke: () async => onRevoke(),
    );

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int revoked;
  late _Api api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    revoked = 0;
    api = _Api();
  });

  PreparedPlayback prepare({int mediaId = 2, Future<PlaybackAccess>? access}) =>
      PreparedPlayback(
        mediaId: mediaId,
        accountId: api.accountId,
        access: access ?? Future.value(_access(mediaId, () => revoked++)),
        tracks: Future.value(null),
      );

  Future<PlayerController> start(PreparedPlayback prepared,
      {PlaybackSession? session}) async {
    final controller = PlayerController(session: session, prepared: prepared);
    await controller.init(
      media: Media(
        id: 2,
        type: MediaType.episode,
        title: 'Deux',
        overview: '',
        posterUrl: '',
        filePath: '/b.mkv',
        duration: 2400,
        parentId: null,
        createdAt: DateTime(2026),
      ),
      apiClient: api,
      onCompleted: () {},
      onPositionChanged: () {},
      onDurationChanged: () {},
      resumePositionFuture: Future.value(0),
      provisionalResumeSeconds: 0,
    );
    await controller.startPlayback(mediaId: 2, apiClient: api);
    return controller;
  }

  test('un épisode déjà ouvert se lit sans être rouvert ni reréglé', () async {
    final engine = _Engine(_Session());
    final prepared = prepare();
    await prepared.openWith(engine, 'u', audioPriorities: const []);

    final controller = await start(prepared);
    expect(controller.session, same(engine.session));
    expect(engine.session.calls, contains('play'));
    expect(engine.session.calls, isNot(contains('open')));
    expect(engine.session.calls, isNot(contains('tuning')));
    expect(engine.promoted, 1);
    expect(api.tickets, 0, reason: 'le ticket préparé sert');
    expect(controller.duration, const Duration(minutes: 40));
    expect(controller.videoAspectRatio, 2.4);

    controller.dispose();
    await _settle();
    expect(engine.session.calls, contains('dispose'));
    expect(engine.discarded, 0, reason: 'le lecteur le rend, une seule fois');
    expect(revoked, 1);
  });

  test('un ticket refusé pendant le générique est redemandé', () async {
    final prepared = prepare(access: Future.error(StateError('refusé')));
    final session = _Session();
    final controller = await start(prepared, session: session);
    expect(api.tickets, 1);
    expect(session.calls, containsAllInOrder(['tuning', 'open', 'play']));
    controller.dispose();
  });

  test('la préparation d’un autre épisode est rendue, pas lue', () async {
    final prepared = prepare(mediaId: 7);
    final session = _Session();
    final controller = await start(prepared, session: session);
    await _settle();
    expect(prepared.isDiscarded, isTrue);
    expect(revoked, 1);
    expect(session.calls, contains('open'));
    controller.dispose();
  });

  test('un moteur qui n’a pas fini d’ouvrir est rendu', () async {
    final slow = Completer<void>();
    final engine = _Engine(_Session(), opening: slow.future);
    final prepared = prepare();
    unawaited(prepared.openWith(engine, 'u', audioPriorities: const []));
    expect(prepared.takeSession(), isNull);
    expect(engine.discarded, 1);

    final empty = _Engine(_Session(loaded: false));
    final dead = prepare();
    await dead.openWith(empty, 'u', audioPriorities: const []);
    expect(dead.takeSession(), isNull, reason: 'le fichier n’a rien donné');
    expect(empty.discarded, 1);
    prepared.discard();
    dead.discard();
  });

  test('quitter le générique rend le ticket et le moteur', () async {
    final standby = NextPlaybackStandby();
    final engine = _Engine(_Session());
    var made = 0;
    PreparedPlayback make(int id) {
      made++;
      final prepared = prepare(mediaId: id);
      unawaited(prepared.openWith(engine, 'u', audioPriorities: const []));
      return prepared;
    }

    standby
      ..follow(2, make)
      ..follow(2, make);
    await _settle();
    expect(made, 1, reason: 'une seule préparation par épisode');
    standby.follow(null, make);
    await _settle();
    expect(engine.discarded, 1);
    expect(revoked, 1);
    expect(standby.take(2), isNull);
  });

  test('un ticket arrivé après l’abandon est rendu aussi', () async {
    final late = Completer<PlaybackAccess>();
    prepare(access: late.future).discard();
    late.complete(_access(2, () => revoked++));
    await _settle();
    expect(revoked, 1);
  });

  test('le préchargement reste petit devant le tampon de lecture', () {
    for (final profile in [
      PlaybackProfile.desktop,
      PlaybackProfile.mobile,
      PlaybackProfile.constrained,
    ]) {
      expect(profile.standbyBytes, lessThanOrEqualTo(32 * 1024 * 1024));
      expect(profile.standbyBytes * 4,
          lessThanOrEqualTo(profile.demuxerMaxBytes));
    }
  });
}
