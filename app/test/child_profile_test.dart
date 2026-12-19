import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/offline_download.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/library/title_age_dialog.dart';
import 'package:onyx/screens/settings/user_admin_sections.dart';
import 'package:onyx/screens/settings/widgets/user_account_tile.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';

/// Le profil enfant vu de l'app (ADR 2026-12-18-fytroz-profil-enfant). Le
/// serveur filtre ; ici se vérifient les réglages de l'administrateur et ce que
/// l'app garde seule : les téléchargements.

class _Api extends ApiClient {
  _Api({this.users = const [], this.titleAge = const TitleAge()});

  List<User> users;
  TitleAge titleAge;
  final childModes = <(int, int)>[];
  final manualAges = <(int, int?)>[];

  @override
  Future<List<User>> getUsers() async => users;

  @override
  Future<User> setChildMode(int userId, int maxAge) async {
    childModes.add((userId, maxAge));
    final changed = _user(userId, childMaxAge: maxAge);
    users = [for (final u in users) u.id == userId ? changed : u];
    return changed;
  }

  @override
  Future<TitleAge> getTitleAge(int mediaId) async => titleAge;

  @override
  Future<TitleAge> setTitleAge(int mediaId, int? age) async {
    manualAges.add((mediaId, age));
    return titleAge = TitleAge(tmdbAge: titleAge.tmdbAge, manualAge: age);
  }
}

class _Auth extends AuthProvider {
  _Auth(super.api, this._me);

  final User _me;

  @override
  User? get currentUser => _me;

  @override
  bool get isOwner => _me.isOwner;

  @override
  Permissions get permissions => _me.permissions;
}

User _user(int id,
        {int childMaxAge = 0,
        bool supported = true,
        Permissions permissions = const Permissions()}) =>
    User(
      id: id,
      username: 'lea',
      permissions: permissions,
      childMaxAge: childMaxAge,
      supportsChildMode: supported,
    );

final _owner = User(
    id: 1,
    username: 'mathis',
    isOwner: true,
    permissions: Permissions.all,
    supportsChildMode: true);

OfflineDownload _download(
  int? minAge, {
  List<int> addedFor = const [],
  List<int> hiddenFor = const [],
}) =>
    OfflineDownload(
      mediaId: 1,
      type: MediaType.movie,
      title: 'Un film',
      fileName: 'video.mkv',
      addedAt: DateTime.utc(2026, 12, 18),
      minAge: minAge,
      addedFor: addedFor,
      hiddenFor: hiddenFor,
    );

