import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_delete_dialog.dart';
import 'package:onyx/screens/settings/storage/storage_details_screen.dart';
import 'package:onyx/screens/settings/storage/storage_phone.dart';
import 'package:onyx/screens/settings/storage/storage_sort_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/notice_bench.dart';
import 'support/storage_bench.dart';
import 'support/storage_finders.dart';

// Le stockage sur un téléphone : toucher ouvre, l'appui long coche, et toucher
// coche ensuite.

const _phone = Size(390, 844);
const _small = Size(320, 700);
const _space =
    StorageSpace(totalBytes: 200 * storageGo, freeBytes: 50 * storageGo);

void main() {
  setUp(MediaDetailsCache.clear);
  setUp(NoticeBench.reset);

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, String title) async {
    await tester.ensureVisible(phoneRowOf(title));
    await tester.pumpAndSettle();
    await tester.longPress(phoneRowOf(title));
    await tester.pumpAndSettle();
  }

  testWidgets('montre les titres, leur poids et s’ils servent encore',
      (tester) async {
    await pumpStoragePage(tester,
        size: _phone, list: storageList(space: _space));
    expect(find.byType(StoragePhone), findsOneWidget);
    expect(phoneTitles(tester), ['Alien', 'Brazil', 'Chinatown']);
    expect(find.text('50,0 Go libres'), findsOneWidget);
    expect(find.text('Regardé hier'), findsOneWidget);
    expect(find.text('Jamais regardé'), findsOneWidget);
    expect(find.byType(StorageCheckMark), findsNothing,
        reason: 'aucune case tant que rien n’est coché');
  });

  testWidgets('toucher un titre ouvre sa fiche, le retour rond la quitte',
      (tester) async {
    await pumpStoragePage(tester, size: _phone);
    await tap(tester, phoneRowOf('Brazil'));
    expect(find.byType(StorageDetailsScreen), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Supprimer le film · 4,0 Go').hitTestable(),
        findsOneWidget);

    await tap(tester, find.byTooltip('Back'));
    expect(find.byType(StorageDetailsScreen), findsNothing);
    expect(phoneTitles(tester), hasLength(3));
  });

  testWidgets('supprimer de la fiche la referme et retire la ligne',
      (tester) async {
    final api = await pumpStoragePage(tester, size: _phone);
    await tap(tester, phoneRowOf('Brazil'));
    await tap(tester, find.text('Supprimer le film · 4,0 Go'));
    await tap(
        tester,
        find.descendant(
            of: find.byType(StorageDeleteDialog),
            matching: find.text('Supprimer')));
    expect(api.deletes, [(2, true)]);
    expect(find.byType(StorageDetailsScreen), findsNothing);
    expect(phoneTitles(tester), ['Alien', 'Chinatown']);
  });

  group('la sélection', () {
    testWidgets('commence d’un appui long, puis toucher coche', (tester) async {
      await pumpStoragePage(tester,
          size: _phone, list: storageList(space: _space));
      await hold(tester, 'Alien');
      expect(find.text('1 titre choisi'), findsOneWidget);
      expect(find.byType(StorageDetailsScreen), findsNothing);

      await tap(tester, phoneRowOf('Brazil'));
      expect(find.text('2 titres choisis'), findsOneWidget);
      expect(find.byType(StorageDetailsScreen), findsNothing);
      expect(
          find.descendant(
              of: find.byType(StoragePhoneSelection),
              matching: find.text('16,0 Go')),
          findsOneWidget);
      expect(find.text('66,0 Go libres après'), findsOneWidget);

      await tap(tester, find.text('Annuler'));
      expect(find.byType(StoragePhoneSelection), findsNothing);
      await tap(tester, phoneRowOf('Brazil'));
      expect(find.byType(StorageDetailsScreen), findsOneWidget);
    });

    testWidgets('Retour décoche avant de quitter la page', (tester) async {
      await pumpStoragePage(tester, size: _phone);
      await hold(tester, 'Alien');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(StoragePhoneSelection), findsNothing);
      expect(find.byType(StoragePhone), findsOneWidget);
    });

    testWidgets('cocher garde le texte de la recherche', (tester) async {
      await pumpStoragePage(tester, size: _phone);
      await tester.enterText(find.byType(TextField), 'ali');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(phoneTitles(tester), ['Alien']);
      await hold(tester, 'Alien');
      await tap(tester, find.text('Annuler'));
      expect(find.text('ali'), findsOneWidget);
      expect(phoneTitles(tester), ['Alien']);
    });

    testWidgets('se supprime du bouton sous le pouce', (tester) async {
      final api = await pumpStoragePage(tester, size: _phone);
      await hold(tester, 'Alien');
      await tap(tester, find.text('Supprimer'));
      await tap(
          tester,
          find.descendant(
              of: find.byType(StorageBulkSheet),
              matching: find.text('Supprimer (1)')));
      expect(api.deletes, [(1, true)]);
    });
  });

  testWidgets('« Trier et filtrer » trie derrière la feuille', (tester) async {
    await pumpStoragePage(tester, size: _phone);
    await tap(tester, find.byTooltip('Trier et filtrer'));
    final sheet = find.byType(StorageSortSheet);
    expect(sheet, findsOneWidget);
    await tap(tester,
        find.descendant(of: sheet, matching: find.text('Ajouté')).first);
    expect(
        find.descendant(of: sheet, matching: find.text('Ordre décroissant')),
        findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(phoneTitles(tester), ['Chinatown', 'Brazil', 'Alien']);
  });

  testWidgets('un tri tout fait garde ce qu’il annonce', (tester) async {
    await pumpStoragePage(tester, size: _phone);
    await tester.ensureVisible(presetOf('Jamais regardés'));
    await tester.pumpAndSettle();
    await tap(tester, presetOf('Jamais regardés'));
    expect(phoneTitles(tester), ['Chinatown']);
  });

  group('la mise en page', () {
    for (final (name, size, scale) in [
      ('320 px', _small, 1.0),
      ('320 px, texte x1,6', _small, 1.6),
      ('390 px', _phone, 1.0),
    ]) {
      testWidgets('tient sur $name, de la liste à la suppression',
          (tester) async {
        await pumpStoragePage(tester,
            size: size, textScale: scale, list: storageList(space: _space));
        expect(tester.takeException(), isNull);
        await hold(tester, 'Alien');
        expect(tester.takeException(), isNull, reason: 'avec la sélection');
        await tap(tester, find.text('Supprimer'));
        expect(find.byType(StorageBulkSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tap(tester, find.text('Supprimer (1)'));
        expect(find.text('1 média supprimé'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('la fiche tient sur $name', (tester) async {
        await pumpStoragePage(tester, size: size, textScale: scale);
        await tester.ensureVisible(phoneRowOf('Alien'));
        await tester.pumpAndSettle();
        await tap(tester, phoneRowOf('Alien'));
        expect(find.byType(StorageDetailsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('chaque commande a un nom', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpStoragePage(tester,
          size: _phone, list: storageList(space: _space));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await hold(tester, 'Alien');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
