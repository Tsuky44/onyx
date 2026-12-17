import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/player/widgets/pause_clock.dart';
import 'package:onyx/screens/shell/shell_header_clock.dart';
import 'package:onyx/tv/tv_mode.dart';

/// L'heure au bout de l'en-tête de l'app
/// (`docs/adr/2026-12-17-tsuky-l-heure-dans-l-en-tete.md`).
Future<void> _pump(
  WidgetTester tester, {
  required double width,
  bool isTv = false,
  DateTime Function() clock = DateTime.now,
  bool ticking = true,
}) async {
  tester.view.physicalSize = Size(width, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(TvScope(
    isTv: isTv,
    child: MaterialApp(
      home: Center(
        child: TickerMode(
          enabled: ticking,
          child: ShellHeaderClock(clock: clock),
        ),
      ),
    ),
  ));
}

String _time(WidgetTester tester) =>
    tester.widget<PauseClock>(find.byType(PauseClock)).time;

void main() {
  testWidgets('une fenêtre d’ordinateur large donne l’heure', (tester) async {
    await _pump(tester, width: 1280);
    expect(find.byType(PauseClock), findsOneWidget);
  });

  testWidgets('une fenêtre étroite la laisse aux onglets', (tester) async {
    await _pump(tester, width: ShellHeaderClock.minWindowWidth - 1);
    expect(find.byType(PauseClock), findsNothing);
  });

  testWidgets('un téléviseur la garde quelle que soit sa page',
      (tester) async {
    await _pump(tester, width: 960, isTv: true);
    expect(find.byType(PauseClock), findsOneWidget);
  });

  testWidgets('elle change à la minute', (tester) async {
    var now = DateTime(2026, 12, 17, 21, 47, 58);
    await _pump(tester, width: 1280, clock: () => now);
    expect(_time(tester), '21:47');

    now = DateTime(2026, 12, 17, 21, 48);
    await tester.pump(const Duration(seconds: 2));
    expect(_time(tester), '21:48');
  });

  testWidgets('sous une autre page, aucun minuteur ne tourne', (tester) async {
    var now = DateTime(2026, 12, 17, 21, 47, 58);
    await _pump(tester, width: 1280, clock: () => now, ticking: false);

    now = DateTime(2026, 12, 17, 21, 48);
    await tester.pump(const Duration(minutes: 2));
    expect(_time(tester), '21:47');
  });
}
