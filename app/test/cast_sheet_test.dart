import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/l10n/app_language.dart';
import 'package:onyx/models/media_tracks.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/cast/airplay_receiver.dart';
import 'package:onyx/services/cast/cast_playback.dart';
import 'package:onyx/services/cast/cast_receiver.dart';
import 'package:onyx/services/media_tracks_cache.dart';
import 'package:onyx/services/playback_access.dart';
import 'package:onyx/widgets/global/cast_sheet.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

const _film = CastMedia(id: 7, title: 'Le Film');

/// Le serveur que la feuille sollicite dès son ouverture, sans réseau.
class _Server extends ApiClient {
  int tickets = 0;
  final List<Map<String, String>?> sessions = [];

  @override
  Future<PlaybackAccess> openPlaybackAccess(int mediaId,
      {bool forDownload = false, bool forCast = false}) async {
    tickets++;
    return PlaybackAccess(
      origin: 'http://onyx.test',
      mediaId: mediaId,
      token: null,
      expiresAt: null,
      renew: () async => DateTime.now(),
      revoke: () async {},
    );
  }

  @override
  Future<MediaTracks> getMediaTracks(int mediaId) async =>
      MediaTracks(audio: const [], subtitles: const []);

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
    sessions.add(capabilities);
    return HlsSession(
      sessionId: 's${sessions.length}',
      masterUrl: 'http://onyx.test/hls/s${sessions.length}/master.m3u8',
      totalDuration: 6000,
      startOffset: startSeconds,
    );
  }

  @override
  Future<void> destroyHlsSession(int mediaId, String sessionId,
      {PlaybackAccess? access}) async {}
}

const _salon =
    CastDevice(id: 'cc-1', name: 'Salon', kind: CastKind.chromecast);

Widget _sheet({
  Key? key,
  ApiClient? api,
  VoidCallback? onStarting,
  Future<bool> Function()? showAirPlayPicker,
  Stream<List<CastDevice>>? chromecasts,
  Stream<AirPlayStatus>? airPlay,
  Future<CastReceiver> Function(CastDevice device)? connect,
}) =>
    MaterialApp(
      home: Scaffold(
        body: CastSheet(
          key: key,
          api: api ?? _Server(),
          media: _film,
          startSeconds: () => 0,
          audioIndex: 0,
          chromecasts: chromecasts ?? const Stream.empty(),
          airPlay: airPlay,
          connect: connect,
          onStarting: onStarting,
          showAirPlayPicker: showAirPlayPicker,
        ),
      ),
    );

