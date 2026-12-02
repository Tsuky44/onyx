import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/settings/settings_categories.dart';
import 'package:onyx/screens/settings/settings_sections.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/tv/tv_mode.dart';

/// L'administration sur toute la largeur, en cartes serrées (ADR
/// 2026-12-02-tsuky-administration-pleine-largeur).
void main() {
  Future<void> pump(WidgetTester tester, Widget page,
      {double width = 1400, bool wide = true, bool tv = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: TvScope(
        isTv: tv,
        child: Scaffold(
          body: SettingsLayout(
            isWide: wide,
            openSection: (_) {},
            child: page,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Rect cardOf(WidgetTester tester, String title) => tester.getRect(find
      .ancestor(of: find.text(title), matching: find.byType(Material))
      .first);

  SettingsGroup group(String title) => SettingsGroup(
        title: title,
        children: [SettingsTile(title: '$title 1')],
      );

  test('le Serveur est une seule page, et ses anciennes adresses l’ouvrent',
      () {
    final server = settingsCategoriesFor(Permissions.all)
        .firstWhere((c) => c.id == SettingsSections.server);

    // Une seule page : pas d'onglets au-dessus de ses cartes.
    expect(server.sections, hasLength(1));
    for (final id in [
      SettingsSections.integrations,
      SettingsSections.security,
      SettingsSections.serverLogs,
      SettingsSections.announcement,
      SettingsSections.linkedServers,
    ]) {
      expect(server.opens(id), isTrue, reason: id);
    }
  });

  testWidgets('une page d’administration prend toute la largeur',
      (tester) async {
    await pump(
      tester,
      SettingsPage(
        fill: true,
        title: 'Admin',
        description: 'Une phrase qu’un écran large ne montre plus.',
        children: [group('Carte')],
      ),
    );

    // 20 px de marge de chaque côté, et rien qui borne la largeur.
    expect(cardOf(tester, 'Carte').width, 1400 - 40);
    expect(find.text('Une phrase qu’un écran large ne montre plus.'),
        findsNothing);
  });

  testWidgets('une page de l’utilisateur garde sa colonne bornée',
      (tester) async {
    await pump(
      tester,
      SettingsPage(
        title: 'Moi',
        description: 'Ma phrase.',
        children: [group('Carte')],
      ),
    );

    expect(cardOf(tester, 'Carte').width, SettingsPage.listMaxWidth);
    expect(find.text('Ma phrase.'), findsOneWidget);
  });

  testWidgets('les cartes d’une page d’administration sont serrées',
      (tester) async {
    await pump(
      tester,
      SettingsPage(
        fill: true,
        title: 'Admin',
        description: '',
        children: [
          SettingsCardColumns(columns: [
            [group('Gauche')],
            [group('Droite')],
          ]),
        ],
      ),
    );

    final left = cardOf(tester, 'Gauche');
    final right = cardOf(tester, 'Droite');
    expect(right.left - left.right, kSettingsDenseCardGap);
    expect(right.top, left.top);
  });

  for (final (label, width, tv) in [
    ('un téléphone', 420.0, false),
    ('un téléviseur', 1400.0, true),
  ]) {
    testWidgets('sur $label, les colonnes s’empilent dans l’ordre',
        (tester) async {
      await pump(
        tester,
        ListView(children: [
          SettingsCardColumns(columns: [
            [group('Première'), group('Deuxième')],
            [group('Troisième')],
          ]),
        ]),
        width: width,
        wide: false,
        tv: tv,
      );

      final first = cardOf(tester, 'Première');
      final second = cardOf(tester, 'Deuxième');
      final third = cardOf(tester, 'Troisième');
      expect(second.top, greaterThan(first.top));
      expect(third.top, greaterThan(second.top));
      expect(third.left, first.left);
    });
  }
}
