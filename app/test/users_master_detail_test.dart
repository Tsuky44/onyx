import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/pages/users_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';

final _owner = User(
    id: 1, username: 'mathis', isOwner: true, permissions: Permissions.all);
final _member = User(
    id: 2, username: 'lea', permissions: const Permissions(requestMedia: true));

class _Api extends ApiClient {
  @override
  Future<List<User>> getUsers() async => [_owner, _member];

  @override
  Future<List<ConnectedDevice>> getAllDevices() async => const [];

  @override
  Future<List<AccessRequest>> getAccessRequests() async => const [];

  @override
  Future<List<Invitation>> getInvitations() async => [
        Invitation(
          token: 'a1ba1ee0ffff',
          inviterId: 1,
          inviter: 'mathis',
          grants: const Permissions(),
          status: 'pending',
        ),
      ];
}

class _Auth extends AuthProvider {
  _Auth(super.api);

  @override
  User? get currentUser => _owner;

  @override
  bool get isOwner => true;

  @override
  Permissions get permissions => Permissions.all;
}

/// La page Utilisateurs d'un écran de bureau : deux colonnes, les comptes et
/// ce qui y fait entrer à gauche, la fiche du compte choisi à droite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> pump(WidgetTester tester, {required double width}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    final auth = _Auth(api);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(
        home: TvScope(
          isTv: false,
          child: Scaffold(
            body: SettingsLayout(
              isWide: true,
              openSection: (_) {},
              child: const UsersPage(),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Rect cardOf(WidgetTester tester, String title) => tester.getRect(find
      .ancestor(of: find.text(title), matching: find.byType(Material))
      .first);

  testWidgets('les demandes et les invitations sont sous la liste des comptes',
      (tester) async {
    await pump(tester, width: 1600);

    final accounts = cardOf(tester, 'Comptes · 2');
    final requests = cardOf(tester, 'Demandes d’accès');
    final invitations = cardOf(tester, 'Invitations');
    final rights = cardOf(tester, 'Droits');

    expect(requests.left, accounts.left);
    expect(requests.width, accounts.width);
    expect(requests.top, greaterThan(accounts.bottom));
    expect(invitations.left, accounts.left);
    expect(invitations.top, greaterThan(requests.bottom));
    // La fiche prend tout le reste : il n'y a plus de troisième colonne.
    expect(rights.left, accounts.right + kSettingsDenseCardGap);
    expect(rights.right, 1600 - 20);
  });

  for (final width in [1060.0, 1600.0]) {
    testWidgets('les deux colonnes finissent au même niveau (à $width px)',
        (tester) async {
      await pump(tester, width: width);

      // La fiche du propriétaire, courte, puis celle d'un compte ordinaire.
      expect(cardOf(tester, 'Appareils de mathis').bottom,
          moreOrLessEquals(cardOf(tester, 'Invitations').bottom));

      await tester.tap(find.text('lea'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(cardOf(tester, 'Appareils de lea').bottom,
          moreOrLessEquals(cardOf(tester, 'Invitations').bottom));
    });
  }

  testWidgets('les commandes d’une invitation restent au bout de sa ligne',
      (tester) async {
    await pump(tester, width: 1060);

    final code = tester.getRect(find.text('A1BA1EE0'));
    final revoke = tester.getRect(find.byTooltip('Révoquer'));
    expect(revoke.left, greaterThan(code.right));
    expect(revoke.top, lessThan(code.bottom));
  });
}