void main() {
  setUp(MediaTracksCache.clear);
  tearDown(AppLanguage.resetForTest);

  testWidgets('les Chromecast trouvés et l’Apple TV choisie sont des lignes',
      (tester) async {
    await tester.pumpWidget(_sheet(
      chromecasts: Stream.value(const [_salon]),
      airPlay: Stream.value(const AirPlayStatus(route: 'Apple TV Chambre')),
    ));
    await tester.pump();

    expect(find.text('Diffuser sur…'), findsOneWidget);
    expect(find.text('Salon'), findsOneWidget);
    expect(find.text('Apple TV Chambre'), findsOneWidget);
    expect(find.text('Choisir un autre écran'), findsOneWidget);

    // La minuterie de recherche part avec la feuille.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sans écran choisi, la feuille propose la liste AirPlay ; sans '
      'AirPlay, elle n’en parle pas', (tester) async {
    await tester.pumpWidget(
        _sheet(airPlay: Stream.value(const AirPlayStatus())));
    await tester.pump();
    expect(find.text('AIRPLAY'), findsOneWidget);
    expect(find.text('Choisir un écran AirPlay'), findsOneWidget);

    // Une autre clé : une feuille neuve, pas la précédente mise à jour.
    await tester.pumpWidget(_sheet(key: const ValueKey('sans-airplay')));
    await tester.pump();
    expect(find.textContaining(RegExp('airplay', caseSensitive: false)),
        findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la ligne AirPlay ouvre la liste, le serveur se prépare pendant '
      'le choix, et l’écran choisi part sans autre geste', (tester) async {
    final server = _Server();
    final route = StreamController<AirPlayStatus>();
    addTearDown(route.close);
    final connected = <CastDevice>[];
    var opened = 0;
    var starting = 0;
    await tester.pumpWidget(_sheet(
      api: server,
      airPlay: route.stream,
      showAirPlayPicker: () async {
        opened++;
        return true;
      },
      onStarting: () => starting++,
      connect: (device) async {
        connected.add(device);
        throw StateError('arrêté là');
      },
    ));
    route.add(const AirPlayStatus());
    await tester.pump();

    await tester.tap(find.text('Choisir un écran AirPlay'));
    await tester.pump();
    expect(opened, 1);
    expect(server.sessions, isEmpty);

    route.add(const AirPlayStatus(picking: true));
    await tester.pump();
    await tester.pump();
    expect(server.sessions, hasLength(1));
    expect(server.sessions.single?['container'], 'fmp4');
    expect(connected, isEmpty);

    route.add(const AirPlayStatus(picking: true, route: 'Salon'));
    await tester.pump();
    await tester.pump();
    expect(connected.single.name, 'Salon');
    expect(connected.single.kind, CastKind.airplay);
    expect(starting, 1);

    // La même sortie redite ne relance rien.
    route.add(const AirPlayStatus(route: 'Salon'));
    await tester.pump();
    expect(connected, hasLength(1));
    expect(server.tickets, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('une liste qu’iOS n’ouvre pas laisse son bouton à toucher',
      (tester) async {
    await tester.pumpWidget(_sheet(
      airPlay: Stream.value(const AirPlayStatus()),
      showAirPlayPicker: () async => false,
    ));
    await tester.pump();
    await tester.tap(find.text('Choisir un écran AirPlay'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Touchez l’icône AirPlay à droite'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('une sortie AirPlay perdue un instant ne coupe pas la diffusion ; '
      'rendue pour de bon, si', (tester) async {
    final route = StreamController<AirPlayStatus>();
    addTearDown(route.close);
    final receiver = AirPlayReceiver('Salon', statuses: route.stream);
    final said = <bool>[];
    receiver.statuses.listen((status) => said.add(status.connected));

    route.add(const AirPlayStatus(route: 'Salon', state: 'loading'));
    route.add(const AirPlayStatus(state: 'loading'));
    await tester.pump(const Duration(seconds: 2));
    route.add(const AirPlayStatus(
        route: 'Salon', external: true, state: 'playing', position: 1));
    await tester.pump(const Duration(seconds: 10));
    expect(said, [true, true]);

    route.add(const AirPlayStatus(state: 'playing', position: 2));
    await tester.pump(AirPlayReceiver.playingGrace);
    await tester.pump();
    expect(said, [true, true, false]);
    // Hors de l’horloge simulée : annuler un abonnement rend une future née
    // dans la zone réelle, et l’attendre ici bloquait tout le fichier.
    await tester.runAsync(receiver.detach);
  });

  testWidgets('la recherche qui ne trouve rien finit par le dire',
      (tester) async {
    await tester.pumpWidget(_sheet());
    await tester.pump();
    expect(find.text('Recherche des téléviseurs…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Recherche des téléviseurs…'), findsNothing);
    expect(find.textContaining('Aucun Chromecast trouvé.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('un téléviseur qui ne répond pas laisse la feuille ouverte, '
      'avec la raison et son nom', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(_sheet(
      chromecasts: Stream.value(const [_salon]),
      connect: (device) async {
        attempts++;
        throw StateError('injoignable');
      },
    ));
    await tester.pump();

    await tester.tap(find.text('Salon'));
    await tester.pump();
    await tester.pump();

    expect(attempts, 1);
    expect(find.textContaining('La diffusion sur Salon n’a pas démarré.'),
        findsOneWidget);
    expect(CastPlayback.current.value, isNull);

    // La ligne se retouche : un second essai part.
    await tester.tap(find.text('Salon'));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la feuille se lit en anglais', (tester) async {
    AppLanguage.notifier.value = AppLanguage.english;
    await tester.pumpWidget(_sheet());
    await tester.pump();

    expect(find.text('Cast to…'), findsOneWidget);
    expect(find.text('Looking for TVs…'), findsOneWidget);
    expect(find.text('Diffuser sur…'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('une sortie AirPlay rendue au téléphone déconnecte, une Apple TV qui '
      'lit dit où elle en est', () {
    final playing = AirPlayReceiver.statusOf(const AirPlayStatus(
        route: 'Apple TV', external: true, state: 'playing', position: 12.4));
    expect(playing.phase, CastPhase.playing);
    expect(playing.position, const Duration(milliseconds: 12400));
    expect(playing.connected, isTrue);

    final gone =
        AirPlayReceiver.statusOf(const AirPlayStatus(state: 'paused'));
    expect(gone.connected, isFalse);

    expect(AirPlayReceiver.statusOf(const AirPlayStatus(route: 'x')).phase,
        CastPhase.idle);
    expect(
        AirPlayReceiver.statusOf(
                const AirPlayStatus(route: 'x', state: 'failed', error: 'e'))
            .error,
        'e');
  });
}
