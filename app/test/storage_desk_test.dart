import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_delete_dialog.dart';
import 'package:onyx/screens/settings/storage/storage_desk.dart';
import 'package:onyx/screens/settings/storage/storage_desk_list.dart';
import 'package:onyx/screens/settings/storage/storage_detail_fade.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_disk_bar.dart';
import 'package:onyx/screens/settings/storage/storage_list.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/notice_bench.dart';
import 'support/storage_bench.dart';
import 'support/storage_finders.dart';

// Le stockage sur un écran d'ordinateur : la fiche à gauche, la liste à droite,
// et rien d'autre qui défile.

const _desk = Size(1280, 900);
const _wide = Size(1600, 960);
const _space =
    StorageSpace(totalBytes: 200 * storageGo, freeBytes: 50 * storageGo);

void main() {
  setUp(MediaDetailsCache.clear);
  setUp(NoticeBench.reset);

  Finder inDialog(String text) => find.descendant(
      of: find.byType(StorageDeleteDialog), matching: find.text(text));

  Finder header(String label) => find.descendant(
      of: find.byType(StorageDeskHeader), matching: find.text(label));

  Finder segment(String name) => find.ancestor(
      of: find.textContaining('$name ·'),
      matching: find.byType(StorageKindSegment));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  group('les deux volets', () {
    testWidgets('s’ouvrent sur le titre le plus lourd', (tester) async {
      await pumpStoragePage(tester, size: _desk);
      expect(find.byType(StorageDesk), findsOneWidget);
      expect(find.byType(StorageListView), findsNothing);
      expect(deskTitles(tester), ['Alien', 'Brazil', 'Chinatown']);
      expect(shownDetail(tester), 'Alien');
    });

    testWidgets('finissent au même niveau, au ras de la marge', (tester) async {
      await pumpStoragePage(tester, size: _desk);
      final detail = tester.getRect(find.byType(StorageDetailFade));
      final list = tester.getRect(find.byType(StorageDeskList));
      expect(detail.bottom, list.bottom);
      expect(detail.top, list.top);
      expect(list.bottom, _desk.height - 20);
      expect(detail.right, lessThan(list.left));
    });

    testWidgets('toucher une ligne montre sa fiche sans rien déplacer',
        (tester) async {
      final api = await pumpStoragePage(tester, size: _desk);
      final before = tester.getRect(deskRowOf('Brazil'));
      final reads = api.detailReads;
      await openDeskRow(tester, 'Brazil');
      expect(shownDetail(tester), 'Brazil');
      expect(tester.getRect(deskRowOf('Brazil')), before);
      expect(api.detailReads, reads + 1,
          reason: 'celle qui s’efface n’est pas relue');

      await openDeskRow(tester, 'Brazil');
      expect(shownDetail(tester), 'Brazil',
          reason: 'la toucher encore ne la ferme pas');
      expect(api.detailReads, reads + 1);
    });

    testWidgets('revenir sur un titre en plein fondu ne casse rien',
        (tester) async {
      await pumpStoragePage(tester, size: _desk);
      for (final title in ['Brazil', 'Alien', 'Brazil', 'Alien']) {
        await tester.tap(find.descendant(
            of: deskRowOf(title), matching: find.text(title)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(shownDetail(tester), 'Alien');
    });

    testWidgets('l’en-tête et la fiche restent quand la liste défile',
        (tester) async {
      await pumpStoragePage(tester,
          size: _desk, list: storageList(items: storageFilms(200)));
      final top = tester.getRect(find.byType(StorageDeskHeader));
      await tester.drag(
          find.byType(StorageDeskList), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(deskTitles(tester), isNot(contains('Film 1')));
      expect(tester.getRect(find.byType(StorageDeskHeader)), top);
      expect(shownDetail(tester), 'Film 1');
      expect(deskTitles(tester).length, lessThan(60));
    });

    testWidgets('un autre tri ramène la liste à son début', (tester) async {
      await pumpStoragePage(tester,
          size: _desk, list: storageList(items: storageFilms(200)));
      await tester.drag(
          find.byType(StorageDeskList), const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tap(tester, header('Taille'));
      expect(deskTitles(tester).first, 'Film 200');
    });
  });

  group('le disque et les tris tout faits', () {
    testWidgets('les segments sont les onglets, la place libre n’en est pas un',
        (tester) async {
      await pumpStoragePage(tester,
          size: _desk, list: storageList(space: _space));
      expect(find.text('50,0 Go libres'), findsOneWidget);
      expect(find.text('sur 200 Go de disque'), findsOneWidget);
      expect(find.byType(StorageKindSegment), findsNWidgets(2));

      await tap(tester, segment('Séries'));
      expect(deskTitles(tester), ['Dark']);
      expect(shownDetail(tester), 'Dark');
      await tap(tester, segment('Films'));
      expect(shownDetail(tester), 'Alien');
    });

    testWidgets('un serveur qui ne mesure pas son disque n’invente rien',
        (tester) async {
      await pumpStoragePage(tester, size: _desk);
      expect(find.textContaining('libres'), findsNothing);
      await tap(tester, deskCheckboxOf('Alien'));
      expect(find.text('12,0 Go à libérer'), findsOneWidget);
      expect(find.textContaining('il restera'), findsNothing);
    });

    testWidgets('chaque tri dit son poids avant d’être ouvert', (tester) async {
      await pumpStoragePage(tester, size: _desk);
      for (final (name, size) in [
        ('Tout', '18,0 Go'),
        ('Jamais regardés', '2,0 Go'),
        ('Oubliés depuis 6 mois', '12,0 Go'),
      ]) {
        expect(
            find.descendant(of: presetOf(name), matching: find.text(size)),
            findsOneWidget,
            reason: name);
      }

      await tap(tester, presetOf('Jamais regardés'));
      expect(deskTitles(tester), ['Chinatown']);
      expect(shownDetail(tester), 'Chinatown');
      await tap(tester, presetOf('Tout'));
      expect(deskTitles(tester), hasLength(3));
    });

    testWidgets('« Vus par qui les a demandés » attend un serveur qui le sait',
        (tester) async {
      await pumpStoragePage(tester, size: _desk);
      expect(find.text('Vus par qui les a demandés'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pumpStoragePage(
        tester,
        size: _desk,
        list: storageList(items: const [
          StorageItem(
              id: 1,
              isShow: false,
              title: 'Alien',
              size: 12 * storageGo,
              seenByRequesters: true),
          StorageItem(
              id: 2,
              isShow: false,
              title: 'Brazil',
              size: 4 * storageGo,
              seenByRequesters: false),
        ]),
      );
      await tap(tester, presetOf('Vus par qui les a demandés'));
      expect(deskTitles(tester), ['Alien']);
    });

    testWidgets('sans résultat, le dit et propose de réinitialiser',
        (tester) async {
      await pumpStoragePage(
        tester,
        size: _desk,
        list: storageList(items: [
          StorageItem(
              id: 1,
              isShow: false,
              title: 'Alien',
              size: storageGo,
              lastPlayedAt: DateTime.now()),
        ]),
      );
      await tap(tester, presetOf('Jamais regardés'));
      expect(find.text('Aucun titre ne correspond à ces filtres.'),
          findsOneWidget);
      expect(find.byType(StorageDetailView), findsNothing);
      await tap(tester, find.text('Réinitialiser'));
      expect(deskTitles(tester), ['Alien']);
    });

    testWidgets('la flèche de la taille se retourne au premier appui',
        (tester) async {
      await pumpStoragePage(tester, size: _desk);
      await tap(tester, header('Taille'));
      expect(deskTitles(tester), ['Chinatown', 'Brazil', 'Alien']);
      await tap(tester, header('Taille'));
      expect(deskTitles(tester), ['Alien', 'Brazil', 'Chinatown']);
    });

    testWidgets('un écran large trie aussi par date d’ajout', (tester) async {
      await pumpStoragePage(tester, size: _wide);
      await tap(tester, header('Ajouté'));
      expect(deskTitles(tester), ['Chinatown', 'Brazil', 'Alien']);
    });
  });

  group('la fiche', () {
    testWidgets('situe le titre parmi les siens', (tester) async {
      await pumpStoragePage(tester, size: _desk);
      expect(find.text('2,0 fois un film moyen'), findsOneWidget);
      expect(find.text('Trait bleu : la moyenne'), findsOneWidget);
      expect(find.text('Personne ne l’a encore lancé.'), findsOneWidget);
    });

    testWidgets('ouvre le titre dans le catalogue', (tester) async {
      final opened = <int>[];
      final api = await pumpStoragePage(tester,
          size: _desk, openTitle: (_, item) => opened.add(item.id));
      await tap(tester, find.text('Ouvrir le film'));
      expect(opened, [1]);

      api.account = 'b';
      await tap(tester, find.text('Ouvrir le film'));
      expect(opened, [1],
          reason: 'chez l’autre serveur, ce numéro est un autre titre');
    });

    testWidgets('supprimer laisse la place au voisin', (tester) async {
      final api = await pumpStoragePage(tester, size: _desk);
      await openDeskRow(tester, 'Brazil');
      await tap(tester, find.text('Supprimer le film · 4,0 Go'));
      await tap(tester, inDialog('Supprimer'));
      expect(api.deletes, [(2, true)]);
      expect(deskTitles(tester), ['Alien', 'Chinatown']);
      expect(shownDetail(tester), 'Chinatown');
    });

    // La fiche s'en va avec la fenêtre : la suppression en cours, elle, ne
    // dépend pas d'elle.
    testWidgets('rétrécir la fenêtre n’interrompt pas une suppression',
        (tester) async {
      final api = await pumpStoragePage(tester,
          size: _desk, prepare: (api) => api.holds = {});
      await tap(tester, find.text('Supprimer le film · 12,0 Go'));
      await tester.tap(inDialog('Supprimer'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.deletes, [(1, true)]);

      tester.view.physicalSize = kStorageWindow;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(StorageDeleteDialog), findsOneWidget);

      api.holds![1]!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(api.deletes, [(1, true)]);
      expect(rowOf('Alien'), findsNothing);
      expect(rowOf('Brazil'), findsOneWidget);
    });
  });

  group('la sélection', () {
    testWidgets('dit ce qu’elle libère et la place qu’il y aura',
        (tester) async {
      await pumpStoragePage(tester,
          size: _desk, list: storageList(space: _space));
      await tap(tester, deskCheckboxOf('Alien'));
      await tap(tester, deskCheckboxOf('Brazil'));
      expect(find.text('16,0 Go à libérer'), findsOneWidget);
      expect(find.text('2 titres choisis · il restera 66,0 Go libres'),
          findsOneWidget);
      expect(shownDetail(tester), 'Alien', reason: 'cocher n’ouvre rien');

      await tap(tester, find.text('Tout décocher'));
      expect(find.byType(StorageDeskSelection), findsNothing);
    });

    testWidgets('se supprime d’un bloc, et la place libre suit',
        (tester) async {
      final api = await pumpStoragePage(tester,
          size: _desk, list: storageList(space: _space));
      await tap(
          tester,
          find.descendant(
              of: find.byType(StorageDeskHeader),
              matching: find.byType(StorageCheckbox)));
      await tap(
          tester,
          find.descendant(
              of: find.byType(StorageDeskSelection),
              matching: find.text('Supprimer')));
      await tap(
          tester,
          find.descendant(
              of: find.byType(StorageBulkSheet),
              matching: find.text('Supprimer (3)')));
      expect(api.deletes, [(1, true), (2, true), (3, true)]);
    });
  });

  group('la mise en page', () {
    for (final (name, size, scale) in [
      ('la plus petite fenêtre à deux volets', const Size(940, 480), 1.0),
      ('un ordinateur portable', _desk, 1.0),
      ('un grand écran', _wide, 1.0),
      ('un grand écran, texte x1,6', _wide, 1.6),
      ('un écran 21:9', const Size(3440, 1440), 1.0),
    ]) {
      testWidgets('tient sur $name', (tester) async {
        await pumpStoragePage(tester,
            size: size, textScale: scale, list: storageList(space: _space));
        expect(find.byType(StorageDesk), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tap(tester, deskCheckboxOf('Alien'));
        expect(tester.takeException(), isNull, reason: 'avec la sélection');
      });
    }

    testWidgets('chaque commande a un nom', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpStoragePage(tester,
          size: _wide, list: storageList(space: _space));
      await tap(tester, deskCheckboxOf('Alien'));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(find.bySemanticsLabel('Sélectionner Alien'), findsWidgets);
      expect(find.bySemanticsLabel('Trier par taille'), findsWidgets);
      handle.dispose();
    });
  });
}
