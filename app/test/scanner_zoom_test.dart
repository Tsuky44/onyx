import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/widgets/scanner_zoom.dart';
import 'package:onyx/widgets/global/app_slider.dart';

/// Le zoom du lecteur de code QR : un code affiché sur le téléviseur se lit
/// depuis le canapé.
void main() {
  group('le pincement', () {
    test('écarter les doigts rapproche, les resserrer ramène au départ', () {
      for (final android in [true, false]) {
        final close = pinchedZoom(0, 2, android: android);
        expect(close, greaterThan(0));
        expect(pinchedZoom(close, 0.5, android: android), closeTo(0, 1e-9));
        expect(pinchedZoom(0.4, 1, android: android), closeTo(0.4, 1e-9),
            reason: 'des doigts immobiles ne bougent rien');
      }
    });

    test('sur iOS, le double du grossissement', () {
      // 1x -> 2x, sur une course de 1x à 5x.
      expect(pinchedZoom(0, 2, android: false), closeTo(0.25, 1e-9));
    });

    test('reste entre les butées', () {
      for (final android in [true, false]) {
        expect(pinchedZoom(0.2, 0.1, android: android), 0);
        expect(pinchedZoom(0.9, 50, android: android), 1);
        expect(pinchedZoom(0.3, 0, android: android), 0.3);
      }
    });
  });

  /// La caméra, réduite à son cran : elle l'applique, puis prévient.
  Future<List<double>> pump(WidgetTester tester, {required double? zoom}) async {
    final camera = ValueNotifier<double?>(zoom);
    addTearDown(camera.dispose);
    final asked = <double>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScannerZoom(
          camera: camera,
          zoom: () => camera.value,
          android: false,
          onZoom: (asking) {
            asked.add(asking);
            camera.value = asking;
          },
          preview: const ColoredBox(key: ValueKey('image'), color: Colors.black),
        ),
      ),
    ));
    return asked;
  }

  testWidgets('deux doigts sur l’image la grossissent, un seul non',
      (tester) async {
    final asked = await pump(tester, zoom: 0);
    final center = tester.getCenter(find.byKey(const ValueKey('image')));

    await tester.dragFrom(center, const Offset(0, 80));
    expect(asked, isEmpty);

    final left = await tester.startGesture(center - const Offset(40, 0));
    final right = await tester.startGesture(center + const Offset(40, 0),
        pointer: 7);
    await left.moveBy(const Offset(-60, 0));
    await right.moveBy(const Offset(60, 0));
    await left.up();
    await right.up();
    expect(asked, isNotEmpty);
    expect(asked.last, greaterThan(0));
  });

  testWidgets('les boutons avancent d’un cran et s’arrêtent aux butées',
      (tester) async {
    final asked = await pump(tester, zoom: 0);
    Future<void> tap(String button) async {
      await tester.tap(find.byTooltip(button));
      await tester.pump();
    }

    await tap('Dézoomer');
    expect(asked, isEmpty, reason: 'rien en dessous de zéro');
    await tap('Zoomer');
    await tap('Zoomer');
    await tap('Dézoomer');
    expect(asked, [0.125, 0.25, 0.125]);
    expect(tester.widget<AppSlider>(find.byType(AppSlider)).value, 0.125,
        reason: 'le curseur suit la caméra');
  });

  testWidgets('sans caméra, le curseur ne se montre pas', (tester) async {
    final asked = await pump(tester, zoom: null);
    final controls = tester.widget<Visibility>(find
        .ancestor(of: find.byType(AppSlider, skipOffstage: false),
            matching: find.byType(Visibility, skipOffstage: false))
        .first);
    expect(controls.visible, isFalse);
    await tester.tapAt(tester.getCenter(find.byType(ScannerZoom)));
    expect(asked, isEmpty);
  });
}
