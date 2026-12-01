import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/playback/skip_segments.dart';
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
              position: const Duration(seconds: 42),
              target: target,
              segment: segment,
            ),
          ),
        ),
      ));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
    }

    final pellicule = find.byKey(const ValueKey('skip-intro-pellicule'));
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

    /// Les images de la barre de lecture sont toutes dans la fenêtre de la
    /// pastille, à leur taille de vignette : aucune sur la vidéo.
    void expectNoImageOutside(WidgetTester tester) {
      final images = find.byType(Image);
      expect(
        find
            .descendant(
              of: find.byType(SkipIntroStripWindow),
              matching: images,
            )
            .evaluate()
            .length,
        images.evaluate().length,
      );
      for (final image in images.evaluate()) {
        expect((image.renderObject! as RenderBox).size,
            SkipIntroStripWindow.frame);
      }
    }

    testWidgets(
        'au bout du compte à rebours et après, aucune image ne sort de la '
        'pastille', (tester) async {
      await pumpPill(tester, await previewsFor(tester));
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expectNoImageOutside(tester);
      }
      expect(find.byType(Image), findsNWidgets(SkipIntroStrip.maxFrames));
    });

    testWidgets('pressée, la pastille saute, et aucune image n’en sort',
        (tester) async {
      var pressed = 0;
      await pumpPill(
        tester,
        await previewsFor(tester),
        onPressed: () => pressed++,
      );
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(pellicule);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expectNoImageOutside(tester);
      }
      expect(pressed, 1);
    });

    group('avec l’image exacte de l’arrivée', () {
      final arrivalFrame = find.byKey(const ValueKey('skip-intro-arrival-frame'));

      Future<TimelinePreviews> previewsWithArrival(WidgetTester tester) async {
        final previews = TimelinePreviews(
          open: () async => manifest,
          fetch: (index) async => _png,
          fetchExact: (second) async => _png,
        );
        addTearDown(previews.dispose);
        await previews.start();
        // Le décodage d'une image est un vrai travail asynchrone.
        await tester.runAsync(() => previews.arrival!.prepare(118));
        return previews;
      }

      testWidgets('la dernière case la montre, à la place de l’image de la '
          'barre', (tester) async {
        final previews = await previewsWithArrival(tester);
        await pumpPill(tester, previews);

        expect(arrivalFrame, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SkipIntroStripWindow),
            matching: find.byType(Image),
          ),
          findsNWidgets(SkipIntroStrip.maxFrames - 1),
        );
        expect(tester.getSize(arrivalFrame), SkipIntroStripWindow.frame);
      });

      testWidgets('elle part de sa case une fois la pellicule posée, de la '
          'fenêtre entière avant', (tester) async {
        final previews = await previewsWithArrival(tester);
        await pumpPill(tester, previews);
        final arrival = previews.arrival!;
        final window = tester.getRect(find.byType(SkipIntroStripWindow));

        expect(arrival.canFlyTo(118), isTrue);
        expect(arrival.canFlyTo(60), isFalse, reason: 'une autre cible');
        final early = arrival.origin()!;
        expect(early.width, closeTo(window.width, 0.5));
        expect(early.center.dx, closeTo(window.center.dx, 0.5));

        await tester.pump(const Duration(seconds: 5));
        final settled = arrival.origin()!;
        expect(settled.width, closeTo(SkipIntroStripWindow.frame.width, 0.5));
        expect(settled.height, closeTo(SkipIntroStripWindow.frame.height, 0.5));
        expect(settled.center.dx, closeTo(window.center.dx, 0.5));
        expect(
          settled.center.dx,
          closeTo(tester.getCenter(arrivalFrame).dx, 0.5),
          reason: 'l’image s’ouvre de là où on la voit',
        );
      });

      testWidgets('sans pellicule à l’écran, rien ne peut en sortir',
          (tester) async {
        final previews = await previewsWithArrival(tester);
        await pumpPill(tester, previews, autoSkipIn: null);
        expect(arrivalFrame, findsNothing);
        expect(previews.arrival!.canFlyTo(118), isFalse);

        await tester.pumpWidget(const SizedBox());
        expect(previews.arrival!.origin(), isNull);
      });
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

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(seconds(tester), '5');
      expect(holds, [true, false]);
    });
  });
}
