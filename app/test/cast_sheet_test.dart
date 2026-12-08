import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/l10n/app_language.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/cast/airplay_receiver.dart';
import 'package:onyx/services/cast/cast_playback.dart';
import 'package:onyx/services/cast/cast_receiver.dart';
import 'package:onyx/widgets/global/cast_sheet.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

const _film = CastMedia(id: 7, title: 'Le Film');

const _salon =
    CastDevice(id: 'cc-1', name: 'Salon', kind: CastKind.chromecast);

Widget _sheet({
  Key? key,
  Stream<List<CastDevice>>? chromecasts,
  Stream<AirPlayStatus>? airPlay,
  Future<CastReceiver> Function(CastDevice device)? connect,
}) =>
    MaterialApp(
      home: Scaffold(
        body: CastSheet(
          key: key,
          api: ApiClient(),
          media: _film,
          startSeconds: () => 0,
          chromecasts: chromecasts ?? const Stream.empty(),
          airPlay: airPlay,
          connect: connect,
        ),
      ),
    );

void main() {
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
    expect(find.text('Ce bouton change d’écran AirPlay.'), findsOneWidget);

    // La minuterie de recherche part avec la feuille.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sans Apple TV choisie, la feuille dit de passer par le bouton '
      'AirPlay ; sans AirPlay, elle n’en parle pas', (tester) async {
    await tester.pumpWidget(
        _sheet(airPlay: Stream.value(const AirPlayStatus())));
    await tester.pump();
    expect(find.text('AIRPLAY'), findsOneWidget);
    expect(
        find.text('Choisissez d’abord une Apple TV avec ce bouton : elle '
            'apparaîtra ici.'),
        findsOneWidget);

    // Une autre clé : une feuille neuve, pas la précédente mise à jour.
    await tester.pumpWidget(_sheet(key: const ValueKey('sans-airplay')));
    await tester.pump();
    expect(find.textContaining(RegExp('airplay', caseSensitive: false)),
        findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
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
