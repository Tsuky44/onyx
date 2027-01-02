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
import 'package:onyx/screens/settings/widgets/admin/account_rights_pages.dart';
import 'package:onyx/screens/settings/widgets/admin/bulk_rights_draft.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';

final _owner = User(
    id: 1, username: 'mathis', isOwner: true, permissions: Permissions.all);
final _lea = User(
    id: 2, username: 'lea', permissions: const Permissions(requestMedia: true));
final _max = User(
    id: 3,
    username: 'max',
    permissions: const Permissions(requestMedia: true, shareMedia: true));
final _child = User(id: 4, username: 'tom', childMaxAge: 10);

typedef _Change = ({List<int> ids, Set<String> grant, Set<String> revoke});

class _Api extends ApiClient {
  _Api({this.supported = true});

  final bool supported;
  Permissions arrival = const Permissions(requestMedia: true);
  final changes = <_Change>[];
  final approved = <Permissions?>[];

  @override
  Future<bool> supportsAccountRights() async => supported;

  @override
  Future<Permissions> getArrivalRights() async => arrival;

  @override
  Future<Permissions> saveArrivalRights(Permissions rights) async =>
      arrival = rights;

  @override
  Future<List<User>> updateAccountRights(List<int> userIds,
      {Set<String> grant = const {}, Set<String> revoke = const {}}) async {
    changes.add((ids: userIds, grant: grant, revoke: revoke));
    return [_lea, _max];
  }

  @override
  Future<List<User>> getUsers() async => [_owner, _lea, _max, _child];

  @override
  Future<List<ConnectedDevice>> getAllDevices() async => const [];

  @override
  Future<List<AccessRequest>> getAccessRequests() async =>
      [const AccessRequest(id: 7, username: 'nina', deviceName: 'iPhone')];

