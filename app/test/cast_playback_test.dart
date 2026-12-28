import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_subtitle_track.dart';
import 'package:onyx/models/media_tracks.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/cast/cast_playback.dart';
import 'package:onyx/services/cast/cast_preparation.dart';
import 'package:onyx/services/cast/cast_profile.dart';
import 'package:onyx/services/cast/cast_receiver.dart';
import 'package:onyx/services/media_tracks_cache.dart';
import 'package:onyx/services/playback_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une session HLS demandée au serveur, telle que la diffusion l'a demandée.
class _Asked {
  _Asked(this.quality, this.start, this.audio, this.burn, this.capabilities,
      this.purge);

  final String quality;
  final int start;
  final int audio;
  final int burn;
  final Map<String, String>? capabilities;
  final bool purge;
}

/// Le serveur vu par la diffusion : tickets, sessions HLS, pistes et
/// progression, sans réseau.
class _Server extends ApiClient {
  final List<bool> tickets = [];
  final List<_Asked> sessions = [];
  final List<String> destroyed = [];
  final List<({int position, int duration, bool finished})> progress = [];
  int revoked = 0;
  bool refusesSessions = false;

  @override
  Future<PlaybackAccess> openPlaybackAccess(int mediaId,
      {bool forDownload = false, bool forCast = false}) async {
    tickets.add(forCast);
    return PlaybackAccess(
      origin: 'http://onyx.test',
      mediaId: mediaId,
      token: 'ticket${tickets.length}',
      expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      renew: () async => DateTime.now().add(const Duration(minutes: 30)),
      revoke: () async => revoked++,
    );
  }

  @override
  Future<HlsSession> startHlsSession(
    int mediaId,
    String quality, {
    int startSeconds = 0,
    int audioIndex = 0,
    int burnSubtitleIndex = -1,
    PlaybackAccess? access,
    bool standby = false,
    Map<String, String>? capabilities,
    bool purge = true,
  }) async {
    if (refusesSessions) throw StateError('le serveur refuse la session');
    sessions.add(_Asked(quality, startSeconds, audioIndex, burnSubtitleIndex,
        capabilities, purge));
    final id = 's${sessions.length}';
    return HlsSession(
      sessionId: id,
      masterUrl: access!.protect('http://onyx.test/hls/$id/master.m3u8'),
      totalDuration: 6000,
      startOffset: startSeconds,
    );
  }

  @override
  Future<void> destroyHlsSession(int mediaId, String sessionId,
      {PlaybackAccess? access}) async {
    destroyed.add(sessionId);
  }

  @override
  Future<bool> sendProgress({
    required int mediaId,
    required int currentPositionSeconds,
    required int duration,
    required bool isFinished,
    DateTime? clientUpdatedAt,
  }) async {
    progress.add((
      position: currentPositionSeconds,
      duration: duration,
      finished: isFinished
    ));
    return true;
  }

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) async => MediaTracks(
        audio: [
          MediaAudioTrack(index: 1, typedIndex: 0, codec: 'eac3'),
          MediaAudioTrack(index: 2, typedIndex: 1, codec: 'aac'),
        ],
        subtitles: [
          MediaSubtitleTrack(lang: 'fr', name: 'Français', typedIndex: 0),
          MediaSubtitleTrack(
              lang: 'img1', name: 'English (PGS)', typedIndex: 1, image: true),
        ],
      );
}

/// Un téléviseur qui note ce qu'on lui demande.
class _Tv implements CastReceiver {
  _Tv([this.kind = CastKind.chromecast]);

  @override
  final CastKind kind;

  @override
  String get deviceName => 'Salon';

  final StreamController<CastReceiverStatus> _statuses =
      StreamController<CastReceiverStatus>.broadcast(sync: true);
  final List<CastLoad> loads = [];
  final List<Duration> seeks = [];
  final List<int?> textTracks = [];
  int plays = 0;
  int pauses = 0;
  int stops = 0;

  /// Faux : le récepteur ne sait pas changer de sous-titres sans recharger.
  bool switchesTextTracks = true;

  void says(CastPhase phase, {int seconds = 0, bool connected = true}) =>
      _statuses.add(CastReceiverStatus(
          phase: phase,
          position: Duration(seconds: seconds),
          connected: connected));

  @override
  Stream<CastReceiverStatus> get statuses => _statuses.stream;

