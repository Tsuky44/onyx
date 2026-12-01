import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_button.dart';

/// The pill says how long is left before the intro skips itself, the way the
/// next-episode pill does — and says nothing when nothing is counting down.
void main() {
  Future<void> pumpButton(
    WidgetTester tester, {
    Duration? autoSkipIn,
    ValueChanged<bool>? onHoldChanged,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: OnyxSkipIntroButton(
            onPressed: () {},
            metrics: const OnyxChromeMetrics.wide(),
            autoSkipIn: autoSkipIn,
            onHoldChanged: onHoldChanged,
          ),
        ),
      ),
    );
  }

  Finder inPill(Type type) => find.descendant(
        of: find.byType(OnyxSkipIntroButton),
        matching: find.byType(type),
      );

  double fillWidth(WidgetTester tester) =>
      tester.getSize(inPill(ColoredBox)).width;

  testWidgets('fills from the left over the countdown', (tester) async {
    await pumpButton(tester, autoSkipIn: const Duration(seconds: 5));
    final full = tester.getSize(inPill(Material)).width;

    expect(fillWidth(tester), 0);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(fillWidth(tester), closeTo(full / 2, 2));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(fillWidth(tester), closeTo(full, 2));
  });

  testWidgets('no fill without a countdown', (tester) async {
    await pumpButton(tester);
    expect(find.byType(FractionallySizedBox), findsNothing);
  });

  testWidgets('a frozen countdown empties the pill', (tester) async {
    await pumpButton(tester, autoSkipIn: const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 2));

    await pumpButton(tester);
    expect(find.byType(FractionallySizedBox), findsNothing);
    // And nothing is left ticking behind it.
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
      'sous la souris le remplissage s’arrête ; elle s’en va, il repart du '
      'début', (tester) async {
    final holds = <bool>[];
    await pumpButton(
      tester,
      autoSkipIn: const Duration(seconds: 5),
      onHoldChanged: holds.add,
    );
    final full = tester.getSize(inPill(Material)).width;
    await tester.pump(const Duration(milliseconds: 2500));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(OnyxSkipIntroButton)));
    await tester.pump();
    final held = fillWidth(tester);
    expect(held, closeTo(full / 2, 4));
    await tester.pump(const Duration(seconds: 3));
    expect(fillWidth(tester), held, reason: 'en attente sous la souris');

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(fillWidth(tester), closeTo(0, 2));
    expect(holds, [true, false]);
  });
}
