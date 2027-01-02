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

  // Trois colonnes qui ne tiennent plus se replient en deux plutôt que de
  // s'empiler toutes (ADR 2026-12-09-tsuky-parametres-utilisateur-pleine-
  // largeur) : la troisième passe sous la première.
  testWidgets('les colonnes trop étroites se regroupent avant de s’empiler',
      (tester) async {
    Widget columns() => SettingsCardColumns(
          minColumnWidth: 340,
          columns: [
            [group('A', 1)],
            [group('B', 1)],
            [group('C', 1)],
          ],
        );

    await pump(tester, columns(), width: 1200);
    expect(cardTopLeft(tester, 'A').dy, cardTopLeft(tester, 'C').dy);
    expect(
        cardTopLeft(tester, 'C').dx, greaterThan(cardTopLeft(tester, 'B').dx));

    await pump(tester, columns(), width: 900);
    expect(cardTopLeft(tester, 'C').dx, cardTopLeft(tester, 'A').dx);
    expect(
        cardTopLeft(tester, 'C').dy, greaterThan(cardTopLeft(tester, 'A').dy));
    expect(cardTopLeft(tester, 'B').dy, cardTopLeft(tester, 'A').dy);
    expect(
        cardTopLeft(tester, 'B').dx, greaterThan(cardTopLeft(tester, 'A').dx));

    await pump(tester, columns(), width: 600);
    expect(cardTopLeft(tester, 'B').dx, cardTopLeft(tester, 'A').dx);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deux colonnes alignées finissent au même niveau',
      (tester) async {
    Future<(Rect, Rect)> bottoms(int left, int right) async {
      await pump(
        tester,
        SettingsCardColumns(alignBottoms: true, columns: [
          [group('A', 1), group('B', left)],
          [group('C', right)],
        ]),
      );
      Rect rect(String title) =>
          cardTopLeft(tester, title) & cardSize(tester, title);
      // La première carte garde sa hauteur : seule la dernière s'étire.
      expect(rect('B').top - rect('A').bottom, kSettingsCardGap);
      return (rect('B'), rect('C'));
    }

    for (final (left, right) in [(1, 6), (6, 1)]) {
      final (b, c) = await bottoms(left, right);
      expect(b.bottom, moreOrLessEquals(c.bottom));
    }
    expect(tester.takeException(), isNull);
  });

  test('une colonne d’une part est la première à manquer de place', () {
    int fit(double width) => SettingsCardColumns.fitting(width,
        count: 3, flex: const [2, 1, 1], minColumnWidth: 340, gap: 20);
    expect(fit(1500), 3);
    expect(fit(1200), 2, reason: '1160 / 4 = 290 : trop étroit à trois');
    expect(fit(600), 1);
  });
}