  @override
  Future<void> load(CastLoad load) async => loads.add(load);

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<bool> setTextTrack(int? id) async {
    textTracks.add(id);
    return switchesTextTracks;
  }

  @override
  Future<void> detach() async {}

  @override
  Future<void> stop() async => stops++;
}

const _film =
    CastMedia(id: 7, title: 'Le Film', posterUrl: '/p.jpg', durationSeconds: 6000);

/// Laisse passer les suites asynchrones d'un état du téléviseur.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Server server;
  late _Tv tv;

  Future<CastPlayback> cast({
    int at = 120,
    int? audio = 0,
    String? subtitle,
    Duration every = const Duration(hours: 1),
    CastPreparation? preparation,
    Duration startLimit = const Duration(hours: 1),
  }) =>
      CastPlayback.start(
        api: server,
        receiver: tv,
        media: _film,
        startSeconds: at,
        audioIndex: audio,
        subtitleLang: subtitle,
        progressEvery: every,
        preparation: preparation,
        startLimit: startLimit,
      );

  setUp(() {
    // Un titre lancé à la place d'un autre reprend la langue audio préférée.
    SharedPreferences.setMockInitialValues({});
    MediaTracksCache.clear();
    server = _Server();
    tv = _Tv();
  });

  tearDown(() async {
    await CastPlayback.current.value?.stop();
  });

  test('la diffusion ouvre un ticket de diffusion et une session aux '
      'capacités du téléviseur, sans fermer celles du compte', () async {
    final playback = await cast(audio: 1);

    expect(server.tickets, [true]);
    final asked = server.sessions.single;
    expect(asked.quality, CastProfile.quality(CastKind.chromecast));
    expect(asked.capabilities, CastProfile.capabilities(CastKind.chromecast));
    expect(asked.start, 120);
    expect(asked.audio, 1);
    expect(asked.purge, isFalse);

    final load = tv.loads.single;
    expect(load.url, contains('/hls/s1/master.m3u8'));
    expect(load.url, contains('ticket=ticket1'));
    expect(load.title, 'Le Film');
    expect(load.fmp4, isFalse);
    expect(load.resumeData['onyx_media'], 7);
    expect(load.resumeData['onyx_start'], 120);
    expect(CastPlayback.current.value, same(playback));
  });

  test('les sous-titres texte vont au Chromecast en WebVTT décalé sur la '
      'session, celui du lecteur déjà choisi', () async {
    await cast(subtitle: 'fr');

    final load = tv.loads.single;
    expect(load.textTracks, hasLength(1));
    expect(load.textTracks.single.url, contains('/subtitles/fr.vtt'));
    expect(load.textTracks.single.url, contains('start=120'));
    expect(load.activeTextTrack, load.textTracks.single.id);
    expect(server.sessions.single.burn, -1);
  });

  test('la position est celle du téléviseur, dans le temps du fichier, et le '
      'téléphone la rapporte au serveur', () async {
    final playback = await cast(every: const Duration(milliseconds: 20));
    tv.says(CastPhase.playing, seconds: 30);
    expect(playback.position, 150);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(server.progress, isNotEmpty);
    expect(server.progress.last.position, 150);
    expect(server.progress.last.duration, 6000);
    expect(server.progress.last.finished, isFalse);
  });

  test('la fin de lecture marque le média vu, une seule fois', () async {
    await cast();
    tv.says(CastPhase.playing, seconds: 5800);
    tv.says(CastPhase.ended, seconds: 5880);
    tv.says(CastPhase.ended, seconds: 5880);
    await _settle();

    final finished = server.progress.where((p) => p.finished).toList();
    expect(finished, hasLength(1));
    expect(finished.single.position, 6000);
  });

  test('un saut proche reste dans la session, compté depuis son début',
      () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    await playback.seekBy(10);

    expect(tv.seeks, [const Duration(seconds: 40)]);
    expect(server.sessions, hasLength(1));
    expect(playback.position, 160);
  });

  test('un saut lointain ouvre une session neuve là où on va et ferme '
      'l’ancienne', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    await playback.seekTo(3000);
    await _settle();

    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.start, 3000);
    expect(server.destroyed, ['s1']);
    expect(tv.loads.last.url, contains('/hls/s2/'));
    expect(tv.seeks, isEmpty);
    expect(playback.position, 3000);
    // Le ticket de diffusion sert toute la diffusion.
    expect(server.tickets, hasLength(1));
  });

  test('reculer avant le début de la session en ouvre une neuve', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    await playback.seekTo(60);

    expect(server.sessions.last.start, 60);
    expect(tv.seeks, isEmpty);
  });

  test('changer de piste audio rouvre la session là où on en est', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    await playback.chooseAudio(1);

    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.audio, 1);
    expect(server.sessions.last.start, 150);
    expect(playback.audioIndex, 1);
  });

  test('un sous-titre texte se change sans recharger ; un sous-titre image '
      's’incruste dans une session neuve', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);
    final text = playback.subtitleChoices.firstWhere((t) => !t.image);
    final image = playback.subtitleChoices.firstWhere((t) => t.image);

    await playback.chooseSubtitle(text);
    expect(tv.textTracks, [1]);
    expect(server.sessions, hasLength(1));

    await playback.chooseSubtitle(image);
    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.burn, image.typedIndex);
    expect(tv.loads.last.activeTextTrack, isNull);

    // Le retirer demande aussi une session : il est dans l'image.
    await playback.chooseSubtitle(null);
    expect(server.sessions, hasLength(3));
    expect(server.sessions.last.burn, -1);
  });

  test('une Apple TV ne propose que les sous-titres image, et reçoit du fMP4 '
      'avec ses propres capacités', () async {
    tv = _Tv(CastKind.airplay);
    final playback = await cast();

    expect(playback.subtitleChoices.map((t) => t.lang), ['img1']);
    expect(server.sessions.single.capabilities,
        CastProfile.capabilities(CastKind.airplay));
    expect(server.sessions.single.quality, '2160p');
    expect(tv.loads.single.fmp4, isTrue);
  });

  test('lecture et pause suivent l’état du téléviseur', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 1);
    await playback.togglePlay();
    tv.says(CastPhase.paused, seconds: 1);
    await playback.togglePlay();

    expect(tv.pauses, 1);
    expect(tv.plays, 1);
  });

  test('arrêter rapporte où on en était, ferme la session et rend le ticket',
      () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    await playback.stop();

    expect(server.progress.last.position, 150);
    expect(server.progress.last.finished, isFalse);
    expect(server.destroyed, ['s1']);
    expect(server.revoked, 1);
    expect(tv.stops, 1);
    expect(playback.closed, isTrue);
    expect(CastPlayback.current.value, isNull);
  });

  test('un téléviseur qui se déconnecte arrête la diffusion', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);
    tv.says(CastPhase.idle, connected: false);
    await _settle();

    expect(playback.closed, isTrue);
    expect(server.revoked, 1);
    expect(CastPlayback.current.value, isNull);
  });

  test('un flux que le téléviseur ne lit plus est rouvert une fois, pas en '
      'boucle', () async {
    final playback = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    tv.says(CastPhase.failed, seconds: 30);
    await _settle();
    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.start, 150);
    // Avec un ticket neuf : un serveur redémarré a oublié l'ancien.
    expect(server.tickets, [true, true]);
    expect(server.revoked, 1);

    tv.says(CastPhase.failed);
    await _settle();
    expect(server.sessions, hasLength(2));
    expect(playback.phase, CastPhase.failed);
  });

  test('une session que le serveur refuse ne laisse ni diffusion ni ticket',
      () async {
    server.refusesSessions = true;

    await expectLater(cast(), throwsStateError);

    expect(CastPlayback.current.value, isNull);
    expect(server.revoked, 1);
    expect(tv.stops, 1);
  });

  test('une session ouverte pendant le choix de l’écran sert telle quelle, et '
      'le ticket avec elle', () async {
    tv = _Tv(CastKind.airplay);
    final preparation = CastPreparation(
        api: server, mediaId: _film.id, audioIndex: 0);
    final url = await preparation.openSession(CastKind.airplay, 120);

    // Le film a continué six secondes derrière la feuille.
    final playback = await cast(at: 126, preparation: preparation);
    await preparation.dispose();

    expect(server.sessions, hasLength(1));
    expect(server.tickets, [true]);
    expect(tv.loads.single.url, url);
    expect(playback.position, 120);
    expect(server.destroyed, isEmpty);
    expect(server.revoked, 0);
  });

  test('une session préparée pour un autre écran, ou trop loin en arrière, '
      'est fermée et remplacée', () async {
    final other = CastPreparation(api: server, mediaId: _film.id, audioIndex: 0);
    await other.openSession(CastKind.airplay, 120);
    await cast(preparation: other);
    await _settle();
    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.capabilities,
        CastProfile.capabilities(CastKind.chromecast));
    expect(server.destroyed, ['s1']);
    await CastPlayback.current.value?.stop();

    tv = _Tv(CastKind.airplay);
    final old = CastPreparation(api: server, mediaId: _film.id, audioIndex: 0);
    await old.openSession(CastKind.airplay, 120);
    await cast(at: 600, preparation: old);
    expect(server.sessions.last.start, 600);
  });

  test('une deuxième tentative après un échec prend un ticket neuf', () async {
    final preparation = CastPreparation(
        api: server, mediaId: _film.id, audioIndex: 0);
    server.refusesSessions = true;
    await expectLater(cast(preparation: preparation), throwsStateError);
    expect(server.revoked, 1);

    server.refusesSessions = false;
    await cast(preparation: preparation);

    expect(server.tickets, [true, true]);
    expect(tv.loads.single.url, contains('ticket2'));
  });

  test('une feuille fermée sans choisir ne laisse ni session ni ticket',
      () async {
    final preparation = CastPreparation(
        api: server, mediaId: _film.id, audioIndex: 0);
    await preparation.openSession(CastKind.airplay, 0);

    await preparation.dispose();

    expect(server.destroyed, ['s1']);
    expect(server.revoked, 1);
  });

  test('un écran AirPlay où rien n’avance reçoit une fois le flux que tous '
      'lisent, puis l’échec se dit', () async {
    tv = _Tv(CastKind.airplay);
    final playback =
        await cast(startLimit: const Duration(milliseconds: 40));
    // Il se dit en lecture, mais son horloge ne bouge pas.
    tv.says(CastPhase.playing);

    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(server.sessions, hasLength(2));
    expect(server.sessions.last.quality, '1080p');
    expect(server.sessions.last.capabilities,
        CastProfile.capabilities(CastKind.airplay, compatible: true));
    expect(server.sessions.last.start, 120);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(server.sessions, hasLength(2));
    expect(playback.phase, CastPhase.failed);
  });

  test('un écran AirPlay qui lit garde sa qualité', () async {
    tv = _Tv(CastKind.airplay);
    final playback =
        await cast(startLimit: const Duration(milliseconds: 40));
    tv.says(CastPhase.playing, seconds: 1);

    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(server.sessions, hasLength(1));
    expect(playback.phase, CastPhase.playing);
  });

  test('un autre titre prend la place du premier sans rendre le téléviseur, '
      'et ce que celui-ci disait du premier ne compte pas pour lui', () async {
    final first = await cast();
    tv.says(CastPhase.playing, seconds: 30);

    final starting =
        first.replace(const CastMedia(id: 8, title: 'La Suite'));
    tv.says(CastPhase.ended, seconds: 5880);
    final second = await starting;
    await _settle();

    expect(tv.stops, 0);
    expect(first.closed, isTrue);
    expect(CastPlayback.current.value, same(second));
    expect(tv.loads.last.title, 'La Suite');
    expect(server.destroyed, ['s1']);
    expect(server.progress.where((p) => p.finished), isEmpty);
    await expectLater(
        first.replace(const CastMedia(id: 9, title: 'Autre')),
        throwsStateError);
  });

  test('une app rouverte reprend la télécommande de ce que lit le '
      'téléviseur, sans rien relancer', () async {
    final playback = CastPlayback.adopt(
      api: server,
      receiver: tv,
      data: _film.toResumeData(120, 6000),
    )!;
    tv.says(CastPhase.playing, seconds: 30);

    expect(playback.media.id, 7);
    expect(playback.media.title, 'Le Film');
    expect(playback.position, 150);
    expect(playback.duration, 6000);
    expect(server.sessions, isEmpty);
    expect(tv.loads, isEmpty);
  });

  test('un téléviseur qui lit autre chose qu’Onyx n’est pas adopté', () {
    expect(CastPlayback.adopt(api: server, receiver: tv, data: null), isNull);
    expect(
        CastPlayback.adopt(
            api: server, receiver: tv, data: const {'titre': 'ailleurs'}),
        isNull);
    expect(CastPlayback.current.value, isNull);
  });
}
