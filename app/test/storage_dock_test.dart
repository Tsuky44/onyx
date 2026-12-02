import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_delete_dialog.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_list.dart';
import 'package:onyx/screens/settings/storage/storage_row.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/storage_bench.dart';

// Le volet de droite : il glisse en poussant la liste, sans la reconstruire, la
// faire sauter, ni répondre pendant qu'il s'en va.

const _frame = Duration(milliseconds: 16);

void main() {
  setUp(MediaDetailsCache.clear);

  double listWidth(WidgetTester tester) =>
      tester.getSize(find.byType(StorageListView)).width;

  Future<void> tapRow(WidgetTester tester, String title) => tester.tap(
      find.descendant(of: rowOf(title), matching: find.text(title)));

  StorageList films(int count) => storageList(items: storageFilms(count));

  for (final size in [const Size(1280, 900), const Size(1440, 900)]) {
    testWidgets('s’ouvre et se ferme peu à peu à ${size.width.round()} px',
        (tester) async {
      await pumpStoragePage(tester, size: size, list: films(200));
      await tapRow(tester, 'Film 2');
      await tester.pump();

      final opening = <double>[listWidth(tester)];
      for (var i = 0; i < 20; i++) {
        await tester.pump(_frame);
        expect(tester.takeException(), isNull);
        expect(find.byType(StorageDetailView), findsOneWidget);
        opening.add(listWidth(tester));
      }
      await tester.pumpAndSettle();
      final docked = listWidth(tester);
      expect(docked, lessThan(size.width - 380));
      expect(opening.first, greaterThan(docked));
      expect(opening.toSet().length, greaterThan(5),
          reason: 'la liste se resserre en route, pas d’un coup');
      for (var i = 1; i < opening.length; i++) {
        expect(opening[i], lessThanOrEqualTo(opening[i - 1]));
      }

      await tester.tap(find.byTooltip('Fermer'));
      await tester.pump();
      final closing = <double>[listWidth(tester)];
      for (var i = 0; i < 20; i++) {
        await tester.pump(_frame);
        expect(tester.takeException(), isNull);
        closing.add(listWidth(tester));
      }
      await tester.pumpAndSettle();
      expect(find.byType(StorageDetailView), findsNothing);
      expect(listWidth(tester), size.width);
      expect(closing.toSet().length, greaterThan(5));
      for (var i = 1; i < closing.length; i++) {
        expect(closing[i], greaterThanOrEqualTo(closing[i - 1]));
      }
    });
  }

  testWidgets('la liste n’est pas reconstruite à chaque image', (tester) async {
    await pumpStoragePage(tester,
        size: const Size(2400, 1200), list: films(5000));
    await tapRow(tester, 'Film 2');
    await tester.pump();

    Map<int, StorageRow> rows() => {
          for (final row in tester.widgetList<StorageRow>(find.byType(StorageRow)))
            row.item.id: row,
        };
    final first = rows();
    for (var i = 0; i < 8; i++) {
      await tester.pump(_frame);
      final now = rows();
      expect(now.length, lessThan(80));
      for (final id in first.keys) {
        if (now[id] == null) continue;
        expect(identical(now[id], first[id]), isTrue,
            reason: 'la ligne $id a été refaite à l’image $i');
      }
    }
    await tester.pumpAndSettle();
  });

  for (final scrolled in [0.0, 1500.0]) {
    testWidgets(
        'la ligne ouverte ne bouge pas, défilée de ${scrolled.round()} px',
        (tester) async {
      await pumpStoragePage(tester,
          size: const Size(1000, 900), list: films(200));
      if (scrolled > 0) {
        await tester.drag(find.byType(CustomScrollView), Offset(0, -scrolled));
        await tester.pumpAndSettle();
      }
      // Une ligne entièrement visible, sous la barre épinglée.
      final title = shownTitles(tester).firstWhere((title) {
        final rect = tester.getRect(rowOf(title));
        return rect.top > 620 && rect.bottom < 890;
      });
      final y = tester.getTopLeft(rowOf(title)).dy;
      await tapRow(tester, title);
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(_frame);
        expect(tester.getTopLeft(rowOf(title)).dy, closeTo(y, 1),
            reason: 'ouverture, image $i');
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(rowOf(title)).dy, closeTo(y, 1));

      await tester.tap(find.byTooltip('Fermer'));
      await tester.pump();
      for (var i = 0; i < 16; i++) {
        await tester.pump(_frame);
        expect(tester.getTopLeft(rowOf(title)).dy, closeTo(y, 1),
            reason: 'fermeture, image $i');
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(rowOf(title)).dy, closeTo(y, 1));
    });
  }

  testWidgets('en se fermant, il garde son contenu et ne répond plus',
      (tester) async {
    final api = await pumpStoragePage(tester);
    await tapRow(tester, 'Alien');
    await tester.pumpAndSettle();
    final delete = tester.getCenter(find.text('Supprimer le film'));
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pump();
    await tester.pump(_frame);
    expect(find.byType(StorageDetailView), findsOneWidget);
    expect(find.text('Supprimer le film'), findsOneWidget);

    await tester.tapAt(delete);
    await tester.pumpAndSettle();
    expect(find.byType(StorageDeleteDialog), findsNothing);
    expect(api.deletes, isEmpty);
    expect(find.byType(StorageDetailView), findsNothing);
  });

  testWidgets('d’un titre à l’autre, un fondu sans rejouer l’ouverture',
      (tester) async {
    final api = await pumpStoragePage(tester);
    await tapRow(tester, 'Alien');
    await tester.pumpAndSettle();
    final docked = listWidth(tester);
    final reads = api.detailReads;

    await tapRow(tester, 'Brazil');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(StorageDetailView), findsNWidgets(2));
    expect(listWidth(tester), docked);

    await tester.pumpAndSettle();
    expect(listWidth(tester), docked);
    expect(tester.widget<StorageDetailView>(find.byType(StorageDetailView)).item.title,
        'Brazil');
    expect(api.detailReads, reads + 1,
        reason: 'celui qui s’efface n’est pas relu');
  });

  testWidgets('revenir sur un titre en plein fondu ne casse rien',
      (tester) async {
    await pumpStoragePage(tester);
    for (final title in ['Alien', 'Brazil', 'Alien', 'Brazil', 'Alien']) {
      await tapRow(tester, title);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(tester.widget<StorageDetailView>(find.byType(StorageDetailView)).item.title,
        'Alien');
  });

  testWidgets('rouvert pendant qu’il se ferme, il montre le nouveau titre',
      (tester) async {
    await pumpStoragePage(tester);
    await tapRow(tester, 'Alien');
    await tester.pumpAndSettle();
    final docked = listWidth(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pump();
    await tester.pump(_frame);
    await tapRow(tester, 'Brazil');
    await tester.pumpAndSettle();
    expect(listWidth(tester), docked);
    expect(tester.widget<StorageDetailView>(find.byType(StorageDetailView)).item.title,
        'Brazil');
  });

  testWidgets('sous « réduire les animations », tout est instantané',
      (tester) async {
    await pumpStoragePage(tester, reducedMotion: true);
    final full = listWidth(tester);
    await tapRow(tester, 'Alien');
    await tester.pump();
    final docked = listWidth(tester);
    expect(docked, lessThan(full));
    await tester.pump(const Duration(seconds: 1));
    expect(listWidth(tester), docked);

    await tapRow(tester, 'Brazil');
    await tester.pump();
    expect(find.byType(StorageDetailView), findsOneWidget);

    await tester.tap(find.byTooltip('Fermer'));
    await tester.pump();
    expect(find.byType(StorageDetailView), findsNothing);
    expect(listWidth(tester), full);
    await tester.pumpAndSettle();
  });

  testWidgets('une suppression lancée du volet va au bout, puis il se ferme',
      (tester) async {
    final api = await pumpStoragePage(tester, prepare: (api) => api.holds = {});
    await tapRow(tester, 'Alien');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer le film'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(StorageDeleteDialog), matching: find.text('Supprimer')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.deletes, [(1, true)]);

    api.holds![1]!.complete();
    await tester.pumpAndSettle();
    expect(api.deletes, [(1, true)]);
    expect(find.byType(StorageDetailView), findsNothing);
    expect(rowOf('Alien'), findsNothing);
  });

  // La fenêtre trop étroite referme le volet : la suppression en cours, elle,
  // ne dépend pas de lui.
  testWidgets('rétrécir la fenêtre n’interrompt pas une suppression',
      (tester) async {
    final api = await pumpStoragePage(tester, prepare: (api) => api.holds = {});
    await tapRow(tester, 'Alien');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer le film'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(StorageDeleteDialog), matching: find.text('Supprimer')));
    await tester.pump(const Duration(milliseconds: 300));

    tester.view.physicalSize = const Size(900, 900);
    for (var i = 0; i < 30; i++) {
      await tester.pump(_frame);
    }
    expect(find.byType(StorageDeleteDialog), findsOneWidget);

    api.holds![1]!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(api.deletes, [(1, true)]);
    expect(find.byType(StorageDetailView), findsNothing);
    expect(rowOf('Alien'), findsNothing);
  });
}