ChildViewer _child(int maxAge, {int userId = 3, bool selectionOnly = false}) =>
    (userId: userId, maxAge: maxAge, selectionOnly: selectionOnly);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NoticeBench.reset();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  group('le compte', () {
    test('la limite survit au profil en cache', () {
      final child = User.fromJson(
          {'id': 3, 'username': 'lea', 'child_max_age': 10});
      expect(child.isChild, isTrue);
      expect(child.childMaxAge, 10);
      expect(User.fromJson(child.toJson()).childMaxAge, 10,
          reason: 'hors ligne, l’app s’ouvre sur ce profil');
    });

    test('la sélection seulement survit au profil en cache', () {
      final child = User.fromJson({
        'id': 3,
        'username': 'lea',
        'child_max_age': 10,
        'child_selection_only': true,
      });
      final cached = User.fromJson(child.toJson());
      expect(cached.asChild, _child(10, selectionOnly: true),
          reason: 'sinon les téléchargements se rouvriraient hors ligne');
      expect(cached.supportsChildPage, isTrue);
    });

    test('un serveur sans page d’enfant n’ouvre pas « Mes enfants »', () {
      Map<String, dynamic> parent({required bool page}) => {
            'id': 5,
            'username': 'maman',
            'children': [
              {'id': 3, 'username': 'lea'},
            ],
            if (page) 'child_selection_only': false,
          };
      expect(User.fromJson(parent(page: true)).managedChildren, hasLength(1));
      expect(User.fromJson(parent(page: false)).managedChildren, isEmpty);
    });

    test('un serveur ancien ne propose pas le mode enfant', () {
      final old = User.fromJson({'id': 3, 'username': 'lea'});
      expect(old.isChild, isFalse);
      expect(old.supportsChildMode, isFalse);
      expect(User.fromJson(old.toJson()).supportsChildMode, isFalse);
      expect(_actions(old), isNot(contains(UserAction.childMode)));
    });

    test('un administrateur ne devient pas un enfant', () {
      expect(_actions(_user(3)), contains(UserAction.childMode));
      expect(
          _actions(
              _user(3, permissions: const Permissions(manageUsers: true))),
          isNot(contains(UserAction.childMode)));
      expect(_actions(_owner), isNot(contains(UserAction.childMode)));
    });

    test('un profil enfant n’a pas de droits à régler', () {
      final actions = _actions(_user(3, childMaxAge: 10));
      expect(actions, contains(UserAction.childMode));
      expect(actions, isNot(contains(UserAction.permissions)));
      expect(actions, isNot(contains(UserAction.transfer)));
    });
  });

  group('les téléchargements', () {
    test('un enfant voit ce qui est de son âge, jamais un âge inconnu', () {
      expect(_download(10).visibleTo(_child(10)), isTrue);
      expect(_download(12).visibleTo(_child(10)), isFalse);
      expect(_download(0).visibleTo(_child(6)), isTrue);
      expect(_download(null).visibleTo(_child(16)), isFalse);
      expect(_download(null).visibleTo(null), isTrue,
          reason: 'un compte ordinaire voit tout');
    });

    test('un titre ajouté par un parent est à cet enfant, pas aux autres', () {
      for (final age in [18, null]) {
        final entry = _download(age, addedFor: const [3]);
        expect(entry.visibleTo(_child(6)), isTrue);
        expect(entry.visibleTo(_child(6, userId: 4)), isFalse);
        expect(OfflineDownload.fromJson(entry.toJson()).addedFor, [3]);
      }
    });

    test('un titre caché par un parent l’est aussi hors ligne', () {
      final entry = _download(6, hiddenFor: const [3]);
      expect(entry.visibleTo(_child(10)), isFalse);
      expect(entry.visibleTo(_child(10, userId: 4)), isTrue);
      expect(OfflineDownload.fromJson(entry.toJson()).hiddenFor, [3]);
    });

    test('en sélection seulement, l’âge ne suffit plus', () {
      final child = _child(10, selectionOnly: true);
      expect(_download(6).visibleTo(child), isFalse);
      expect(_download(6, addedFor: const [3]).visibleTo(child), isTrue);
    });

    test('l’âge traverse le manifeste', () {
      expect(OfflineDownload.fromJson(_download(12).toJson()).minAge, 12);
      expect(OfflineDownload.fromJson(_download(null).toJson()).minAge, isNull);
      expect(
          _download(12).copyWith(status: DownloadStatus.paused).minAge, 12);
    });
  });

  testWidgets('l’administrateur pose puis retire le mode enfant',
      (tester) async {
    final api = _Api(users: [_owner, _user(3)]);
    final auth = _Auth(api, _owner);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: UsersSection())),
      ),
    ));
    await tester.pumpAndSettle();

    Future<void> openDialog() async {
      await tester.tap(find.byTooltip('Actions pour lea'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mode enfant…'));
      await tester.pumpAndSettle();
    }

    await openDialog();
    expect(find.text('Mode enfant de lea'), findsOneWidget);
    expect(find.textContaining('Protégez les profils adultes par un code'),
        findsOneWidget);
    expect(find.text('Retirer le mode enfant'), findsNothing,
        reason: 'ce compte n’est pas encore un profil enfant');
    await tester.ensureVisible(find.text('Jusqu’à 10 ans'));
    await tester.tap(find.text('Jusqu’à 10 ans'));
    await tester.pumpAndSettle();
    expect(api.childModes, [(3, 10)]);
    expect(
        NoticeBench.message, 'lea est un profil enfant, jusqu’à 10 ans.');
    expect(find.text('Profil enfant, jusqu’à 10 ans'), findsOneWidget);

    await openDialog();
    await tester.ensureVisible(find.text('Retirer le mode enfant'));
    await tester.tap(find.text('Retirer le mode enfant'));
    await tester.pumpAndSettle();
    expect(api.childModes, [(3, 10), (3, 0)]);
    expect(find.text('Profil enfant, jusqu’à 10 ans'), findsNothing);
  });

  testWidgets('l’âge conseillé se choisit, ou se rend à TMDB', (tester) async {
    final api = _Api(titleAge: const TitleAge(tmdbAge: 12));
    final movie = Media(
      id: 7,
      type: MediaType.movie,
      title: 'Film',
      duration: 7200,
      createdAt: DateTime(2026),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => editTitleAge(context, api: api, media: movie),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ));

    Future<void> pick(String label) async {
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await pick('Automatique · Dès 12 ans');
    expect(api.manualAges, isEmpty, reason: 'c’est déjà le réglage en place');
    await pick('Tous publics');
    expect(api.manualAges, [(7, 0)]);
    expect(NoticeBench.message, 'Âge conseillé enregistré');
    await pick('Automatique · Dès 12 ans');
    expect(api.manualAges, [(7, 0), (7, null)]);
    await pick('Annuler');
    expect(api.manualAges, hasLength(2));
  });
}

List<UserAction> _actions(User user) =>
    UserAccountTile.actionsFor(user, isMe: false, viewerIsOwner: true);
