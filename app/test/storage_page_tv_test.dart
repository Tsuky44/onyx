import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/pages/storage_page.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_details_screen.dart';
import 'package:onyx/screens/settings/storage/storage_row.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/media_details_cache.dart';
import 'package:onyx/tv/nav/tv_nav_engine.dart';
import 'package:onyx/tv/nav/tv_nav_theme.dart';
import 'package:onyx/tv/nav/tv_region.dart';
import 'package:onyx/widgets/global/onyx_dialog.dart';
import 'package:provider/provider.dart';

import 'support/storage_bench.dart';
import 'support/tv_nav_harness.dart';

// Le gestionnaire de stockage à la télécommande, dans les deux systèmes de
// navigation : monté comme dans les réglages, une barre de catégories à gauche
// et la page à droite.

const _up = TraversalDirection.up;
const _down = TraversalDirection.down;
const _left = TraversalDirection.left;
const _right = TraversalDirection.right;

T? _around<T extends Widget>() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<T>();

/// La ligne où se trouve la télécommande, nulle hors de la liste.
String? get _row => _around<StorageRow>()?.item.title;

/// Le nom de la case visée.
String? get _checkbox => _around<StorageCheckbox>()?.label;

/// L'infobulle du bouton visé.
String? get _button => _around<IconButton>()?.tooltip;

/// Pose la télécommande sur la partie centrale de la ligne [title], celle qui
/// ouvre le détail : la plus large de ses cibles.
Future<void> _focusRow(WidgetTester tester, String title) async {
  final nodes = FocusManager.instance.rootScope.traversalDescendants
      .where((node) =>
          node.context?.findAncestorWidgetOfExactType<StorageRow>()?.item.title ==
          title)
      .toList()
    ..sort((a, b) => b.rect.width.compareTo(a.rect.width));
  nodes.first.requestFocus();
  await TvNavHarness.settle(tester);
  expect(_row, title, reason: 'point de départ');
}

void main() {
  setUp(MediaDetailsCache.clear);

  TvNavHarness.forEachEngine((engine) {
    Future<(TvNavHarness, StorageFakeApi)> pump(
      WidgetTester tester, {
      void Function(StorageFakeApi api)? prepare,
    }) async {
      final api = StorageFakeApi(storageList());
      prepare?.call(api);
      final nav = await TvNavHarness.pump(
        tester,
        Scaffold(
          body: TvRegion.panes(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TvRegion.pane(
                  child: SizedBox(
                    width: 260,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('Categorie'),
                    ),
                  ),
                ),
                Expanded(
                  child: TvRegion.pane(
                    child: SettingsLayout(
                      isWide: true,
                      openSection: (_) {},
                      child: const StoragePage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        engine: engine,
        around: (app) => Provider<ApiClient>.value(value: api, child: app),
      );
      await tester.pumpAndSettle();
      return (nav, api);
    }

    testWidgets('la case d’une ligne s’atteint par la gauche et se coche',
        (tester) async {
      final (nav, _) = await pump(tester);
      await _focusRow(tester, 'Alien');

      await nav.press(_left);
      expect(_checkbox, 'Sélectionner Alien');
      await nav.select();
      await tester.pumpAndSettle();
      expect(find.text('1 titre sélectionné · 12,0 Go'), findsOneWidget);

      await nav.press(_right);
      expect(_row, 'Alien');
      expect(_checkbox, isNull);
    });

    testWidgets('la suppression d’une ligne s’atteint par la droite',
        (tester) async {
      final (nav, _) = await pump(tester);
      await _focusRow(tester, 'Alien');
      await nav.press(_right);
      expect(_button, 'Supprimer Alien');
      await nav.press(_left);
      expect(_row, 'Alien');
      expect(_button, isNull);
    });

    testWidgets('haut et bas passent de ligne en ligne, puis à l’en-tête',
        (tester) async {
      final (nav, _) = await pump(tester);
      await _focusRow(tester, 'Alien');
      await nav.press(_down);
      expect(_row, 'Brazil');
      await nav.press(_up);
      expect(_row, 'Alien');
      await nav.press(_up);
      expect(_row, isNull, reason: 'aucun piège : on remonte aux filtres');
      expect(FocusManager.instance.primaryFocus, isNotNull);
    });

    testWidgets('gauche depuis la case rend la liste des catégories',
        (tester) async {
      final (nav, _) = await pump(tester);
      await _focusRow(tester, 'Alien');
      await nav.press(_left);
      await nav.press(_left);
      expect(nav.focusedLabel, 'Categorie');
    });

    testWidgets('OK ouvre le détail en écran, jamais en volet', (tester) async {
      final (nav, _) = await pump(tester);
      await _focusRow(tester, 'Alien');
      await nav.select();
      await tester.pumpAndSettle();
      expect(find.byType(StorageDetailsScreen), findsOneWidget);
    });

    // La barre de sélection est en haut de la liste, hors d'atteinte depuis
    // la soixantième ligne.
    testWidgets('un appui long ouvre les actions de la ligne', (tester) async {
      await pump(tester);
      await _focusRow(tester, 'Alien');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      switch (engine) {
        case TvNavEngine.legacy:
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
        case TvNavEngine.dpad:
          await tester.pump(
              TvNavTheme.longSelectDuration + const Duration(milliseconds: 100));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(find.byType(OnyxDialog), findsOneWidget);
      await tester.tap(find.text('Sélectionner'));
      await tester.pumpAndSettle();
      expect(find.text('1 titre sélectionné · 12,0 Go'), findsOneWidget);
    });

    testWidgets('la confirmation s’ouvre sur « Annuler », la case au-dessus',
        (tester) async {
      final (nav, api) = await pump(tester);
      await tester.tap(deleteOf('Alien'));
      await tester.pumpAndSettle();
      await TvNavHarness.settle(tester);
      expect(nav.focusedLabel, 'Annuler',
          reason: 'OK appuyé sans lire ne supprime rien');

      await nav.press(_up);
      expect(nav.focusedLabel, 'Arrêter le suivi (recommandé)');
      await nav.press(_down);
      await nav.back();
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
    });

    testWidgets('Retour ne quitte pas une suppression groupée en cours',
        (tester) async {
      final (nav, api) = await pump(tester, prepare: (api) => api.holds = {});
      await tester.tap(checkboxOf('Alien'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer (1)'));
      await tester.pump(const Duration(milliseconds: 300));

      await nav.back();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(StorageBulkSheet), findsOneWidget);
      expect(
        find.text('La suppression continue : interrompez-la pour fermer.'),
        findsOneWidget,
      );

      api.holds![1]!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Suppression terminée'), findsOneWidget);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.byType(StorageBulkSheet), findsNothing);
    });
  });
}
