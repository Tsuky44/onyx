import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/otp.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/account/account_cards.dart';
import 'package:onyx/screens/settings/account/account_controller.dart';
import 'package:onyx/screens/settings/account/account_devices_card.dart';
import 'package:onyx/screens/settings/account/account_rights.dart';
import 'package:onyx/screens/settings/account/device_kind.dart';
import 'package:onyx/screens/settings/account/device_timeline.dart';
import 'package:onyx/screens/settings/account/timeline_layout.dart';
import 'package:onyx/screens/settings/pages/account_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/theme/app_theme.dart';
import 'package:onyx/tv/nav/tv_region.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_samples.dart';
import 'support/tv_nav_harness.dart';

/// « Mon compte » en tableau de bord (ADR
/// 2027-01-02-fytroz-mon-compte-en-tableau-de-bord).

Widget _page({required bool wide}) => SettingsLayout(
      isWide: wide,
      openSection: (_) {},
      child: const AccountPage(),
    );

Widget _providers(AccountFakeApi api, Widget child,
        {Permissions permissions = Permissions.all}) =>
    MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>(
            create: (_) => AccountFakeAuth(api, permissions)),
      ],
      child: child,
    );

Future<AccountFakeApi> _pump(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  AccountFakeApi? api,
  Permissions permissions = Permissions.all,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final fake = api ?? AccountFakeApi();
  await fake.initialize();
  await tester.pumpWidget(_providers(
    fake,
    permissions: permissions,
    MaterialApp(
      theme: AppTheme.dark,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: _page(wide: size.width >= 700)),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return fake;
}

Finder _dot(String name) => find.descendant(
    of: find.byType(DeviceTimeline),
    matching: find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message ?? '').startsWith('$name\n')));

Finder _inList(String name) => find.descendant(
    of: find.byType(AccountDevicesCard), matching: find.text(name));

