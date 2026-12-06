import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/widgets/global/live_refresh.dart';

/// Une demande en route avance chez le compagnon sans prévenir l'app : l'écran
/// qui la montre se relit à pas régulier, tant qu'il y a à suivre.
void main() {
  Widget host({required bool active, required Future<void> Function() read}) =>
      MaterialApp(
        home: LiveRefresh(
          active: active,
          interval: const Duration(seconds: 5),
          onRefresh: read,
          child: const SizedBox(),
        ),
      );

  testWidgets('relit à chaque pas tant qu’il y a à suivre, et s’arrête sinon',
      (tester) async {
    var reads = 0;
    Future<void> read() async => reads++;

    await tester.pumpWidget(host(active: true, read: read));
    // L'écran vient de charger : rien à relire à l'ouverture.
    expect(reads, 0);
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 2);

    // Plus rien en route : la minuterie s'arrête.
    await tester.pumpWidget(host(active: false, read: read));
    await tester.pump(const Duration(seconds: 15));
    expect(reads, 2);

    // Une demande repart : elle reprend.
    await tester.pumpWidget(host(active: true, read: read));
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 3);
  });

  testWidgets('une relecture ratée ne casse rien, la suivante repart',
      (tester) async {
    var reads = 0;
    Future<void> read() async {
      reads++;
      if (reads == 1) throw StateError('panne');
    }

    await tester.pumpWidget(host(active: true, read: read));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 2);
    expect(tester.takeException(), isNull);
  });

  // Une liste où rien n'est en route a pu changer pendant qu'on regardait un
  // autre onglet : avec onReturn, le retour la relit quand même.
  testWidgets('avec onReturn, le retour sur l’écran relit même sans rien à suivre',
      (tester) async {
    var reads = 0;
    Future<void> read() async => reads++;
    Widget host({required bool shown, required bool onReturn}) => MaterialApp(
          home: TickerMode(
            enabled: shown,
            child: LiveRefresh(
              active: false,
              onReturn: onReturn,
              onRefresh: read,
              child: const SizedBox(),
            ),
          ),
        );

    await tester.pumpWidget(host(shown: true, onReturn: true));
    expect(reads, 0, reason: 'la première apparition vient de charger');
    await tester.pumpWidget(host(shown: false, onReturn: true));
    await tester.pumpWidget(host(shown: true, onReturn: true));
    await tester.pump();
    expect(reads, 1);

    // Sans lui, une liste au repos ne se relit pas.
    await tester.pumpWidget(host(shown: false, onReturn: false));
    await tester.pumpWidget(host(shown: true, onReturn: false));
    await tester.pump();
    expect(reads, 1);
  });
}
