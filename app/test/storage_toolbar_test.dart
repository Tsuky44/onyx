import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/storage/storage_dock.dart';
import 'package:onyx/screens/settings/storage/storage_filter_bar.dart';
import 'package:onyx/screens/settings/storage/storage_search.dart';
import 'package:onyx/screens/settings/storage/storage_toolbar_flow.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/storage_bench.dart';

// La ligne d'outils du stockage : les filtres, la recherche à leur droite,
// « Actualiser », et les résultats tout à droite.

T? _around<T extends Widget>() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<T>();

void main() {
  setUp(MediaDetailsCache.clear);

  group('la mise en page', () {
    const filters = [
      ValueKey('f1'),
      ValueKey('f2'),
      ValueKey('f3'),
      ValueKey('f4'),
    ];
    const search = ValueKey('search');
    const refresh = ValueKey('refresh');
    const results = ValueKey('results');

    Future<void> pump(
      WidgetTester tester,
      double width, {
      int count = 4,
      double scale = 1,
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1600, 1200);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: StorageToolbarFlow(
              scale: scale,
              filters: [
                for (final key in filters.take(count))
                  SizedBox(key: key, width: 120, height: 40),
              ],
              search: const SizedBox(key: search, height: 48),
              refresh: const SizedBox(key: refresh, width: 48, height: 48),
              results: const SizedBox(key: results, width: 130, height: 20),
            ),
          ),
        ),
      ));
    }

    Rect at(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));

    testWidgets('tient sur une ligne, la recherche bornée, les résultats au bout',
        (tester) async {
      await pump(tester, 1240);
      expect(at(tester, search), const Rect.fromLTWH(512, 0, 360, 48));
      expect(at(tester, refresh), const Rect.fromLTWH(880, 0, 48, 48));
      expect(at(tester, results), const Rect.fromLTWH(1110, 14, 130, 20));
      expect(at(tester, filters.last), const Rect.fromLTWH(384, 4, 120, 40));
    });

    testWidgets('donne à la recherche la place qui reste', (tester) async {
      await pump(tester, 1000);
      expect(at(tester, search), const Rect.fromLTWH(512, 0, 286, 48));
      expect(at(tester, refresh).left, 806);
      expect(at(tester, results).right, 1000);
    });

    testWidgets('se replie plutôt que de tronquer', (tester) async {
      await pump(tester, 900);
      expect(at(tester, filters.last).top, 0);
      expect(at(tester, search), const Rect.fromLTWH(0, 48, 360, 48));
      expect(at(tester, results).right, 900);

      await pump(tester, 420);
      expect(at(tester, filters.last), const Rect.fromLTWH(0, 48, 120, 40));
      expect(at(tester, search).width, 360);
      expect(at(tester, results).top, greaterThan(at(tester, search).bottom));
    });

    testWidgets('grandit avec le texte', (tester) async {
      await pump(tester, 1240, scale: 1.6);
      expect(at(tester, search).width, 526);
      await pump(tester, 1080, scale: 1.6);
      expect(at(tester, search).top, 48, reason: 'l’invite ne tiendrait plus');
    });

    testWidgets('sans les filtres, prend la largeur d’un téléphone',
        (tester) async {
      await pump(tester, 288, count: 0);
      expect(at(tester, search), const Rect.fromLTWH(0, 0, 232, 48));
      expect(at(tester, refresh).right, 288);
      expect(at(tester, results).top, 56);
    });

    testWidgets('rien ne déborde ni ne se recouvre, à aucune largeur',
        (tester) async {
      for (final count in [0, 4]) {
        for (var width = 240.0; width <= 1400; width += 37) {
          await pump(tester, width, count: count);
          final rects = [
            for (final key in filters.take(count)) at(tester, key),
            at(tester, search),
            at(tester, refresh),
            at(tester, results),
          ];
          for (var i = 0; i < rects.length; i++) {
            expect(rects[i].left, greaterThanOrEqualTo(0), reason: '$width');
            expect(rects[i].right, lessThanOrEqualTo(width + 0.01),
                reason: 'à $width px, l’élément $i déborde');
            for (var j = i + 1; j < rects.length; j++) {
              expect(rects[i].overlaps(rects[j]), isFalse,
                  reason: 'à $width px, $i recouvre $j');
            }
          }
        }
      }
    });
  });

  group('dans la page', () {
    testWidgets('la recherche est dans la ligne des filtres, pas au-dessus',
        (tester) async {
      await pumpStoragePage(tester, size: const Size(1440, 900));
      final flow = find.byType(StorageToolbarFlow);
      for (final child in [
        find.byType(StorageSearchField),
        find.byType(StorageRefreshButton),
        find.byType(StorageResultsLine),
        find.widgetWithText(StorageFilterChip, 'Taille'),
      ]) {
        expect(find.descendant(of: flow, matching: child), findsOneWidget);
      }
    });

    testWidgets('l’ordre du clavier suit celui de la ligne', (tester) async {
      await pumpStoragePage(tester, size: const Size(1440, 900));
      FocusManager.instance.rootScope.traversalDescendants
          .firstWhere((node) =>
              node.context
                  ?.findAncestorWidgetOfExactType<StorageFilterChip>()
                  ?.name ==
              'Taille')
          .requestFocus();
      await tester.pump();

      FocusManager.instance.primaryFocus!.nextFocus();
      await tester.pump();
      expect(_around<StorageSearchField>(), isNotNull);

      FocusManager.instance.primaryFocus!.nextFocus();
      await tester.pump();
      expect(_around<StorageRefreshButton>(), isNotNull);
    });

    testWidgets('reste épinglée quand la liste défile', (tester) async {
      await pumpStoragePage(tester,
          list: storageList(items: storageFilms(200)));
      await tester.drag(
          find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(tester.getRect(find.byType(StorageSearchField)).top,
          lessThan(160));
    });

    testWidgets('défile avec la page sur un écran trop bas', (tester) async {
      await pumpStoragePage(tester,
          size: const Size(800, 420),
          list: storageList(items: storageFilms(200)));
      await tester.drag(
          find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsNothing);
    });

    // D'une forme de barre à l'autre, puces empilées ou défilantes.
    testWidgets('le champ reste le même quand la fenêtre rétrécit',
        (tester) async {
      await pumpStoragePage(tester, size: const Size(800, 900));
      final field = tester.state(find.byType(EditableText));
      tester.view.physicalSize = const Size(600, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.state(find.byType(EditableText)), same(field));
    });

    testWidgets('le champ reste le même quand le volet s’ouvre',
        (tester) async {
      await pumpStoragePage(tester, size: const Size(1000, 900));
      final field = tester.state(find.byType(EditableText));
      await tester.tap(
          find.descendant(of: rowOf('Alien'), matching: find.text('Alien')));
      await tester.pumpAndSettle();
      expect(find.byType(StorageDockContent), findsOneWidget);
      expect(tester.state(find.byType(EditableText)), same(field));
      expect(tester.takeException(), isNull);
    });
  });
}
