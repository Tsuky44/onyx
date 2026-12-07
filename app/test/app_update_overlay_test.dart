import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/app_download.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/player_presence.dart';
import 'package:onyx/widgets/global/app_update_dialog.dart';
import 'package:onyx/widgets/global/app_update_pill.dart';
import 'package:provider/provider.dart';

/// La mise à jour ne bloque plus l'écran (ADR
/// 2026-12-07-fytroz-la-mise-a-jour-est-une-pilule) : la page derrière reste
/// utilisable, et rien ne se pose sur un film.
void main() {
  const download = AppDownload(
    platform: 'windows',
    label: 'Windows',
    file: 'onyx-setup.exe',
    url: '/downloads/onyx-setup.exe',
    version: '1.6.0',
    size: 64 * 1024 * 1024,
  );

  Future<BuildContext> pumpPage(
    WidgetTester tester, {
    required VoidCallback onPageTap,
  }) async {
    late BuildContext page;
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: ApiClient(httpClient: Dio()),
      child: MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            page = context;
            return Center(
              child: TextButton(
                  onPressed: onPageTap, child: const Text('page')),
            );
          }),
        ),
      ),
    ));
    return page;
  }

  testWidgets('la pilule laisse la page utilisable, et « Plus tard » la retire',
      (tester) async {
    var taps = 0;
    final page = await pumpPage(tester, onPageTap: () => taps++);

    var closed = false;
    showAppUpdateDialog(page, download: download)
        .whenComplete(() => closed = true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Onyx 1.6.0 est disponible'), findsOneWidget);
    await tester.tap(find.text('page'));
    expect(taps, 1, reason: 'aucun voile ne couvre la page');

    await tester.tap(find.text('Plus tard'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppUpdatePill), findsNothing);
    expect(closed, isTrue);
  });

  testWidgets('une seule pilule à la fois', (tester) async {
    final page = await pumpPage(tester, onPageTap: () {});

    final first = showAppUpdateDialog(page, download: download);
    final second = showAppUpdateDialog(page, download: download);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(identical(first, second), isTrue);
    expect(find.byType(AppUpdatePill), findsOneWidget);

    await tester.tap(find.text('Plus tard'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('elle se cache tant qu’un lecteur est ouvert', (tester) async {
    final page = await pumpPage(tester, onPageTap: () {});
    showAppUpdateDialog(page, download: download);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mettre à jour').hitTestable(), findsOneWidget);

    PlayerPresence.enter();
    addTearDown(() {
      if (PlayerPresence.isOpen()) PlayerPresence.leave();
    });
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
    expect(find.text('Mettre à jour').hitTestable(), findsNothing);

    PlayerPresence.leave();
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
    expect(find.text('Mettre à jour').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Plus tard'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });
}
