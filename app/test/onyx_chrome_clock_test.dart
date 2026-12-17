import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_clock.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_top_row.dart';
import 'package:onyx/screens/player/widgets/pause_clock.dart';

import 'onyx_controls_layer_test.dart' show pumpChrome;

/// L'heure au milieu de la barre du haut d'un téléviseur et d'un écran à
/// souris, jamais sur un écran tenu en main. Voir
/// `docs/adr/2026-12-16-tsuky-l-heure-au-centre-du-lecteur.md`.
void main() {
  final clock = find.byKey(const ValueKey('onyx-clock'));

  /// L'heure se voit : elle est montée et sa boîte n'est pas nulle.
  bool shown(WidgetTester tester) =>
      tester.any(clock) && !tester.getSize(clock).isEmpty;

  testWidgets('à la souris, l’heure est au milieu exact de la barre du haut',
      (tester) async {
    await pumpChrome(tester, width: 1280);
    expect(shown(tester), isTrue);
    final centre = tester.getCenter(clock);
    expect(centre.dx, closeTo(640, 0.5));
    // Dans la rangée de Retour, pas plus bas.
    final back = tester.getCenter(find.byKey(const ValueKey('onyx-back')));
    expect(centre.dy, closeTo(back.dy, 2));
  });

  testWidgets('sur un téléviseur, l’heure est au milieu de la barre du haut',
      (tester) async {
    await pumpChrome(tester, width: 1280, height: 720, isTv: true);
    expect(shown(tester), isTrue);
    expect(tester.getCenter(clock).dx, closeTo(640, 0.5));
  });

  testWidgets('un écran tenu en main n’a pas l’heure', (tester) async {
    await pumpChrome(tester, width: 844, height: 390, handheld: true);
    expect(clock, findsNothing);
  });

  testWidgets(
      'une fenêtre trop étroite perd l’heure plutôt que de la poser '
      'sur un bouton', (tester) async {
    await pumpChrome(tester, width: 420);
    expect(shown(tester), isFalse);
  });

  test('l’heure tient si elle laisse sa place au logo et aux boutons', () {
    final m = OnyxChromeTheme.metricsFor(1280);
    final s = OnyxChromeClock.sizeFor(m);
    final size = Size(PauseClock.widthFor(s), PauseClock.heightFor(s));
    final lead = m.hitSize + 8 + OnyxTopRow.logoMin(m);
    bool fits(double width, double trail) =>
        OnyxTopRowLayout.clockFits(width, trail, size, leadMin: lead);
    expect(fits(1280, 400), isTrue);
    // Les boutons passeraient sous l'heure.
    expect(fits(1280, 640), isFalse);
    // Le logo n'aurait plus sa place.
    expect(fits(360, 0), isFalse);
  });

  // [PauseClock] prend la place de l'encre de ses chiffres : une découpe posée
  // à ce ras-là leur mangeait le haut dès que la ligne de base s'arrondissait
  // au pixel.
  testWidgets('la découpe laisse de la marge autour des chiffres',
      (tester) async {
    await pumpChrome(tester, width: 1280);
    final ink = tester.getRect(clock);
    final clip = tester.getRect(
      find.ancestor(of: clock, matching: find.byType(ClipRect)).first,
    );
    expect(clip.top, lessThanOrEqualTo(ink.top - 1));
    expect(clip.bottom, greaterThanOrEqualTo(ink.bottom + 1));
    expect(clip.left, lessThanOrEqualTo(ink.left - 1));
    expect(clip.right, greaterThanOrEqualTo(ink.right + 1));
  });

  test('l’heure est discrète : plus petite que le logo', () {
    final m = OnyxChromeTheme.metricsFor(1280);
    expect(
      PauseClock.heightFor(OnyxChromeClock.sizeFor(m)),
      lessThan(m.logoHeight / 2),
    );
  });

  testWidgets('l’heure avance à la minute tant que le chrome est à l’image',
      (tester) async {
    var now = DateTime(2026, 12, 16, 21, 14, 50);
    Future<void> pump({required bool ticking}) => tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: OnyxChromeClock(
                metrics: OnyxChromeTheme.metricsFor(1280),
                ticking: ticking,
                clock: () => now,
              ),
            ),
          ),
        );
    await pump(ticking: true);
    expect(find.text('21'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);

    now = DateTime(2026, 12, 16, 21, 15);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('15'), findsOneWidget);

    // Masqué, il ne réveille plus rien : le banc refuse un test qui finit
    // avec un minuteur en vol.
    await pump(ticking: false);
  });
}
