import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/tv/nav/tv_back.dart';
import 'package:onyx/tv/nav/tv_focusable.dart';
import 'package:onyx/tv/tizen_exit_dialog.dart';

import 'support/tv_nav_harness.dart';

/// Exigence QA du Samsung TV Store : un appui sur Retour (`10009`, réécrit en
/// Échap) à la racine de l'app affiche une confirmation avant de quitter via
/// `tizen.application.getCurrentApplication().exit()`.
void main() {
  tearDown(() {
    TvBack.debugIsTizenOverride = null;
    TvBack.debugExitAppOverride = null;
    TizenExitDialog.resetForTest();
  });

  Widget rootHome() => Scaffold(
        body: Center(
          child: TvFocusable(
            autofocus: true,
            onSelect: () {},
            child: const Text('Accueil'),
          ),
        ),
      );

  testWidgets(
      'Retour à la racine sur Tizen ouvre la confirmation et peut annuler',
      (tester) async {
    var exited = false;
    TvBack.debugIsTizenOverride = true;
    TvBack.debugExitAppOverride = () => exited = true;

    await TvNavHarness.pump(tester, rootHome(), browser: true);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('Quitter Onyx ?'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);
    expect(find.text('Quitter'), findsOneWidget);
    expect(exited, isFalse);

    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    expect(find.text('Quitter Onyx ?'), findsNothing);
    expect(exited, isFalse);
  });

  testWidgets('Confirmer dans la boîte de sortie appelle la sortie Tizen',
      (tester) async {
    var exited = false;
    TvBack.debugIsTizenOverride = true;
    TvBack.debugExitAppOverride = () => exited = true;

    await TvNavHarness.pump(tester, rootHome(), browser: true);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quitter'));
    await tester.pumpAndSettle();

    expect(find.text('Quitter Onyx ?'), findsNothing);
    expect(exited, isTrue);
  });

  // Vu sur une capture en 1920 × 1080 : hors de `TvUiScale`, la boîte tenait
  // dans un septième de la largeur, illisible du canapé.
  testWidgets('la boîte est à l’échelle du téléviseur', (tester) async {
    TvBack.debugIsTizenOverride = true;
    await TvNavHarness.pump(tester, rootHome(), browser: true);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final title = find.text('Quitter Onyx ?');
    expect(
      tester.getRect(title).height,
      closeTo(tester.getSize(title).height * 1.5, 0.5),
    );
  });
}
