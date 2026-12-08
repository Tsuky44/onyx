import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/services/notices/notice.dart';
import 'package:onyx/services/notices/notice_anchor.dart';
import 'package:onyx/services/notices/notice_history_store.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:onyx/widgets/global/notices/notice_layer.dart';

/// La bulle et la carte de la cloche, posées au-dessus des routes sans
/// bloquer la page, et absentes sous un lecteur (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
void main() {
  late ValueNotifier<bool> player;
  late NoticeCenter center;

  setUp(() {
    NoticeAnchor.reset();
    player = ValueNotifier<bool>(false);
    center = NoticeCenter(
      playerOpen: player,
      store: MemoryNoticeHistoryStore(),
    );
  });

  tearDown(() {
    center.dispose();
    player.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, {VoidCallback? onPageTap}) {
    return tester.pumpWidget(MaterialApp(
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          Positioned.fill(child: NoticeLayer(center: center)),
        ],
      ),
      home: Scaffold(
        body: Center(
          child: TextButton(
            onPressed: onPageTap ?? () {},
            child: const Text('page'),
          ),
        ),
      ),
    ));
  }

  testWidgets('la bulle laisse la page utilisable, puis s’en va d’elle-même',
      (tester) async {
    var taps = 0;
    await pumpApp(tester, onPageTap: () => taps++);

    center.confirm(const Notice(message: '22 épisodes marqués vus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('22 épisodes marqués vus'), findsOneWidget);

    await tester.tap(find.text('page'));
    expect(taps, 1, reason: 'aucun voile ne couvre la page');

    await tester.pumpAndSettle();
    expect(find.text('22 épisodes marqués vus'), findsNothing);
    expect(center.confirmation, isNull);
  });

  testWidgets('« Annuler » défait le geste et replie la bulle',
      (tester) async {
    await pumpApp(tester);
    var undone = false;
    center.confirm(Notice(
      message: '22 épisodes marqués vus',
      actionLabel: 'Annuler',
      onAction: () => undone = true,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Annuler'));
    expect(undone, isTrue);
    await tester.pumpAndSettle();
    expect(center.confirmation, isNull);
  });

  testWidgets('une annonce se lit sous la cloche, puis y entre',
      (tester) async {
    await pumpApp(tester);
    center.announce(const Notice(message: 'Dune est disponible'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Dune est disponible'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Dune est disponible'), findsNothing);
    expect(center.landings, 1);
    expect(center.history, hasLength(1));
  });

  testWidgets('rien ne se dessine tant qu’un lecteur est ouvert',
      (tester) async {
    await pumpApp(tester);
    player.value = true;
    await tester.pump();

    center.confirm(const Notice(message: '22 épisodes marqués vus'));
    center.announce(const Notice(message: 'Salon TV ne répond plus'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('22 épisodes marqués vus'), findsNothing);
    expect(find.text('Salon TV ne répond plus'), findsNothing);

    player.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('22 épisodes marqués vus'), findsOneWidget,
        reason: 'la réponse encore fraîche revient à la fermeture');
    expect(find.text('Salon TV ne répond plus'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
