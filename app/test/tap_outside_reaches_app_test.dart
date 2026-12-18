import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/desktop_window.dart';
import 'package:onyx/widgets/global/background_motion_gate.dart';

/// Les enveloppes posées autour de toute l'app laissent passer les clics
/// jusqu'à la surface des régions de toucher, qui est au-dessus d'elles.
///
/// Un `MouseRegion(opaque: false)` répond « pas touché » à ses parents pour
/// tout clic : posé autour de l'app, il cachait chaque clic à cette surface.
/// Sous Windows, un champ ne perdait alors jamais le focus en cliquant
/// ailleurs (constaté sur la barre de recherche de l'en-tête, qui restait
/// ouverte au centre, 2026-12-18).
void main() {
  for (final (name, wrap) in <(String, Widget Function(Widget))>[
    (
      'BackgroundMotionGate',
      (child) => BackgroundMotionGate(
            desktop: true,
            child: child,
          )
    ),
    ('CaptionBarPeek', (child) => CaptionBarPeek(child: child)),
  ]) {
    testWidgets('sous $name, un clic ailleurs retire le focus d’un champ',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => wrap(child!),
        home: Scaffold(
          body: Column(
            children: [
              TextField(focusNode: focus),
              const SizedBox(height: 200, child: Text('Ailleurs')),
            ],
          ),
        ),
      ));

      await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(focus.hasFocus, isTrue);

      await tester.tap(find.text('Ailleurs'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
