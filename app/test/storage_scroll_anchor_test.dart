import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/storage/storage_scroll_anchor.dart';

// La ligne tenue ne bouge pas quand la largeur de la liste change, quoi qu'il
// arrive au-dessus d'elle et à la hauteur des lignes.

void main() {
  late ScrollController controller;

  setUp(() => controller = ScrollController());
  tearDown(() => controller.dispose());

  /// Une page de 600 px de haut : [header] px, une barre épinglée de [bar], puis
  /// [count] lignes de [extent], puis un pied de [footer].
  Future<void> pump(
    WidgetTester tester,
    double width, {
    required double header,
    required double extent,
    double bar = 0,
    double footer = 0,
    int count = 100,
    int? index = 30,
    bool open = true,
  }) =>
      tester.pumpWidget(MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 600,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: header)),
                PinnedHeaderSliver(child: SizedBox(height: bar)),
                StorageScrollAnchor(
                  count: count,
                  index: index,
                  open: open,
                  sliver: SliverFixedExtentList.builder(
                    itemExtent: extent,
                    itemCount: count,
                    itemBuilder: (context, i) => SizedBox(key: ValueKey(i)),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: footer)),
              ],
            ),
          ),
        ),
      ));

  double top(WidgetTester tester, int row) =>
      tester.getTopLeft(find.byKey(ValueKey(row))).dy;

  testWidgets('la ligne ouverte reste où elle est', (tester) async {
    await pump(tester, 800, header: 100, extent: 50);
    controller.jumpTo(1400);
    await tester.pump();
    expect(top(tester, 30), closeTo(200, 0.01));

    await pump(tester, 400, header: 160, extent: 70);
    expect(tester.takeException(), isNull);
    expect(top(tester, 30), closeTo(200, 0.01));
    expect(controller.offset, closeTo(2060, 0.01));

    await pump(tester, 800, header: 100, extent: 50);
    expect(top(tester, 30), closeTo(200, 0.01));
    expect(controller.offset, closeTo(1400, 0.01));
  });

  testWidgets('sans titre ouvert, c’est la première ligne en vue',
      (tester) async {
    await pump(tester, 800, header: 100, extent: 50, index: null, open: false);
    controller.jumpTo(1425);
    await tester.pump();
    expect(top(tester, 27), closeTo(25, 0.01));

    await pump(tester, 400, header: 160, extent: 70, index: null, open: false);
    expect(top(tester, 27), closeTo(25, 0.01));
  });

  testWidgets('la barre qui grandit ne recouvre pas la ligne ouverte',
      (tester) async {
    await pump(tester, 800, header: 100, bar: 60, extent: 50, index: 26);
    controller.jumpTo(1400);
    await tester.pump();
    expect(top(tester, 26), closeTo(60, 0.01), reason: 'juste sous la barre');

    await pump(tester, 400, header: 100, bar: 120, extent: 50, index: 26);
    expect(top(tester, 26), closeTo(120, 0.01));
  });

  // C'est la correction elle-même qui colle la barre.
  testWidgets('une barre qui se colle en route ne recouvre pas la ligne',
      (tester) async {
    await pump(tester, 800, header: 100, bar: 60, extent: 50, index: 0);
    controller.jumpTo(50);
    await tester.pump();
    expect(top(tester, 0), closeTo(110, 0.01));

    await pump(tester, 400, header: 100, bar: 160, extent: 50, index: 0);
    expect(tester.takeException(), isNull);
    expect(top(tester, 0), closeTo(160, 0.01));
  });

  testWidgets('en bas de liste, la ligne ouverte reste où elle est',
      (tester) async {
    await pump(tester, 800, header: 100, extent: 50, footer: 100, index: 98);
    controller.jumpTo(4600);
    await tester.pump();
    expect(top(tester, 98), closeTo(400, 0.01));

    await pump(tester, 400, header: 160, extent: 50, footer: 100, index: 98);
    expect(top(tester, 98), closeTo(400, 0.01));
    expect(controller.offset, closeTo(4660, 0.01));
  });

  testWidgets('une ligne déjà sous la barre y reste', (tester) async {
    await pump(tester, 800, header: 100, bar: 60, extent: 50, index: 25);
    controller.jumpTo(1400);
    await tester.pump();
    expect(top(tester, 25), closeTo(10, 0.01));

    await pump(tester, 400, header: 100, bar: 120, extent: 50, index: 25);
    expect(top(tester, 25), closeTo(10, 0.01));
  });

  testWidgets('tout en haut et fermé, redimensionner ne fait rien défiler',
      (tester) async {
    await pump(tester, 800, header: 100, extent: 50, open: false);
    await pump(tester, 400, header: 160, extent: 70, open: false);
    expect(controller.offset, 0);
  });

  testWidgets('une liste trop courte ne sort pas de la page', (tester) async {
    await pump(tester, 800, header: 100, extent: 50, count: 3, index: 1);
    await pump(tester, 400, header: 160, extent: 70, count: 3, index: 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(controller.offset, 0);
  });

  // Une correction n'y change pas les contraintes des lignes : la mise en page
  // tournerait en rond.
  testWidgets('des lignes loin sous l’écran ne corrigent rien', (tester) async {
    await pump(tester, 800, header: 5000, extent: 50);
    controller.jumpTo(10);
    await tester.pump();
    await pump(tester, 400, header: 6000, extent: 70);
    expect(tester.takeException(), isNull);
    expect(controller.offset, 10);
  });

  testWidgets('une autre liste ne se tient pas sur l’ancienne', (tester) async {
    await pump(tester, 800, header: 100, extent: 50);
    controller.jumpTo(1400);
    await tester.pump();
    await pump(tester, 400, header: 160, extent: 50, count: 90);
    expect(controller.offset, 1400);
  });
}
