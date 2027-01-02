import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/settings/storage/storage_desk_row.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_phone_row.dart';
import 'package:onyx/screens/settings/storage/storage_preset_bar.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';

/// De quoi désigner ce que montrent l'écran d'ordinateur et le téléphone.

/// Les titres des lignes, de haut en bas.
List<String> deskTitles(WidgetTester tester) => [
      for (final row
          in tester.widgetList<StorageDeskRow>(find.byType(StorageDeskRow)))
        row.item.title,
    ];

List<String> phoneTitles(WidgetTester tester) => [
      for (final row
          in tester.widgetList<StoragePhoneRow>(find.byType(StoragePhoneRow)))
        row.item.title,
    ];

Finder deskRowOf(String title) => find.byWidgetPredicate(
    (widget) => widget is StorageDeskRow && widget.item.title == title);

Finder phoneRowOf(String title) => find.byWidgetPredicate(
    (widget) => widget is StoragePhoneRow && widget.item.title == title);

Finder deskCheckboxOf(String title) => find.descendant(
    of: deskRowOf(title), matching: find.byType(StorageCheckbox));

/// Ouvre la fiche de [title], à côté de la liste.
Future<void> openDeskRow(WidgetTester tester, String title) async {
  await tester.tap(
      find.descendant(of: deskRowOf(title), matching: find.text(title)));
  await tester.pumpAndSettle();
}

/// Le titre dont la fiche est à l'écran.
String shownDetail(WidgetTester tester) => tester
    .widget<StorageDetailView>(find.byType(StorageDetailView))
    .item
    .title;

/// La puce du tri tout fait [name].
Finder presetOf(String name) => find.ancestor(
    of: find.text(name), matching: find.byType(StoragePresetChip));