void main() {
  setUpAll(() async {
    final loader = FontLoader('Manrope');
    for (final weight in [300, 400, 500, 600, 700, 800]) {
      loader.addFont(Future.value(ByteData.sublistView(
          File('assets/fonts/Manrope-$weight.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  group('la page se remplit', () {
    for (final size in const [
      Size(1672, 1040),
      Size(1192, 980),
      Size(1032, 1000),
    ]) {
      testWidgets(
          'à ${size.width.toInt()} × ${size.height.toInt()}, les cartes du bas '
          's’arrêtent ensemble, au bord de la page', (tester) async {
        await _pump(tester, size);
        for (final card in [
          AccountRightsCard,
          AccountSharesCard,
          AccountSessionCard,
        ]) {
          expect(tester.getBottomLeft(find.byType(card)).dy,
              moreOrLessEquals(size.height - 20, epsilon: 1),
              reason: '$card');
        }
        expect(
            tester.getBottomLeft(find.byType(AccountDevicesCard)).dy,
            moreOrLessEquals(
                tester.getBottomLeft(find.byType(AccountNoticesCard)).dy,
                epsilon: 1),
            reason: 'les appareils finissent avec la colonne de droite');
        expect(tester.takeException(), isNull);
      });
    }

    for (final (size, scale) in const [
      (Size(1672, 1040), 1.5),
      (Size(1032, 640), 1.0),
      (Size(1032, 640), 1.5),
      (Size(820, 1100), 1.0),
      (Size(820, 1100), 1.5),
      (Size(390, 844), 1.0),
      (Size(390, 844), 1.5),
      (Size(320, 640), 1.0),
      (Size(320, 640), 1.5),
    ]) {
      testWidgets(
          'rien ne déborde à ${size.width.toInt()} × ${size.height.toInt()}, '
          'texte × $scale', (tester) async {
        await _pump(tester, size, textScale: scale);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('Supprimer mon compte'), 400,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('la frise', () {
    test('un appareil se pose dans la tranche de sa dernière activité', () {
      final now = DateTime(2027, 1, 2, 15);
      ConnectedDevice seen(Duration ago, {bool current = false}) =>
          ConnectedDevice(
            id: 1,
            userId: 1,
            username: '',
            deviceName: '',
            client: '',
            createdAt: now,
            lastSeenAt: now.subtract(ago),
            address: '',
            isLocal: true,
            isCurrent: current,
            nowPlaying: '',
          );
      TimelineBand band(Duration ago) => TimelineLayout.bandOf(seen(ago), now);
      expect(band(const Duration(minutes: 4)), TimelineBand.now);
      expect(band(const Duration(hours: 14)), TimelineBand.today);
      expect(band(const Duration(hours: 16)), TimelineBand.week);
      expect(band(const Duration(days: 7)), TimelineBand.month);
      expect(band(const Duration(days: 30)), TimelineBand.older);
      expect(
          TimelineLayout.bandOf(
              seen(const Duration(days: 40), current: true), now),
          TimelineBand.now);
    });

    test('deux cents appareils tiennent, sans sortir de la frise', () {
      for (final (width, compact) in [(900.0, false), (290.0, true)]) {
        final layout = TimelineLayout.of(sampleDevices(200),
            width: width,
            height: 116,
            dot: 25,
            now: DateTime.now(),
            compact: compact);
        expect(layout.dots, hasLength(200));
        for (final dot in layout.dots) {
          expect(dot.center, inInclusiveRange(0, width));
          expect(dot.bottom + layout.dotSize, lessThanOrEqualTo(116));
        }
      }
    });

    test('webOS et Android TV sont des télés, pas un site ni un téléphone', () {
      expect(DeviceKind.of('webOS 1.4'), DeviceKind.tv);
      expect(DeviceKind.of('Android TV 1.4'), DeviceKind.tv);
      expect(DeviceKind.of('tvOS 1.4'), DeviceKind.tv);
      expect(DeviceKind.of('Web 1.4'), DeviceKind.browser);
      expect(DeviceKind.of('Android 1.4'), DeviceKind.phone);
      expect(DeviceKind.of(''), DeviceKind.other);
    });

    testWidgets('toucher un appareil le choisit, celui-ci jamais',
        (tester) async {
      await _pump(tester, const Size(1672, 1040));
      await tester.tap(_dot('iPhone 2'));
      await tester.pumpAndSettle();
      expect(find.text('1 choisi'), findsOneWidget);
      await tester.tap(_dot('PC-SALON 1'));
      await tester.pumpAndSettle();
      expect(find.text('1 choisi'), findsOneWidget);
    });

    testWidgets('glisser choisit toute une période, sauf cet appareil',
        (tester) async {
      await _pump(tester, const Size(1672, 1040));
      final strip = tester.getRect(find.byType(DeviceTimeline));
      await tester.dragFrom(Offset(strip.left + 2, strip.bottom - 60),
          Offset(strip.width - 4, 0));
      await tester.pumpAndSettle();
      expect(find.text('24 choisis'), findsOneWidget);
    });
  });

  group('déconnecter', () {
    testWidgets('« Déconnecter tout » demande, puis épargne cet appareil',
        (tester) async {
      final api = await _pump(tester, const Size(1672, 1040));
      await tester.tap(find.text('Déconnecter tout'));
      await tester.pumpAndSettle();
      expect(api.revoked, isEmpty);
      await tester.tap(find.text('Tout déconnecter'));
      await tester.pumpAndSettle();
      expect(api.revoked, hasLength(24));
      expect(api.revoked, isNot(contains(1)));
      expect(_inList('PC-SALON 1'), findsOneWidget);
      expect(find.text('Déconnecter tout'), findsNothing,
          reason: 'il ne reste que cet appareil');
    });

    testWidgets('renoncer ne déconnecte rien et ne laisse rien de choisi',
        (tester) async {
      final api = await _pump(tester, const Size(1672, 1040));
      await tester.tap(find.text('Déconnecter tout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annuler').last);
      await tester.pumpAndSettle();
      expect(api.revoked, isEmpty);
      expect(find.text('Déconnecter tout'), findsOneWidget);
    });

    test('un échec ne retient pas les autres et se dit', () async {
      final api = AccountFakeApi(devices: 6)..refused = {3};
      final account = AccountController(api, canShare: false);
      addTearDown(account.dispose);
      await account.load();
      final failed = await account.revoke(account.others);
      expect(failed.map((d) => d.id), [3]);
      expect(api.revoked, unorderedEquals([2, 3, 4, 5, 6]));
      expect(account.all.map((d) => d.id), [1, 3]);
      expect(account.isRevoking, isFalse);
    });

    test('filtrer retire de la sélection ce qu’on ne voit plus', () async {
      final account =
          AccountController(AccountFakeApi(devices: 8), canShare: false);
      addTearDown(account.dispose);
      await account.load();
      account.select(account.others);
      account.toggleKind(DeviceKind.tv);
      expect(account.selected, hasLength(2));
      expect(
          account.selected
              .every((d) => DeviceKind.of(d.client) == DeviceKind.tv),
          isTrue);
    });
  });

  testWidgets('« À vérifier » choisit les appareils oubliés', (tester) async {
    final api = await _pump(tester, const Size(1672, 1040));
    final idle = api.devices.where((d) => d.isIdle).length;
    expect(find.text('$idle appareils inactifs'), findsOneWidget);
    await tester.tap(find.text('Choisir'));
    await tester.pumpAndSettle();
    expect(find.text('$idle choisis'), findsOneWidget);
  });

  testWidgets('un compte en ordre n’a rien à vérifier', (tester) async {
    await _pump(tester, const Size(1672, 1040),
        api: AccountFakeApi(devices: 3)
          ..otp = const OtpStatus(
              policy: OtpPolicy.optional,
              enabled: true,
              required: false,
              recoveryCodesLeft: 8));
    expect(find.text('Rien à signaler sur votre compte.'), findsOneWidget);
  });

  testWidgets('sur un téléphone, six appareils puis le reste', (tester) async {
    await _pump(tester, const Size(390, 3000));
    expect(_inList('MacBook 6'), findsOneWidget);
    expect(_inList('Firefox 7'), findsNothing);
    await tester.tap(find.text('Afficher plus (19)'));
    await tester.pumpAndSettle();
    expect(_inList('Firefox 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  TvNavHarness.forEachEngine((engine) {
    testWidgets(
        'à la télécommande, tout s’atteint, jusqu’à supprimer son compte',
        (tester) async {
      final api = AccountFakeApi();
      await api.initialize();
      final harness = await TvNavHarness.pump(
        tester,
        Scaffold(body: TvRegion.pane(child: _page(wide: true))),
        engine: engine,
        around: (app) => _providers(api, app),
      );
      await tester.pumpAndSettle();

      // Les deux systèmes n'entrent pas par la même carte : depuis chaque cible
      // atteinte, on essaie les quatre flèches, jusqu'à n'en plus trouver.
      FocusNode focused() => FocusManager.instance.primaryFocus!;
      await harness.press(TraversalDirection.down);
      final reached = {focused()};
      final waiting = [focused()];
      while (waiting.isNotEmpty) {
        final from = waiting.removeLast();
        for (final way in TraversalDirection.values) {
          from.requestFocus();
          await TvNavHarness.settle(tester);
          await harness.press(way);
          if (reached.add(focused())) waiting.add(focused());
        }
      }

      final texts = <String>{};
      void read(Element element) {
        final widget = element.widget;
        if (widget is Text) {
          texts.add(widget.data ?? widget.textSpan?.toPlainText() ?? '');
        }
        element.visitChildren(read);
      }

      for (final node in reached) {
        if (node.context case final Element element) read(element);
      }
      expect(
          texts,
          containsAll([
            'Modifier le profil',
            'Choisir',
            'Ajouter',
            'Télés 6',
            '90 jours 7',
            'iPhone 2',
            'Afficher plus (5)',
            'Déconnecter tout',
            'Changer mon mot de passe',
            'Mes droits',
            'Se déconnecter',
            'Supprimer mon compte',
          ]));
      expect(tester.takeException(), isNull);
    });
  });
}
