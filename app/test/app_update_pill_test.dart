import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/theme/app_icons.dart';
import 'package:onyx/utils/download_speed.dart';
import 'package:onyx/widgets/global/app_update_pill.dart';

/// La pilule de mise à jour (ADR
/// 2026-12-07-fytroz-la-mise-a-jour-est-une-pilule) : une carte quand elle
/// attend une réponse, une pilule quand elle travaille.
void main() {
  Future<void> pump(WidgetTester tester, AppUpdatePill pill) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Align(alignment: Alignment.bottomRight, child: pill)),
    ));
    await tester.pump(const Duration(seconds: 1));
  }

  Size pillSize(WidgetTester tester) => tester.getSize(find.byType(AnimatedSize));

  testWidgets('proposée, la carte montre les deux réponses', (tester) async {
    var started = 0;
    await pump(
      tester,
      AppUpdatePill(
        stage: AppUpdatePillStage.offer,
        title: 'Onyx 1.6.0 est disponible',
        message: '61 Mo',
        secondary: AppUpdatePillAction(label: 'Plus tard', onPressed: () {}),
        primary:
            AppUpdatePillAction(label: 'Mettre à jour', onPressed: () => started++),
      ),
    );

    expect(find.text('Onyx 1.6.0 est disponible'), findsOneWidget);
    expect(pillSize(tester).width, AppUpdatePill.wideWidth);
    await tester.tap(find.text('Mettre à jour'));
    expect(started, 1);
  });

  testWidgets(
      'au travail, elle se replie : le débit sous le titre, la part faite et '
      'la croix', (tester) async {
    var cancelled = 0;
    await pump(
      tester,
      AppUpdatePill(
        stage: AppUpdatePillStage.working,
        title: 'Téléchargement…',
        message: '4 Mo/s · 30 Mo sur 61 Mo · 8 s',
        progress: 0.42,
        onCancel: () => cancelled++,
      ),
    );

    expect(pillSize(tester),
        const Size(AppUpdatePill.compactWidth, AppUpdatePill.compactHeight));
    final title = tester.getCenter(find.text('Téléchargement…'));
    final speed = tester.getCenter(find.text('4 Mo/s · 30 Mo sur 61 Mo · 8 s'));
    expect(speed.dy, greaterThan(title.dy), reason: 'le débit est sous le titre');
    expect(find.text('42 %'), findsOneWidget);
    await tester.tap(find.byIcon(AppIcons.close));
    expect(cancelled, 1);
    // L'icône bouge tant que la pilule travaille : on la retire pour finir.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pendant l’installation, plus de pourcentage', (tester) async {
    await pump(
      tester,
      const AppUpdatePill(
        stage: AppUpdatePillStage.working,
        title: 'Installation…',
        message: 'Préparation des fichiers…',
        progress: 1,
      ),
    );

    expect(find.textContaining('%'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('prête avec décompte, la carte montre les secondes',
      (tester) async {
    await pump(
      tester,
      AppUpdatePill(
        stage: AppUpdatePillStage.ready,
        title: 'Mise à jour prête',
        message: 'Redémarrage dans 7 s',
        countdown: 7,
        secondary: AppUpdatePillAction(label: 'Annuler', onPressed: () {}),
        primary: AppUpdatePillAction(
            label: 'Redémarrer maintenant', onPressed: () {}),
      ),
    );

    expect(find.text('7'), findsOneWidget);
    expect(find.text('Redémarrer maintenant'), findsOneWidget);
    expect(pillSize(tester).width, AppUpdatePill.wideWidth);
  });

  testWidgets('sur un téléphone étroit, la carte tient dans l’écran',
      (tester) async {
    tester.view.physicalSize = const Size(340, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      AppUpdatePill(
        stage: AppUpdatePillStage.ready,
        title: 'Mise à jour prête',
        message: 'Onyx se ferme, s’installe, puis se rouvre.',
        secondary: AppUpdatePillAction(label: 'Plus tard', onPressed: () {}),
        primary: AppUpdatePillAction(
            label: 'Redémarrer maintenant', onPressed: () {}),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(pillSize(tester).width, lessThanOrEqualTo(340 - 32));
  });

  group('DownloadSpeedMeter', () {
    test('ne dit rien avant une fenêtre complète, puis lisse', () {
      var now = DateTime(2026, 12, 7);
      final meter = DownloadSpeedMeter(now: () => now);

      expect(meter.add(0), isFalse);
      now = now.add(const Duration(milliseconds: 200));
      expect(meter.add(400000), isFalse, reason: 'fenêtre trop courte');
      expect(meter.bytesPerSecond, isNull);

      now = now.add(const Duration(milliseconds: 800));
      expect(meter.add(2000000), isTrue);
      expect(meter.bytesPerSecond, closeTo(2000000, 1));

      // Une seconde deux fois plus rapide ne double pas le chiffre d'un coup.
      now = now.add(const Duration(seconds: 1));
      meter.add(6000000);
      expect(meter.bytesPerSecond, greaterThan(2000000));
      expect(meter.bytesPerSecond, lessThan(4000000));
    });

    test('le temps restant suit le débit', () {
      var now = DateTime(2026, 12, 7);
      final meter = DownloadSpeedMeter(now: () => now);
      expect(meter.remaining(0, 10), isNull);

      meter.add(0);
      now = now.add(const Duration(seconds: 1));
      meter.add(1000000);
      expect(meter.remaining(1000000, 9000000), const Duration(seconds: 8));
      expect(meter.remaining(9000000, 9000000), isNull);
    });
  });
}
