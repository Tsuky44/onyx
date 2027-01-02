import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_delete_dialog.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_details_screen.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/screens/settings/storage/storage_toolbar.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/storage_bench.dart';

// Une suppression qui ne peut pas aboutir se dit avant l'appui, et une réponse
// qui n'est pas celle du serveur ne se lit jamais « La suppression a échoué ».

const _reason = 'MediaHub 0.9.1 ne sait pas retirer un titre. Mettez-le à jour.';

void main() {
  setUp(MediaDetailsCache.clear);

  Finder inDialog(Finder finder) =>
      find.descendant(of: find.byType(StorageDeleteDialog), matching: finder);

  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(StorageBulkSheet), matching: finder);

  /// Le bouton qui porte [label], dans [of].
  ButtonStyleButton button(WidgetTester tester, Finder of, String label) =>
      tester.widget<ButtonStyleButton>(find
          .ancestor(
            of: find.descendant(of: of, matching: find.text(label)),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first);

  Future<void> selectAll(WidgetTester tester) async {
    await tester.tap(find.descendant(
        of: find.byType(StorageListHeader),
        matching: find.byType(StorageCheckbox)));
    await tester.pumpAndSettle();
  }

  group('un MediaHub qui ne sait pas retirer un titre', () {
    testWidgets('se dit en haut de la page et grise chaque suppression',
        (tester) async {
      final api =
          await pumpStoragePage(tester, list: storageList(blocked: _reason));
      expect(find.widgetWithText(SettingsBanner, _reason), findsOneWidget);
      for (final title in shownTitles(tester)) {
        final icon = tester.widget<IconButton>(deleteOf(title));
        expect(icon.onPressed, isNull, reason: title);
        expect(icon.tooltip, contains(_reason), reason: title);
      }

      await tester.tap(deleteOf('Alien'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(StorageDeleteDialog), findsNothing);
      expect(find.byType(StorageDetailView), findsNothing,
          reason: 'une corbeille grisée n’est pas un autre bouton');
      expect(api.deletes, isEmpty);
    });

    testWidgets('grise la suppression d’une sélection', (tester) async {
      final api =
          await pumpStoragePage(tester, list: storageList(blocked: _reason));
      await selectAll(tester);
      final delete = button(tester, find.byType(StorageSelectionBar),
          'Supprimer la sélection');
      expect(delete.enabled, isFalse);
      expect(find.byType(StorageBulkSheet), findsNothing);
      expect(api.deletes, isEmpty);
    });

    testWidgets('grise la fiche, à côté de la liste et dans son écran',
        (tester) async {
      for (final (size, beside) in [
        (const Size(1280, 900), true),
        (const Size(800, 900), false),
      ]) {
        await pumpStoragePage(tester,
            size: size, list: storageList(blocked: _reason));
        if (!beside) {
          await revealRow(tester, 'Alien');
          await tester.tap(find.descendant(
              of: rowOf('Alien'), matching: find.text('Alien')));
          await tester.pumpAndSettle();
        }
        final view = find.byType(StorageDetailView);
        expect(view, findsOneWidget);
        expect(find.byType(StorageDetailsScreen),
            beside ? findsNothing : findsOneWidget);
        expect(
            find.descendant(
                of: view, matching: find.widgetWithText(SettingsBanner, _reason)),
            findsOneWidget);
        expect(button(tester, view, 'Supprimer le film · 12,0 Go').enabled,
            isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('ne bloque pas un titre qui ne passe pas par lui',
        (tester) async {
      final api = await pumpStoragePage(
        tester,
        list: storageList(blocked: _reason, items: const [
          StorageItem(id: 7, isShow: false, title: 'Vacances', size: storageGo),
        ]),
      );
      await tester.tap(deleteOf('Vacances'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog(find.text('Supprimer')));
      await tester.pumpAndSettle();
      expect(api.deletes, [(7, true)]);
    });

    testWidgets('mis à jour, débloque la page à l’actualisation',
        (tester) async {
      final api =
          await pumpStoragePage(tester, list: storageList(blocked: _reason));
      api.list = storageList();
      await tester.tap(find.byTooltip('Actualiser'));
      await tester.pumpAndSettle();
      expect(find.text(_reason), findsNothing);
      expect(tester.widget<IconButton>(deleteOf('Alien')).onPressed, isNotNull);
    });
  });

  group('une réponse qui n’est pas celle du serveur', () {
    testWidgets('dit son code au lieu de « La suppression a échoué »',
        (tester) async {
      final api = await pumpStoragePage(
        tester,
        prepare: (api) =>
            api.failures[1] = StorageFakeApi.answer(502, storageProxyPage),
      );
      await tester.tap(deleteOf('Alien'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog(find.text('Supprimer')));
      await tester.pumpAndSettle();

      expect(inDialog(find.text('La suppression a échoué.')), findsNothing);
      expect(inDialog(find.textContaining('a répondu 502')), findsOneWidget);
      expect(api.deletes, [(1, true)]);
      expect(api.reads, 2, reason: 'le titre est peut-être parti : on relit');
    });

    testWidgets('arrête une suppression groupée si le titre a pu partir',
        (tester) async {
      final api = await pumpStoragePage(
        tester,
        prepare: (api) =>
            api.failures[1] = StorageFakeApi.answer(504, storageProxyPage),
      );
      await selectAll(tester);
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('Supprimer (3)')));
      await tester.pumpAndSettle();

      expect(api.deletes, [(1, true)]);
      expect(inSheet(find.text('Suppression interrompue')), findsOneWidget);
      expect(inSheet(find.textContaining('a répondu 504')), findsOneWidget);
    });

    testWidgets('n’arrête rien si la demande n’est jamais arrivée',
        (tester) async {
      final api = await pumpStoragePage(
        tester,
        prepare: (api) =>
            api.failures[1] = StorageFakeApi.answer(403, storageProxyPage),
      );
      await selectAll(tester);
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('Supprimer (3)')));
      await tester.pumpAndSettle();

      expect(api.deletes, [(1, true), (2, true), (3, true)]);
      expect(inSheet(find.textContaining('code 403')), findsOneWidget);
    });
  });

  testWidgets('un serveur qui doute arrête une suppression groupée',
      (tester) async {
    final api = await pumpStoragePage(
      tester,
      prepare: (api) => api.failures[1] = StorageFakeApi.refusal(
          424, 'MediaHub n’a pas répondu à temps.',
          uncertain: true),
    );
    await selectAll(tester);
    await tester.tap(find.text('Supprimer la sélection'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text('Supprimer (3)')));
    await tester.pumpAndSettle();

    expect(api.deletes, [(1, true)]);
    expect(inSheet(find.text('MediaHub n’a pas répondu à temps.')),
        findsOneWidget);
  });
}
