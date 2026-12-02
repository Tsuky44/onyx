import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/tv/tv_mode.dart';

/// Les paramètres en cartes (ADR 2026-12-01-tsuky-parametres-en-cartes) : sur
/// un écran large, les cartes d'une rangée sont côte à côte et à la même
/// hauteur ; sur un téléphone et sur un téléviseur, elles s'empilent.
void main() {
  Future<void> pump(WidgetTester tester, Widget row,
      {double width = 1200, bool tv = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: TvScope(
        isTv: tv,
        child: Scaffold(body: ListView(children: [row])),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Size cardSize(WidgetTester tester, String title) => tester.getSize(find
      .ancestor(of: find.text(title), matching: find.byType(Material))
      .first);

  Offset cardTopLeft(WidgetTester tester, String title) =>
      tester.getTopLeft(find
          .ancestor(of: find.text(title), matching: find.byType(Material))
          .first);

  SettingsGroup group(String title, int rows) => SettingsGroup(
        title: title,
        children: [
          for (var i = 0; i < rows; i++) SettingsTile(title: '$title $i'),
        ],
      );

  testWidgets('les cartes d’une rangée prennent la hauteur de la plus haute',
      (tester) async {
    await pump(tester,
        SettingsCardRow(children: [group('Courte', 1), group('Haute', 4)]));

    expect(cardSize(tester, 'Courte').height, cardSize(tester, 'Haute').height);
    expect(cardTopLeft(tester, 'Courte').dy, cardTopLeft(tester, 'Haute').dy);
    expect(cardTopLeft(tester, 'Courte').dx,
        lessThan(cardTopLeft(tester, 'Haute').dx));
  });

  testWidgets('une carte qui grandit après coup fait grandir la rangée',
      (tester) async {
    // Le défaut que ce test verrouille : la carte des appareils reçoit sa
    // liste après l'ouverture. Sous une hauteur imposée, elle se remesurait
    // seule et débordait de la rangée.
    final rows = ValueNotifier(1);
    await pump(
      tester,
      SettingsCardRow(children: [
        ValueListenableBuilder<int>(
          valueListenable: rows,
          builder: (context, count, _) => group('Chargée', count),
        ),
        group('Voisine', 2),
      ]),
    );

    rows.value = 6;
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
        cardSize(tester, 'Voisine').height, cardSize(tester, 'Chargée').height);
  });

  testWidgets('sur un téléphone, les cartes s’empilent', (tester) async {
    await pump(
        tester, SettingsCardRow(children: [group('Une', 1), group('Deux', 1)]),
        width: 400);

    expect(cardTopLeft(tester, 'Une').dx, cardTopLeft(tester, 'Deux').dx);
    expect(cardTopLeft(tester, 'Deux').dy,
        greaterThan(cardTopLeft(tester, 'Une').dy));
  });

  testWidgets(
      'sur un téléviseur, les cartes s’empilent : Haut et Bas suivent les '
      'réglages dans l’ordre', (tester) async {
    await pump(
        tester, SettingsCardRow(children: [group('Une', 1), group('Deux', 1)]),
        tv: true);

    expect(cardTopLeft(tester, 'Une').dx, cardTopLeft(tester, 'Deux').dx);
    expect(cardTopLeft(tester, 'Deux').dy,
        greaterThan(cardTopLeft(tester, 'Une').dy));
  });
}
