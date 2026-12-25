import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/services/notices/notice.dart';
import 'package:onyx/services/notices/notice_history_store.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:onyx/theme/app_theme.dart';
import 'package:onyx/widgets/global/notices/notice_bubble.dart';
import 'package:onyx/widgets/global/notices/notice_floor.dart';
import 'package:onyx/widgets/global/notices/notice_layer.dart';

/// La bulle et la carte de la cloche, posées au-dessus des routes sans
/// bloquer la page, et absentes sous un lecteur (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
void main() {
  late ValueNotifier<bool> player;
  late NoticeCenter center;

  // La vraie police : celle des tests a des lettres toutes de même largeur, et
  // cacherait une bulle mesurée dans une autre police que celle affichée.
  setUpAll(() => (FontLoader(AppTheme.fontFamily)
        ..addFont(rootBundle.load('assets/fonts/Manrope-700.ttf')))
      .load());

  setUp(() {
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

  // La place fixe (ADR 2026-12-25-fytroz-les-reponses-ont-une-place-fixe).

  Finder capsule() => find
      .descendant(
        of: find.byType(NoticeBubble),
        matching: find.byType(DecoratedBox),
      )
      .first;

  Future<Rect> say(WidgetTester tester, String message,
      {String? action}) async {
    center.confirm(Notice(
      message: message,
      actionLabel: action,
      onAction: action == null ? null : () {},
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    return tester.getRect(capsule());
  }

  void useScreen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  for (final (name, size) in [
    ('téléphone', const Size(390, 844)),
    ('ordinateur', const Size(1300, 900)),
  ]) {
    testWidgets('sur $name, la bulle est en bas au centre où qu’on ait touché',
        (tester) async {
      useScreen(tester, size);
      await pumpApp(tester);
      await tester.tapAt(const Offset(20, 40));
      final first = await say(tester, 'Ajouté à Ma liste');
      await tester.tapAt(Offset(size.width - 20, size.height / 2));
      final second = await say(tester, 'Ajouté à Ma liste');

      expect(second, first);
      expect(first.center.dx, closeTo(size.width / 2, 0.5));
      expect(first.bottom, greaterThan(size.height * 0.85));
      expect(first.bottom, lessThan(size.height));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('la bulle passe au-dessus d’une barre du bas et du clavier',
      (tester) async {
    useScreen(tester, const Size(390, 844));
    await tester.pumpWidget(MaterialApp(
      home: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned(
            left: 16,
            right: 16,
            bottom: 72,
            height: 60,
            child: NoticeFloor(child: ColoredBox(color: Colors.white)),
          ),
          Positioned.fill(child: NoticeLayer(center: center)),
        ],
      ),
    ));
    final above = await say(tester, 'Ajouté à Ma liste');
    expect(above.bottom, 844 - 72 - 60 - NoticeFloor.gap);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(tester.getRect(capsule()).bottom, lessThan(844 - 300));
    await tester.pumpAndSettle();
  });

  testWidgets('un message ne se coupe pas : la largeur suit la police affichée',
      (tester) async {
    useScreen(tester, const Size(390, 844));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          child!,
          Positioned.fill(child: NoticeLayer(center: center)),
        ],
      ),
      home: const Scaffold(),
    ));
    for (final (message, action) in [
      ('Plus d’autre idée ce soir', null),
      ('22 épisodes marqués vus', 'Annuler'),
      ('« Le Dernier Phare » n’est pas dans ta bibliothèque', null),
    ]) {
      final rect = await say(tester, message, action: action);
      final text = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.text(message), matching: find.byType(RichText)));
      expect(text.didExceedMaxLines, isFalse, reason: message);
      expect(rect.left, greaterThanOrEqualTo(NoticeBubble.margin));
      expect(rect.right, lessThanOrEqualTo(390 - NoticeBubble.margin));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('un appui sur la bulle la replie', (tester) async {
    await pumpApp(tester);
    await say(tester, 'Ajouté à Ma liste');
    await tester.tap(find.text('Ajouté à Ma liste'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(center.confirmation, isNull);
  });
}
