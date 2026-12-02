import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/playback/skip_segments.dart';
import 'package:onyx/screens/player/playback/timeline_previews.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_button.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_peek.dart';

/// A 1x1 transparent PNG: enough for [Image] to decode in a widget test.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// The pill says how long is left before the intro skips itself, the way the
/// next-episode pill does — and says nothing when nothing is counting down.
void main() {
  Future<void> pumpButton(
    WidgetTester tester, {
    Duration? autoSkipIn,
    ValueChanged<bool>? onHoldChanged,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: OnyxSkipIntroButton(
            onPressed: () {},
            metrics: const OnyxChromeMetrics.wide(),
            autoSkipIn: autoSkipIn,
            onHoldChanged: onHoldChanged,
          ),
        ),
      ),
    );
  }

  Finder inPill(Type type) => find.descendant(
        of: find.byType(OnyxSkipIntroButton),
        matching: find.byType(type),
      );

  double fillWidth(WidgetTester tester) =>
      tester.getSize(inPill(ColoredBox)).width;

  testWidgets('fills from the left over the countdown', (tester) async {
    await pumpButton(tester, autoSkipIn: const Duration(seconds: 5));
    final full = tester.getSize(inPill(Material)).width;

    expect(fillWidth(tester), 0);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(fillWidth(tester), closeTo(full / 2, 2));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(fillWidth(tester), closeTo(full, 2));
  });

  testWidgets('no fill without a countdown', (tester) async {
    await pumpButton(tester);
    expect(find.byType(FractionallySizedBox), findsNothing);
  });

  testWidgets('a frozen countdown empties the pill', (tester) async {
    await pumpButton(tester, autoSkipIn: const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 2));

    await pumpButton(tester);
    expect(find.byType(FractionallySizedBox), findsNothing);
    // And nothing is left ticking behind it.
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
      'sous la souris le remplissage s’arrête ; elle s’en va, il repart du '
      'début', (tester) async {
    final holds = <bool>[];
    await pumpButton(
      tester,
      autoSkipIn: const Duration(seconds: 5),
      onHoldChanged: holds.add,
    );
    final full = tester.getSize(inPill(Material)).width;
    await tester.pump(const Duration(milliseconds: 2500));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(OnyxSkipIntroButton)));
    await tester.pump();
    final held = fillWidth(tester);
    expect(held, closeTo(full / 2, 4));
    await tester.pump(const Duration(seconds: 3));
    expect(fillWidth(tester), held, reason: 'en attente sous la souris');

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(fillWidth(tester), closeTo(0, 2));
    expect(holds, [true, false]);
  });

  group('avec sa fenêtre', () {
    // Une image toutes les 10 s : l'intro finit à 1:58, la vignette qui suit
    // est la 13e.
    const manifest = {'interval': 10, 'count': 300, 'width': 320, 'height': 180};
    const arrivalAt = Duration(seconds: 118);

    Future<TimelinePreviews> previewsFor(
      WidgetTester tester, {
      bool withArrival = false,
    }) async {
      final previews = TimelinePreviews(
        open: () async => manifest,
        fetch: (index) async => _png,
        fetchExact: (second) async => _png,
      );
      addTearDown(previews.dispose);
      await previews.start();
      if (withArrival) {
        // Le décodage d'une image est un vrai travail asynchrone.
        await tester.runAsync(() => previews.arrival!.prepare(arrivalAt.inSeconds));
      }
      return previews;
    }

    Future<void> pumpPill(
      WidgetTester tester,
      TimelinePreviews? previews, {
      Duration? autoSkipIn = const Duration(seconds: 5),
      Duration target = arrivalAt,
      Duration? position,
      SkipSegment segment = SkipSegment.intro,
      VoidCallback? onPressed,
      ValueChanged<bool>? onHoldChanged,
    }) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.all(80),
            child: OnyxSkipIntroButton(
              onPressed: onPressed ?? () {},
              metrics: const OnyxChromeMetrics.wide(),
              autoSkipIn: autoSkipIn,
              onHoldChanged: onHoldChanged,
              previews: previews,
              position: position,
              target: target,
              segment: segment,
            ),
          ),
        ),
      ));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
    }

    final peek = find.byKey(const ValueKey('skip-intro-peek'));
    final window = find.byType(SkipIntroPeekWindow);
    final exact = find.byKey(const ValueKey('skip-intro-arrival-frame'));
    String seconds(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('skip-intro-seconds')))
        .data!;
    double exactOpacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(
            find.descendant(of: window, matching: find.byType(AnimatedOpacity)))
        .opacity;

    test('l’avance rapide prend les vignettes du passage, de la position à '
        'juste avant la cible', () {
      final vignettes =
          TimelinePreviewManifest.fromJson(Map<String, dynamic>.from(manifest));
      expect(
        SkipIntroPeekWindow.fastForward(vignettes,
            from: const Duration(seconds: 60), target: arrivalAt),
        [6, 7, 8, 9, 10, 11],
        reason: 'la 11e, à 1:50, est la dernière dans le passage ; après, '
            'c’est l’arrivée, que montre l’image exacte',
      );
      expect(
        SkipIntroPeekWindow.fastForward(vignettes,
            from: const Duration(seconds: 112), target: arrivalAt),
        isEmpty,
        reason: 'une seule vignette : rien à faire défiler',
      );
      final long = SkipIntroPeekWindow.fastForward(vignettes,
          from: Duration.zero, target: const Duration(seconds: 600));
      expect(long, hasLength(SkipIntroPeekWindow.maxFrames));
      expect(long.first, 0);
      expect(long.last, 59);
      expect(
        SkipIntroPeekWindow.fastForward(null,
            from: Duration.zero, target: arrivalAt),
        isEmpty,
      );
    });

    test('l’avance rapide accélère, finit avant le compte à rebours, et ne '
        'revient jamais en arrière', () {
      expect(SkipIntroPeekWindow.stepAt(6, 0), 0);
      expect(SkipIntroPeekWindow.stepAt(6, SkipIntroPeekWindow.run), 6,
          reason: 'la dernière seconde montre l’arrivée');
      expect(SkipIntroPeekWindow.stepAt(6, 1), 6);
      expect(SkipIntroPeekWindow.stepAt(0, 0.3), 0, reason: 'l’arrivée seule');
      var last = 0;
      for (var p = 0.0; p <= 1; p += 0.01) {
        final step = SkipIntroPeekWindow.stepAt(6, p);
        expect(step, greaterThanOrEqualTo(last));
        last = step;
      }
      // Lent au départ : la première image tient plus longtemps qu'une du
      // milieu.
      expect(SkipIntroPeekWindow.stepAt(6, 0.12), 0);
    });

    testWidgets('le passage file en avance rapide dans la fenêtre, puis elle '
        'se pose sur l’arrivée', (tester) async {
      final previews = await previewsFor(tester, withArrival: true);
      await pumpPill(tester, previews, position: const Duration(seconds: 60));
      // Les vignettes demandées par la fenêtre arrivent, une à une.
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
      await tester.pump();
      int shown() => tester
          .widget<IndexedStack>(
              find.descendant(of: window, matching: find.byType(IndexedStack)))
          .index!;

      for (final index in [6, 7, 8, 9, 10, 11]) {
        expect(previews.hasExact(index), isTrue, reason: 'vignette $index');
      }
      expect(shown(), 0);
      await tester.pump(const Duration(milliseconds: 2000));
      expect(shown(), inInclusiveRange(1, 5), reason: 'en pleine avance');
      await tester.pump(const Duration(milliseconds: 2200));
      expect(shown(), 6, reason: 'la dernière seconde : l’arrivée');
      expect(tester.widget<RawImage>(exact).image, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la fenêtre montre la suite du film, plus le passage sauté',
        (tester) async {
      await pumpPill(tester, await previewsFor(tester, withArrival: true));

      expect(peek, findsOneWidget);
      expect(find.text('Passer l’intro'), findsOneWidget);
      expect(seconds(tester), '5');
      expect(tester.getSize(window), SkipIntroPeekWindow.size);
      expect(tester.widget<RawImage>(exact).image, isNotNull);
      expect(exactOpacity(tester), 1);
      await tester.pump(const Duration(milliseconds: 2500));
      expect(seconds(tester), '3');
      expect(tester.takeException(), isNull);
    });

    testWidgets('le temps que l’image exacte arrive, la vignette d’après la '
        'cible tient sa place, puis l’image apparaît en fondu', (tester) async {
      final previews = await previewsFor(tester);
      await pumpPill(tester, previews);
      // La vignette demandée par la fenêtre arrive, et la fenêtre se redessine.
      await tester.pump();
      expect(SkipIntroPeekWindow.standInIndex(previews.manifest, arrivalAt), 13);
      expect(previews.hasExact(13), isTrue, reason: 'demandée par la fenêtre');
      expect(
        find.descendant(of: window, matching: find.byType(Image)),
        findsOneWidget,
      );
      expect(exactOpacity(tester), 0);

      await tester.runAsync(() => previews.arrival!.prepare(arrivalAt.inSeconds));
      await tester.pump();
      expect(exactOpacity(tester), 1);
      expect(tester.widget<RawImage>(exact).image, isNotNull);
    });

    testWidgets('sans images, la pastille garde son simple remplissage',
        (tester) async {
      await pumpPill(tester, null);
      expect(peek, findsNothing);
      expect(find.byType(FractionallySizedBox), findsOneWidget);
    });

    testWidgets('sans compte à rebours, pas de fenêtre', (tester) async {
      await pumpPill(tester, await previewsFor(tester), autoSkipIn: null);
      expect(peek, findsNothing);
      expect(find.text('Passer l’intro'), findsOneWidget);
    });

    testWidgets('l’image grandit depuis la fenêtre entière, tant qu’elle est '
        'à l’écran', (tester) async {
      final previews = await previewsFor(tester, withArrival: true);
      await pumpPill(tester, previews);
      final arrival = previews.arrival!;

      expect(arrival.canFlyTo(arrivalAt.inSeconds), isTrue);
      expect(arrival.canFlyTo(60), isFalse, reason: 'une autre cible');
      final origin = arrival.origin()!;
      final shown = tester.getRect(window);
      expect(origin.left, closeTo(shown.left, 0.5));
      expect(origin.top, closeTo(shown.top, 0.5));
      expect(origin.width, closeTo(SkipIntroPeekWindow.size.width, 0.5));
      expect(origin.height, closeTo(SkipIntroPeekWindow.size.height, 0.5));

      await pumpPill(tester, previews, autoSkipIn: null);
      expect(arrival.canFlyTo(arrivalAt.inSeconds), isFalse,
          reason: 'sans fenêtre à l’écran, rien n’en sort');
      await tester.pumpWidget(const SizedBox());
      expect(arrival.origin(), isNull);
    });

    testWidgets('pressée, la pastille saute', (tester) async {
      var pressed = 0;
      await pumpPill(
        tester,
        await previewsFor(tester, withArrival: true),
        onPressed: () => pressed++,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(peek);
      await tester.pump();
      expect(pressed, 1);
    });

    testWidgets(
        'le récap sauté débouche sur l’intro : le remplissage et les secondes '
        'repartent du début', (tester) async {
      final previews = await previewsFor(tester);
      await pumpPill(tester, previews, segment: SkipSegment.recap);
      expect(find.text('Passer le récap'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 4900));
      expect(seconds(tester), '1');

      await pumpPill(
        tester,
        previews,
        target: const Duration(seconds: 240),
      );
      expect(find.text('Passer l’intro'), findsOneWidget);
      expect(seconds(tester), '5');
      await tester.pump(const Duration(milliseconds: 2500));
      expect(seconds(tester), '3');
    });

    testWidgets(
        'sous la souris le compte à rebours s’arrête ; elle s’en va, tout '
        'repart du début', (tester) async {
      final holds = <bool>[];
      await pumpPill(
        tester,
        await previewsFor(tester),
        onHoldChanged: holds.add,
      );
      await tester.pump(const Duration(milliseconds: 2500));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(peek));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(seconds(tester), '3', reason: 'en attente sous la souris');

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(seconds(tester), '5');
      expect(holds, [true, false]);
    });
  });
}
