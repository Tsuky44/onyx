import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_row.dart';
import 'package:onyx/services/media_details_cache.dart';

import 'support/storage_bench.dart';

// Une ligne de la liste n'a qu'un fond, arrondi, qui la couvre d'un bord à
// l'autre et ne dit qu'un état à la fois.

void main() {
  setUp(MediaDetailsCache.clear);

  Finder surfaceOf(String title) => find.descendant(
      of: rowOf(title), matching: find.byType(StorageRowSurface));

  StorageRowSurface surface(WidgetTester tester, String title) =>
      tester.widget<StorageRowSurface>(surfaceOf(title));

  Future<TestGesture> mouse(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    return gesture;
  }

  /// Les fonds peints sur plus d'une case de large, dans la ligne.
  int backgrounds(WidgetTester tester, String title) {
    final row = tester.getRect(rowOf(title));
    var count = 0;
    for (final element in find
        .descendant(of: rowOf(title), matching: find.byType(DecoratedBox))
        .evaluate()) {
      final decoration = (element.widget as DecoratedBox).decoration;
      if (decoration is! BoxDecoration) continue;
      final color = decoration.color;
      if (color == null || color.a == 0) continue;
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      // L'infobulle de la corbeille est dans l'arbre de la ligne, peinte
      // ailleurs.
      if (rect.top < row.top - 0.1 || rect.bottom > row.bottom + 0.1) continue;
      if (rect.width > 120) count++;
    }
    return count;
  }

  testWidgets('le fond couvre la ligne, case et corbeille comprises, arrondi',
      (tester) async {
    await pumpStoragePage(tester);
    final row = tester.getRect(rowOf('Alien'));
    final rect = tester.getRect(surfaceOf('Alien'));
    expect(surfaceOf('Alien'), findsOneWidget);
    expect(rect.left, row.left);
    expect(rect.right, row.right);
    expect(rect.top, greaterThan(row.top));
    expect(rect.bottom, lessThan(row.bottom - 1),
        reason: 'le trait de séparation reste hors du fond');
    expect(rect.contains(tester.getCenter(checkboxOf('Alien'))), isTrue);
    expect(rect.contains(tester.getCenter(deleteOf('Alien'))), isTrue);

    final box = tester.widget<AnimatedContainer>(find
        .descendant(
            of: surfaceOf('Alien'), matching: find.byType(AnimatedContainer))
        .first);
    expect((box.decoration! as BoxDecoration).borderRadius,
        BorderRadius.circular(StorageRowSurface.radius));
  });

  testWidgets('le survol se lit sur toute la ligne, d’un seul fond',
      (tester) async {
    await pumpStoragePage(tester);
    expect(backgrounds(tester, 'Alien'), 0, reason: 'au repos, rien');

    final gesture = await mouse(tester);
    for (final target in [
      find.descendant(of: rowOf('Alien'), matching: find.text('Alien')),
      checkboxOf('Alien'),
      deleteOf('Alien'),
    ]) {
      await gesture.moveTo(tester.getCenter(target));
      await tester.pumpAndSettle();
      expect(surface(tester, 'Alien').hovered, isTrue);
      expect(surface(tester, 'Brazil').hovered, isFalse);
      expect(backgrounds(tester, 'Alien'), 1);
    }

    await gesture.moveTo(tester.getCenter(rowOf('Brazil')));
    await tester.pumpAndSettle();
    expect(surface(tester, 'Alien').hovered, isFalse);
    expect(backgrounds(tester, 'Alien'), 0);
  });

  testWidgets('cochée ou ouverte, le survol n’ajoute pas de second fond',
      (tester) async {
    await pumpStoragePage(tester);
    final gesture = await mouse(tester);

    await tester.tap(checkboxOf('Alien'));
    await tester.pumpAndSettle();
    await gesture.moveTo(tester.getCenter(rowOf('Alien')));
    await tester.pumpAndSettle();
    expect(surface(tester, 'Alien').selected, isTrue);
    expect(surface(tester, 'Alien').hovered, isTrue);
    expect(backgrounds(tester, 'Alien'), 1);

    await tester.tap(
        find.descendant(of: rowOf('Brazil'), matching: find.text('Brazil')));
    await tester.pumpAndSettle();
    await gesture.moveTo(tester.getCenter(rowOf('Brazil')));
    await tester.pumpAndSettle();
    expect(surface(tester, 'Brazil').open, isTrue);
    expect(backgrounds(tester, 'Brazil'), 1);
  });

  test('chaque état a sa teinte, et le survol n’en change aucune autre', () {
    Color color({bool selected = false, bool open = false, bool hovered = false}) =>
        StorageRowSurface(
          selected: selected,
          open: open,
          hovered: hovered,
          child: const SizedBox(),
        ).color;

    expect(color().a, 0, reason: 'au repos, on voit la page');
    expect(
      {
        color(),
        color(hovered: true),
        color(open: true),
        color(selected: true),
        color(selected: true, open: true),
      },
      hasLength(5),
    );
    for (final selected in [false, true]) {
      for (final open in [false, true]) {
        if (!selected && !open) continue;
        expect(color(selected: selected, open: open, hovered: true),
            color(selected: selected, open: open));
      }
    }
  });

  for (final (name, size) in [
    ('un tableau', const Size(1280, 900)),
    ('un téléphone', const Size(390, 844)),
  ]) {
    testWidgets('aucun état ne déplace rien dans la ligne, sur $name',
        (tester) async {
      await pumpStoragePage(tester, size: size);
      await revealRow(tester, 'Alien');
      List<Rect> inside() {
        final origin = tester.getTopLeft(rowOf('Alien'));
        return [
          for (final part in [
            rowOf('Alien'),
            surfaceOf('Alien'),
            checkboxOf('Alien'),
            deleteOf('Alien'),
            find.descendant(of: rowOf('Alien'), matching: find.text('Alien')),
          ])
            tester.getRect(part).shift(-origin),
        ];
      }

      final rest = inside();
      void same(String state) {
        final now = inside();
        for (var i = 0; i < rest.length; i++) {
          expect(now[i], rectMoreOrLessEquals(rest[i], epsilon: 0.01),
              reason: '$state, élément $i');
        }
      }

      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(rowOf('Alien')));
      await tester.pumpAndSettle();
      same('survolée');

      await tester.tap(checkboxOf('Alien'));
      await tester.pumpAndSettle();
      same('cochée');
    });
  }

  testWidgets('l’air entre deux fonds n’est pas un trou : il ouvre la ligne',
      (tester) async {
    await pumpStoragePage(tester);
    final row = tester.getRect(rowOf('Alien'));
    await tester.tapAt(Offset(row.center.dx, row.top + 0.5));
    await tester.pumpAndSettle();
    expect(find.byType(StorageDetailView), findsOneWidget);
    expect(tester.widget<StorageRow>(rowOf('Alien')).open, isTrue);
  });

  testWidgets('à côté de la case il coche, à côté de la corbeille rien',
      (tester) async {
    final api = await pumpStoragePage(tester);
    final row = tester.getRect(rowOf('Alien'));
    await tester.tapAt(Offset(row.left + 10, row.top + 0.5));
    await tester.pumpAndSettle();
    expect(tester.widget<StorageRow>(rowOf('Alien')).selected, isTrue);

    final moved = tester.getRect(rowOf('Alien'));
    await tester.tapAt(Offset(moved.right - 10, moved.top + 0.5));
    await tester.pumpAndSettle();
    expect(find.byType(StorageDetailView), findsNothing);
    expect(find.text('Supprimer Alien ?'), findsNothing);
    expect(api.deletes, isEmpty);
  });

  testWidgets('la case et la corbeille gardent leurs appuis', (tester) async {
    final api = await pumpStoragePage(tester);
    await tester.tap(checkboxOf('Alien'));
    await tester.pumpAndSettle();
    expect(tester.widget<StorageRow>(rowOf('Alien')).selected, isTrue);
    expect(find.byType(StorageDetailView), findsNothing);

    await tester.tap(deleteOf('Brazil'));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer Brazil ?'), findsOneWidget);
    expect(find.byType(StorageDetailView), findsNothing);
    expect(api.deletes, isEmpty);
  });
}
