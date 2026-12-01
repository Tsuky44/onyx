import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/playback/timeline_previews.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_button.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_strip.dart';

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

  group('en pellicule', () {
    // Une image toutes les 10 s : une intro de 0:42 à 1:58 en tient huit.
    const manifest = {'interval': 10, 'count': 300, 'width': 320, 'height': 180};

    Future<TimelinePreviews> previewsFor(WidgetTester tester) async {
      final previews = TimelinePreviews(
        open: () async => manifest,
        fetch: (index) async => _png,
      );
      addTearDown(previews.dispose);
      await previews.start();
      return previews;
    }

    Future<void> pumpPill(
      WidgetTester tester,
      TimelinePreviews? previews, {
      Duration? autoSkipIn = const Duration(seconds: 5),
      Duration target = const Duration(seconds: 118),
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
              position: const Duration(seconds: 42),
              target: target,
            ),
          ),
        ),
      ));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
    }

    final pellicule = find.byKey(const ValueKey('skip-intro-pellicule'));
    final arrival = find.byKey(const ValueKey('skip-intro-arrival'));
    String seconds(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('skip-intro-seconds')))
        .data!;

    testWidgets(
        'avec les images de la barre, le compte à rebours défile en pellicule '
        'et dit les secondes qui restent', (tester) async {
      await pumpPill(tester, await previewsFor(tester));

      expect(pellicule, findsOneWidget);
      expect(find.text('Passer l’intro'), findsOneWidget);
      expect(seconds(tester), '5');
      // De 0:42 à 1:58 : les images 4 à 12, huit au plus dans la pellicule.
      expect(
        find.descendant(
          of: find.byType(SkipIntroStripWindow),
          matching: find.byType(Image),
        ),
        findsNWidgets(SkipIntroStrip.maxFrames),
      );

      final row = find.descendant(
        of: find.byType(SkipIntroStripWindow),
        matching: find.byType(Row),
      );
      final start = tester.getTopLeft(row).dx;
      await tester.pump(const Duration(milliseconds: 2500));
      expect(seconds(tester), '3');
      // La pellicule file vers la gauche.
      expect(tester.getTopLeft(row).dx, lessThan(start - 100));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sans images, ou pour un passage trop court, la pastille '
        'garde son simple remplissage', (tester) async {
      await pumpPill(tester, null);
      expect(pellicule, findsNothing);
      expect(find.byType(FractionallySizedBox), findsOneWidget);

      // 0:42 à 0:50 : deux images, pas de quoi défiler.
      await pumpPill(
        tester,
        await previewsFor(tester),
        target: const Duration(seconds: 50),
      );
      expect(pellicule, findsNothing);
    });

    testWidgets('sans compte à rebours, pas de pellicule', (tester) async {
      await pumpPill(tester, await previewsFor(tester), autoSkipIn: null);
      expect(pellicule, findsNothing);
      expect(find.text('Passer l’intro'), findsOneWidget);
    });

    testWidgets(
        'au bout du compte à rebours, l’image d’arrivée s’ouvre de la '
        'pastille au plein écran, puis se retire', (tester) async {
      await pumpPill(tester, await previewsFor(tester));
      final window = tester.getRect(find.byType(SkipIntroStripWindow));

      await tester.pump(const Duration(milliseconds: 4700));
      expect(arrival, findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(arrival, findsOneWidget);
      // Elle part de sa place dans la fenêtre de la pastille.
      expect(window.contains(tester.getCenter(arrival)), isTrue);

      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getSize(arrival), const Size(1280, 720));

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(arrival, findsNothing);
    });

    testWidgets('pressée, la pastille saute et ouvre l’arrivée',
        (tester) async {
      var pressed = 0;
      await pumpPill(
        tester,
        await previewsFor(tester),
        onPressed: () => pressed++,
      );
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(pellicule);
      await tester.pump();
      expect(pressed, 1);
      expect(arrival, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(arrival, findsNothing);
    });

    testWidgets(
        'sous la souris la pellicule s’arrête ; elle s’en va, tout repart '
        'du début', (tester) async {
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
      await mouse.moveTo(tester.getCenter(pellicule));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(seconds(tester), '3', reason: 'en attente sous la souris');
      expect(arrival, findsNothing);

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(seconds(tester), '5');
      expect(holds, [true, false]);
    });

    testWidgets('sous « réduire les animations », le saut coupe',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpPill(tester, await previewsFor(tester));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(arrival, findsNothing);
    });
  });
}
