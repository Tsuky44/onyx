import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/pages/admin_devices_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';

ConnectedDevice _device(
  int id, {
  required int userId,
  required String username,
  Duration ago = const Duration(days: 2),
  String address = '',
}) =>
    ConnectedDevice(
      id: id,
      userId: userId,
      username: username,
      deviceName: 'Appareil $id',
      client: 'Windows 1.4.0',
      createdAt: DateTime.now().subtract(ago),
      lastSeenAt: DateTime.now().subtract(ago),
      address: address,
      isLocal: false,
      isCurrent: false,
      nowPlaying: '',
    );

class _Api extends ApiClient {
  _Api(this.devices);

  final List<ConnectedDevice> devices;

  @override
  Future<List<ConnectedDevice>> getAllDevices() async => devices;
}

/// La page Appareils de l'administration : deux volets sur toute la largeur
/// d'un écran de bureau, un groupe par compte ailleurs.
void main() {
  final devices = [
    _device(1, userId: 1, username: 'mathis', ago: Duration.zero),
    _device(2, userId: 1, username: 'mathis', address: '203.0.113.7'),
    _device(3, userId: 2, username: 'lea', ago: const Duration(days: 45)),
    for (var id = 10; id < 40; id++) _device(id, userId: 3, username: 'paul'),
  ];

  Future<void> pump(WidgetTester tester,
      {double width = 1600, bool wide = true, bool tv = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 4000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api(devices),
      child: MaterialApp(
        home: TvScope(
          isTv: tv,
          child: Scaffold(
            body: SettingsLayout(
              isWide: wide,
              openSection: (_) {},
              child: const AdminDevicesPage(),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Rect cardOf(WidgetTester tester, Finder inside) => tester.getRect(
      find.ancestor(of: inside, matching: find.byType(SettingsCard)).first);

  testWidgets('les deux volets prennent toute la largeur et finissent ensemble',
      (tester) async {
    await pump(tester);

    final accounts = cardOf(tester, find.text('lea').first);
    final list = cardOf(tester, find.text('Appareil 1'));
    expect(accounts.left, 20);
    expect(list.right, 1600 - 20);
    expect(accounts.bottom, moreOrLessEquals(list.bottom));
    // Deux appareils par ligne.
    expect(tester.getTopLeft(find.text('Appareil 1')).dy,
        tester.getTopLeft(find.text('Appareil 2')).dy);
  });

  testWidgets('choisir un compte ne montre que ses appareils', (tester) async {
    await pump(tester);

    await tester.tap(find.text('lea').first);
    await tester.pumpAndSettle();

    expect(find.text('Appareil 3'), findsOneWidget);
    expect(find.text('Appareil 1'), findsNothing);
  });

  testWidgets('les filtres gardent les distants et les inactifs',
      (tester) async {
    await pump(tester);

    await tester.tap(find.text('Distants · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Appareil 2'), findsOneWidget);
    expect(find.text('Appareil 1'), findsNothing);

    await tester.tap(find.text('Inactifs · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Appareil 3'), findsOneWidget);
    expect(find.text('Appareil 2'), findsNothing);
  });

  testWidgets('une longue liste se déplie à la demande', (tester) async {
    await pump(tester);

    await tester.tap(find.text('paul').first);
    await tester.pumpAndSettle();
    expect(find.text('Appareil 29'), findsOneWidget);
    expect(find.text('Appareil 30'), findsNothing);

    await tester.tap(find.text('Afficher tout (30)'));
    await tester.pumpAndSettle();
    expect(find.text('Appareil 39'), findsOneWidget);
  });

  for (final (label, width, wide, tv) in [
    ('un téléphone', 420.0, false, false),
    ('un téléviseur', 1600.0, true, true),
  ]) {
    testWidgets('sur $label, un groupe par compte, à la suite', (tester) async {
      await pump(tester, width: width, wide: wide, tv: tv);

      expect(find.text('Tous les comptes'), findsNothing);
      expect(tester.getTopLeft(find.text('Appareil 3')).dy,
          greaterThan(tester.getTopLeft(find.text('Appareil 2')).dy));
      expect(tester.takeException(), isNull);
    });
  }
}