  @override
  Future<User> approveAccessRequest(int id, {Permissions? permissions}) async {
    approved.add(permissions);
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

  Future<_Api> pump(
    WidgetTester tester, {
    required double width,
    bool isTv = false,
    bool supported = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api(supported: supported);
    final auth = _Auth(api);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: TvScope(
        isTv: isTv,
        child: MaterialApp(
          home: Scaffold(
            body: SettingsLayout(
              isWide: width >= 840,
              openSection: (_) {},
              child: const UsersPage(),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  Finder switchOf(String title) => find.descendant(
      of: find.widgetWithText(SettingsSwitchTile, title),
      matching: find.byType(Switch));

  testWidgets('sur un ordinateur, deux comptes cochés changent ensemble',
      (tester) async {
    final api = await pump(tester, width: 1600);

    await tester.tap(find.text('Sélectionner'));
    await tester.pumpAndSettle();
    expect(find.text('Choisissez les comptes à modifier.'), findsOneWidget);

    // Le propriétaire et l'enfant restent dans la liste sans se cocher.
    await tester.tap(find.text('mathis'));
    await tester.tap(find.text('tom'));
    await tester.tap(find.text('lea'));
    await tester.tap(find.text('max'));
    await tester.pumpAndSettle();
    expect(find.text('2 comptes sélectionnés'), findsOneWidget);
    expect(find.text('1 compte sur 2'), findsOneWidget);
    expect(find.textContaining('Appliquer à'), findsNothing);

    await tester.tap(switchOf('Partager des médias par lien public'));
    await tester.tap(switchOf('Demander des médias'));
    await tester.pumpAndSettle();
    expect(find.text('Sera donné à 1 compte'), findsOneWidget);
    expect(find.text('Sera retiré à 2 comptes'), findsOneWidget);

    await tester.tap(find.text('Appliquer à 2 comptes'));
    await tester.pumpAndSettle();
    final change = api.changes.single;
    expect(change.ids, [2, 3]);
    expect(change.grant, {'share_media'});
    expect(change.revoke, {'request_media'});
    // La liste redevient une liste.
    expect(find.text('Sélectionner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sur un ordinateur, le profil par défaut s’ouvre à droite',
      (tester) async {
    final api = await pump(tester, width: 1600);

    await tester.tap(find.text('Profil par défaut'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchOf('Gérer les utilisateurs')).onChanged,
        isNull);

    await tester.tap(switchOf('Partager des médias par lien public'));
    await tester.pumpAndSettle();
    expect(api.arrival.shareMedia, isFalse);
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.arrival.shareMedia, isTrue);
    expect(api.arrival.requestMedia, isTrue);
    expect(find.text('Enregistrer'), findsNothing);
  });

  for (final isTv in [false, true]) {
    final where = isTv ? 'un téléviseur' : 'un téléphone';
    testWidgets('sur $where, chacun a sa page', (tester) async {
      final api = await pump(tester, width: isTv ? 1280 : 390, isTv: isTv);

      await tester.tap(find.text('Profil par défaut'));
      await tester.pumpAndSettle();
      expect(find.byType(ArrivalRightsPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(ArrivalRightsPage))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Modifier plusieurs comptes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tout sélectionner'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reprendre le profil par défaut'));
      await tester.pumpAndSettle();
      // lea l'a déjà : seul max change.
      expect(find.text('Sera retiré à 1 compte'), findsOneWidget);
      await tester.tap(find.text('Appliquer à 2 comptes'));
      await tester.pumpAndSettle();

      expect(api.changes.single.grant, isEmpty);
      expect(api.changes.single.revoke, {'share_media'});
      expect(find.byType(BulkRightsPage), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('un serveur plus ancien ne propose ni l’un ni l’autre',
      (tester) async {
    await pump(tester, width: 1600, supported: false);
    expect(find.text('Sélectionner'), findsNothing);
    expect(find.text('Profil par défaut'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, width: 390, supported: false);
    expect(find.text('Modifier plusieurs comptes'), findsNothing);
    expect(find.text('Profil par défaut'), findsNothing);
  });

  testWidgets('choisir les droits d’une demande part du profil par défaut',
      (tester) async {
    final api = await pump(tester, width: 1600);
    api.arrival = const Permissions(shareMedia: true);

    await tester.tap(find.byTooltip('Accepter avec des droits précis'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Accepter'));
    await tester.pumpAndSettle();
    expect(api.approved.single!.toJson(),
        const Permissions(shareMedia: true).toJson());
  });

  group('un brouillon pour plusieurs comptes', () {
    test('ne change que ce qu’on a touché', () {
      final draft = BulkRightsDraft([_lea, _max]);
      expect(draft.isEmpty, isTrue);
      expect(draft.isMixed('share_media'), isTrue);

      final given = draft.toggle('share_media');
      expect(given.granted, {'share_media'});
      expect(given.revoked, isEmpty);
      expect(given.toggle('share_media').revoked, {'share_media'});
    });

    test('remis comme avant, n’a plus rien à enregistrer', () {
      final draft = BulkRightsDraft([_lea, _max]);
      expect(draft.toggle('request_media').toggle('request_media').isEmpty,
          isTrue);
    });

    test('garde ses choix quand on coche un compte de plus', () {
      final draft = BulkRightsDraft([_max]).toggle('delete_media');
      expect(draft.forUsers([_lea, _max]).changed('delete_media'), 2);
    });
  });

  test('on ne change pas avec d’autres un compte mieux doté que le sien', () {
    final manager = User(
        id: 8,
        username: 'paul',
        permissions: const Permissions(manageUsers: true, requestMedia: true));
    expect(mayChangeWithOthers(_lea, manager), isTrue);
    expect(mayChangeWithOthers(_max, manager), isFalse);
    expect(mayChangeWithOthers(_owner, manager), isFalse);
    expect(mayChangeWithOthers(_child, _owner), isFalse);
    expect(mayChangeWithOthers(_owner, _owner), isFalse);
  });
}
