import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/player/hooks/use_key_seek.dart';
import 'package:onyx/screens/player/player_key_routing.dart';
import 'package:onyx/screens/player/playback/timeline_previews.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_controls_layer.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_progress_bar.dart';

/// Une flèche ne montre que la barre, et sa bulle dit le cumul des appuis.
void main() {
  group('la recherche au clavier', () {
    testWidgets('le premier appui part de suite, les suivants n’en font qu’une',
        (tester) async {
      final sent = <int>[];
      final seek = KeySeek(onSeek: sent.add);
      addTearDown(seek.dispose);

      for (var i = 0; i < 6; i++) {
        final from = seek.resolve(100);
        seek.go(from: from, to: from + 10);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(sent, [110], reason: 'le reste attend la fin des appuis');
      expect(seek.delta, 60);

      await tester.pump(KeySeek.merge);
      expect(sent, [110, 160]);
      await tester.pump(const Duration(seconds: 10));
      expect(sent, [110, 160], reason: 'rien ne repart ensuite');
    });

    testWidgets('des appuis espacés partent chacun de suite', (tester) async {
      final sent = <int>[];
      final seek = KeySeek(onSeek: sent.add);
      addTearDown(seek.dispose);
      seek.go(from: 100, to: 110);
      await tester.pump(const Duration(milliseconds: 400));
      seek.go(from: 110, to: 120);
      expect(sent, [110, 120]);
    });

    testWidgets('une autre recherche annule celle qui attendait',
        (tester) async {
      final sent = <int>[];
      final seek = KeySeek(onSeek: sent.add);
      addTearDown(seek.dispose);
      seek.go(from: 100, to: 110);
      seek.go(from: 110, to: 120);
      seek.clear();
      await tester.pump(const Duration(seconds: 1));
      expect(sent, [110]);
    });

    testWidgets('un moteur lent ne ramène pas la barre en arrière',
        (tester) async {
      final seek = KeySeek(onSeek: (_) {});
      addTearDown(seek.dispose);
      seek.go(from: 100, to: 110);
      await tester.pump(const Duration(seconds: 2));
      expect(seek.delta, isNull);
      expect(seek.resolve(100), 110);
      // Arrivé : le moteur fait foi, même s'il repart ailleurs.
      expect(seek.resolve(111), 111);
      expect(seek.resolve(300), 300);
    });
  });

  group('la suite d’appuis', () {
    testWidgets('se cumule, puis s’efface une fois les appuis arrêtés',
        (tester) async {
      final seek = KeySeek(onSeek: (_) {});
      addTearDown(seek.dispose);

      // Le moteur rapporte encore 100 s : chaque pas part de la cible.
      for (var i = 0; i < 3; i++) {
        final from = seek.resolve(100);
        seek.moved(from: from, to: from + 10);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(seek.delta, 30);
      expect(seek.target, 130);

      await tester.pump(KeySeek.settle);
      expect(seek.delta, isNull);
      expect(seek.resolve(131), 131);
    });

    testWidgets('changer de sens recompte depuis zéro', (tester) async {
      final seek = KeySeek(onSeek: (_) {});
      addTearDown(seek.dispose);
      seek.moved(from: 100, to: 110);
      seek.moved(from: 110, to: 120);
      seek.moved(from: 120, to: 110);
      expect(seek.delta, -10);
    });

    testWidgets('au bout du film, seul le chemin parcouru compte',
        (tester) async {
      final seek = KeySeek(onSeek: (_) {});
      addTearDown(seek.dispose);
      seek.moved(from: 100, to: 104);
      seek.moved(from: 104, to: 104);
      expect(seek.delta, 4);
    });

    testWidgets('la lecture reprend la main dès qu’elle a rejoint la cible',
        (tester) async {
      final seek = KeySeek(onSeek: (_) {});
      addTearDown(seek.dispose);
      seek.moved(from: 100, to: 110);
      expect(seek.resolve(100), 110);
      expect(seek.resolve(111), 111);
    });
  });

  for (final (name, isTv, handheld) in [
    ('à la souris', false, false),
    ('sur un téléviseur', true, false),
    ('en main', false, true),
  ]) {
    testWidgets('$name, seuls la barre et ses temps sont à l’image',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);

      Future<void> pump({
        required bool visible,
        bool timelineOnly = false,
        int? delta,
      }) =>
          tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: OnyxControlsLayer(
                  visible: visible,
                  timelineOnly: timelineOnly,
                  seekDelta: delta,
                  isTv: isTv,
                  handheld: handheld,
                  isPlaying: true,
                  position: const Duration(minutes: 5),
                  duration: const Duration(minutes: 90),
                  buffered: 0.1,
                  volume: 70,
                  title: 'Un film',
                  onPlayPause: () {},
                  onRewind: () {},
                  onForward: () {},
                  onSeekFraction: (_) {},
                  onVolumeChanged: (_) {},
                  onBack: () {},
                  onToggleSubtitles: () {},
                  onOpenAudio: () {},
                  onOpenSettings: () {},
                  onToggleFullscreen: () {},
                ),
              ),
            ),
          );

      double opacityOf(Finder finder) => tester
          .widgetList<FadeTransition>(
            find.ancestor(of: finder, matching: find.byType(FadeTransition)),
          )
          .fold(1, (value, fade) => value * fade.opacity.value);

      final settings = find.byKey(const ValueKey('onyx-settings'));
      final remaining = find.text('-01:25:00');

      await pump(visible: false);
      await tester.pump(const Duration(seconds: 1));
      await pump(visible: true, timelineOnly: true, delta: 30);
      await tester.pump();
      // En plein fondu d'arrivée : les boutons ne doivent pas se deviner.
      await tester.pump(const Duration(milliseconds: 80));
      expect(opacityOf(settings), 0);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('+30 s'), findsOneWidget);
      expect(opacityOf(find.text('+30 s')), 1);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('onyx-seek-delta')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
        reason: 'la pastille ne dit que le temps ajouté',
      );
      expect(opacityOf(remaining), 1);
      expect(opacityOf(settings), 0);
      expect(opacityOf(find.text('Un film').first), 0);
      final barTop = tester.getTopLeft(remaining);

      await pump(visible: true);
      await tester.pump(const Duration(seconds: 1));
      expect(opacityOf(settings), 1);
      expect(find.text('+30 s'), findsNothing);
      expect(tester.getTopLeft(remaining), barTop, reason: 'rien ne saute');
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final isTv in [false, true]) {
    testWidgets(
        isTv
            ? 'sur un téléviseur, la vignette accompagne le cumul'
            : 'au clavier, pas de vignette : la pastille seule',
        (tester) async {
      final previews = TimelinePreviews(
        open: () async =>
            {'interval': 10, 'count': 240, 'width': 320, 'height': 180},
        fetch: (_) => Completer<Uint8List>().future,
      );
      addTearDown(previews.dispose);
      await previews.start();
      expect(previews.isReady, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: OnyxProgressBar(
                progress: 0.5,
                buffered: 0.5,
                duration: const Duration(minutes: 40),
                metrics: const OnyxChromeMetrics.handheld(),
                onSeek: (_) {},
                marker: true,
                focusable: isTv,
                previews: previews,
                seekDelta: 30,
              ),
            ),
          ),
        ),
      );
      expect(find.text('+30 s'), findsOneWidget);
      expect(find.byKey(const ValueKey('onyx-seek-delta')),
          isTv ? findsNothing : findsOneWidget);
      expect(find.text('20:00'), isTv ? findsOneWidget : findsNothing);
    });
  }

  test('sur un téléviseur, haut et bas font venir le reste du chrome', () {
    PlayerKeyAction route({required bool timelineOnly}) => routePlayerKey(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.arrowUp,
            logicalKey: LogicalKeyboardKey.arrowUp,
            timeStamp: Duration.zero,
          ),
          isTv: true,
          browsingControls: true,
          chromeVisible: true,
          skipIntroShown: false,
          timelineOnly: timelineOnly,
        );
    expect(route(timelineOnly: true), isA<PlayerKeyEnterControlBar>());
    expect(route(timelineOnly: false), isA<PlayerKeyIgnored>());
  });
}
