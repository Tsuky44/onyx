import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/player/hooks/use_intro_skip_fade.dart';
import 'package:onyx/screens/player/playback/skip_arrival.dart';
import 'package:onyx/screens/player/widgets/skip_arrival_flight.dart';
import 'package:onyx/theme/lite_mode.dart';

/// Un PNG d'un pixel : de quoi décoder une image dans un test.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

const _target = Duration(seconds: 100);
const _screen = Size(1280, 720);

/// La case de la pastille, en bas à droite de l'écran.
const _pill = Rect.fromLTWH(1100, 620, 78, 44);

/// L'image d'arrivée sort de la pastille, couvre l'écran à la place exacte de
/// l'image du film, et s'efface quand le fondu le dit.
void main() {
  final flight = find.byKey(const ValueKey('skip-arrival-flight'));

  Future<({SkipArrival arrival, IntroSkipFade fade})> pumpFlight(
    WidgetTester tester, {
    double aspectRatio = 16 / 9,
    bool lite = false,
    Rect? pill = _pill,
  }) async {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final arrival = SkipArrival(fetch: (second) async => _png, onReady: () {});
    // Le décodage d'une image est un vrai travail asynchrone.
    await tester.runAsync(() => arrival.prepare(_target.inSeconds));
    arrival.attachOrigin(() => pill);
    final fade = IntroSkipFade(
      setGain: (gain) async {},
      position: () => const Duration(seconds: 20),
      mayFade: () => true,
      hasArrival: (target) => arrival.imageAt(target.inSeconds) != null,
    );
    await tester.pumpWidget(MaterialApp(
      home: LiteScope(
        isLite: lite,
        child: SkipArrivalFlight(
          fade: fade,
          arrival: arrival,
          fit: BoxFit.contain,
          aspectRatio: aspectRatio,
        ),
      ),
    ));
    return (arrival: arrival, fade: fade);
  }

  /// Un test avec l'envol monté. Tout se range avant la fin du test : une
  /// minuterie du fondu encore armée y serait une erreur.
  void onFlight(
    String description,
    Future<void> Function(WidgetTester tester, IntroSkipFade fade) body, {
    double aspectRatio = 16 / 9,
    bool lite = false,
    Rect? pill = _pill,
  }) {
    testWidgets(description, (tester) async {
      final bench = await pumpFlight(
        tester,
        aspectRatio: aspectRatio,
        lite: lite,
        pill: pill,
      );
      try {
        await body(tester, bench.fade);
      } finally {
        // L'écran d'abord, comme le lecteur ; puis le fondu.
        await tester.pumpWidget(const SizedBox());
        bench.fade.dispose();
        bench.arrival.dispose();
      }
    });
  }

  void expectRect(Rect actual, Rect expected) {
    expect(actual.left, closeTo(expected.left, 0.5));
    expect(actual.top, closeTo(expected.top, 0.5));
    expect(actual.width, closeTo(expected.width, 0.5));
    expect(actual.height, closeTo(expected.height, 0.5));
  }

  onFlight('sans saut, elle ne dessine rien', (tester, fade) async {
    expect(flight, findsNothing);
  });

  onFlight('elle part de la pastille et finit à la place de l’image du film',
      (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();

    final start = tester.getRect(flight);
    expect(start.center.dx, closeTo(_pill.center.dx, 1));
    expect(start.center.dy, closeTo(_pill.center.dy, 1));
    expect(start.width, closeTo(_pill.width, 2));

    await tester.pump(IntroSkipFade.opening ~/ 2);
    final midway = tester.getRect(flight);
    expect(midway.width, greaterThan(start.width));
    expect(midway.width, lessThan(_screen.width));

    await tester.pump(IntroSkipFade.opening);
    expectRect(tester.getRect(flight), Offset.zero & _screen);
    expect(tester.takeException(), isNull);
  });

  onFlight('un film plus large que l’écran garde ses bandes : elle finit '
      'sur l’image, pas sur tout l’écran', aspectRatio: 2.4,
      (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();
    await tester.pump(IntroSkipFade.opening);

    final end = tester.getRect(flight);
    expect(end.width, closeTo(_screen.width, 0.5));
    expect(end.height, closeTo(_screen.width / 2.4, 0.5));
    expect(end.center.dy, closeTo(_screen.height / 2, 0.5));
  });

  onFlight('elle tient l’écran pendant le saut, puis s’efface et se retire',
      (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();
    await tester.pump(IntroSkipFade.opening + IntroSkipFade.painted);
    expect(fade.holdsScreen, isTrue);

    await tester.pump(const Duration(seconds: 2));
    expect(flight, findsOneWidget, reason: 'la lecture n’a pas atterri');

    fade.interrupt();
    await tester.pump();
    expect(flight, findsOneWidget, reason: 'elle s’efface, elle ne coupe pas');
    await tester.pump(IntroSkipFade.back + const Duration(milliseconds: 20));
    await tester.pump();
    expect(flight, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  onFlight('la sortie du lecteur la retire d’un coup', (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();
    await tester.pump(IntroSkipFade.opening);
    expect(flight, findsOneWidget);

    fade.cut();
    await tester.pump();
    expect(flight, findsNothing);
  });

  onFlight('en mode léger rien ne se déplace : elle apparaît à sa place',
      lite: true, (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();
    expectRect(tester.getRect(flight), Offset.zero & _screen);
    await tester.pump(IntroSkipFade.opening);
    expectRect(tester.getRect(flight), Offset.zero & _screen);
  });

  onFlight('sans pastille pour dire d’où partir, elle apparaît à sa place',
      pill: null, (tester, fade) async {
    unawaited(fade.beginSkip(_target));
    await tester.pump();
    expectRect(tester.getRect(flight), Offset.zero & _screen);
  });
}
