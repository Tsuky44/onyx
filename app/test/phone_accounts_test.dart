import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_account.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/settings_categories.dart';
import 'package:onyx/screens/settings/settings_sections.dart';
import 'package:onyx/screens/settings/widgets/admin/rights_draft.dart';
import 'package:onyx/screens/settings/widgets/admin/user_account_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';

final _owner = User(
    id: 1, username: 'mathis', isOwner: true, permissions: Permissions.all);
final _admin = User(id: 2, username: 'paul', permissions: Permissions.all);
final _member = User(
    id: 3, username: 'lea', permissions: const Permissions(requestMedia: true));
final _child =
    User(id: 4, username: 'tom', childMaxAge: 10, supportsChildMode: true);

class _Api extends ApiClient {
  List<User> users = [_member, _child, _admin, _owner];
  final saved = <(int, Permissions)>[];
  final approved = <int>[];

  @override
  Future<List<User>> getUsers() async => users;

  @override
  Future<User> updateUserPermissions(int userId, Permissions permissions,
      {Permissions? inviteGrants}) async {
    saved.add((userId, permissions));
    final user = User(id: 3, username: 'lea', permissions: permissions);
    users = [for (final u in users) u.id == userId ? user : u];
    return user;
  }

  @override
  Future<void> deleteUser(int userId) async {
    users = users.where((u) => u.id != userId).toList();
  }

  @override
  Future<List<ConnectedDevice>> getAllDevices() async => const [];

  @override
  Future<List<AccessRequest>> getAccessRequests() async => [
        if (approved.isEmpty)
          const AccessRequest(id: 7, username: 'nina', deviceName: 'iPhone'),
      ];

  @override
  Future<User> approveAccessRequest(int id, {Permissions? permissions}) async {
    approved.add(id);
    return User(id: 9, username: 'nina');
  }

  @override
  Future<List<Invitation>> getInvitations() async => const [];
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

/// La catégorie Utilisateurs d'un téléphone : des comptes rangés par rôle, une
/// fiche par compte, et un onglet pour ceux qui veulent entrer.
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

  Future<_Api> pump(WidgetTester tester,
      {bool isWide = false, String? section}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(isWide ? 1600 : 390, 2000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    final auth = _Auth(api);
    addTearDown(auth.dispose);
    final category = settingsCategoriesFor(Permissions.all)
        .firstWhere((c) => c.id == SettingsSections.users);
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
              isWide: isWide,
              openSection: (_) {},
              child: Builder(
                  builder: (context) =>
                      category.build(context, section: section)),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('les comptes sont rangés par rôle, sans menu de trois points',
      (tester) async {
    await pump(tester);

    expect(find.text('Administrateurs · 2'), findsOneWidget);
    expect(find.text('Membres · 1'), findsOneWidget);
    expect(find.text('Enfants · 1'), findsOneWidget);
    expect(find.byTooltip('Actions pour lea'), findsNothing);
    // Le propriétaire ouvre la liste, quel que soit l'ordre du serveur.
    expect(tester.getTopLeft(find.text('mathis')).dy,
        lessThan(tester.getTopLeft(find.text('paul')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('un droit changé attend « Enregistrer »', (tester) async {
    final api = await pump(tester);
    await tester.tap(find.text('lea'));
    await tester.pumpAndSettle();
    expect(find.text('Enregistrer'), findsNothing);

    await tester.tap(find.text('Supprimer des médias'));
    await tester.pumpAndSettle();
    expect(api.saved, isEmpty);

    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final (id, permissions) = api.saved.single;
    expect(id, 3);
    expect(permissions.deleteMedia, isTrue);
    expect(permissions.requestMedia, isTrue);
    expect(find.text('Enregistrer'), findsNothing);
  });

  testWidgets('supprimer un compte referme sa fiche', (tester) async {
    await pump(tester);
    await tester.tap(find.text('lea'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Supprimer le compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();

    expect(find.byType(UserAccountPage), findsNothing);
    expect(find.text('lea'), findsNothing);
  });

  testWidgets('l’onglet Accès dit combien de demandes attendent',
      (tester) async {
    final api = await pump(tester);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Accès'));
    await tester.pumpAndSettle();
    expect(find.text('Demandes d’accès · 1'), findsOneWidget);

    await tester.tap(find.text('Accepter'));
    await tester.pumpAndSettle();
    expect(api.approved, [7]);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('un ordinateur n’a pas d’onglet Accès, et y mène aux comptes',
      (tester) async {
    await pump(tester, isWide: true, section: SettingsSections.access);

    expect(find.text('Accès'), findsNothing);
    expect(find.text('Comptes · 4'), findsOneWidget);
  });

  test('ne plus être administrateur laisse un compte ordinaire', () {
    final draft = RightsDraft.of(User(
      id: 2,
      username: 'paul',
      permissions: Permissions.all,
      inviteGrants: const Permissions(requestMedia: true),
    )).withAdmin(false);

    expect(draft.permissions.toJson(),
        const Permissions(requestMedia: true).toJson());
    expect(draft.inviteGrants.isEmpty, isTrue);
  });

  test('ne plus inviter vide ce que les invitations accordaient', () {
    const draft = RightsDraft(
        Permissions(inviteUsers: true), Permissions(requestMedia: true));

    expect(draft.withRight('invite_users', false).inviteGrants.isEmpty, isTrue);
  });
}
