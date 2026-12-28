import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:onyx/screens/player/pinch_zoom_fit.dart';
import 'package:onyx/screens/player/trackpad_pinch.dart';
import 'package:onyx/screens/player/video_display_mode.dart';
import 'package:onyx/screens/player/widgets/player_tap_zones.dart';

PointerScaleEvent _factor(double scale, int ms) => PointerScaleEvent(
      scale: scale,
      timeStamp: Duration(milliseconds: ms),
      position: const Offset(400, 300),
    );

/// Les zones de l'image telles qu'un ordinateur les pose : sans suivi des
/// doigts, et le double-clic en plein écran.
Future<({List<PinchZoom> pinches, List<String> clicks})> _pumpZones(
  WidgetTester tester,
) async {
  final pinches = <PinchZoom>[];
  final clicks = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      home: PlayerTapZones(
        pinch: null,
        onPinchZoom: pinches.add,
        doubleTapTogglesFullscreen: true,
        onDoubleTapFullscreen: () => clicks.add('plein écran'),
        onDoubleTapSeek: (_) => clicks.add('saut'),
        onSideTap: (_) => clicks.add('côté'),
        onCenterTap: () => clicks.add('centre'),
        onWindowDrag: (_) => clicks.add('fenêtre'),
      ),
    ),
  );
  return (pinches: pinches, clicks: clicks);
}

void main() {
  test('sur un pavé tactile, un seul geste remplit l’écran ou le rend', () {
    expect(PinchZoom.spread.furthest, VideoDisplayMode.fill);
    expect(PinchZoom.squeeze.furthest, VideoDisplayMode.original);
  });

  group('un geste de l’application', () {
    test('décide une fois, même si les doigts reviennent', () {
      final pinch = TrackpadPinch()..start();
      expect(pinch.update(1.05), isNull);
      expect(pinch.update(1.2), PinchZoom.spread);
      expect(pinch.update(0.7), isNull);

      pinch.start();
      expect(pinch.update(0.8), PinchZoom.squeeze);
    });
  });

  group('une rafale du navigateur', () {
    test('cumule les petits facteurs et décide une fois', () {
      final pinch = TrackpadPinch();
      final decided = [
        for (var i = 0; i < 20; i++) pinch.signal(_factor(1.03, i * 16)),
      ].nonNulls;
      expect(decided, [PinchZoom.spread]);
    });

    test('un silence ouvre un nouveau geste', () {
      final pinch = TrackpadPinch();
      expect(pinch.signal(_factor(1.3, 0)), PinchZoom.spread);
      expect(pinch.signal(_factor(0.5, 100)), isNull);
      expect(pinch.signal(_factor(0.8, 1000)), PinchZoom.squeeze);
    });
  });

  group('sur l’image d’un ordinateur', () {
    testWidgets('le pincement arrive, sans clic ni fenêtre déplacée',
        (tester) async {
      final seen = await _pumpZones(tester);
      final center = tester.getCenter(find.byType(PlayerTapZones));
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.trackpad);

      await gesture.panZoomStart(center);
      await gesture.panZoomUpdate(center, scale: 1.1);
      await gesture.panZoomUpdate(center, scale: 1.3);
      await gesture.panZoomUpdate(center, scale: 1.8);
      await gesture.panZoomEnd();
      expect(seen.pinches, [PinchZoom.spread]);

      await gesture.panZoomStart(center);
      await gesture.panZoomUpdate(center, scale: 0.7);
      await gesture.panZoomEnd();
      expect(seen.pinches, [PinchZoom.spread, PinchZoom.squeeze]);
      expect(seen.clicks, isEmpty);
    });

    testWidgets('un défilement à deux doigts ne change pas le cadrage',
        (tester) async {
      final seen = await _pumpZones(tester);
      final center = tester.getCenter(find.byType(PlayerTapZones));
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.trackpad);

      await gesture.panZoomStart(center);
      await gesture.panZoomUpdate(center, pan: const Offset(0, 300));
      await gesture.panZoomEnd();
      expect(seen.pinches, isEmpty);
    });

    testWidgets('le pincement d’un navigateur arrive aussi', (tester) async {
      final seen = await _pumpZones(tester);
      await tester.sendEventToBinding(_factor(1.3, 0));
      expect(seen.pinches, [PinchZoom.spread]);
    });
  });
}
