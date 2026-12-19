import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/library/child_title_items.dart';
import 'package:onyx/screens/settings/user_admin_sections.dart';
import 'package:onyx/screens/settings/widgets/user_account_tile.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/detail_hero.dart';
import 'package:onyx/widgets/global/detail_more_button.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';

/// Les parents d'un profil enfant (ADR
/// 2026-12-18-fytroz-parent-d-un-profil-enfant) : l'administrateur les choisit,
/// et chacun ajoute des titres à son enfant depuis le menu « Plus » d'une fiche.

const _lea = AccountRef(id: 3, username: 'lea');
const _tom = AccountRef(id: 4, username: 'tom');

User _account(
  int id,
  String username, {
  int childMaxAge = 0,
  List<AccountRef> guardians = const [],
  List<AccountRef> children = const [],
  bool supported = true,
}) =>
    User(
      id: id,
      username: username,
      childMaxAge: childMaxAge,
      supportsChildMode: true,
      guardians: guardians,
      children: children,
      supportsGuardians: supported,
    );

class _Api extends ApiClient {
  _Api({this.users = const [], this.title = const TitleChildren()});

  List<User> users;

  /// Null : le serveur ne répond pas.
  TitleChildren? title;
  int titleReads = 0;
  final guardians = <(int, Set<int>)>[];
  final changes = <(int, int, ChildTitleMark?)>[];

  /// Ce que l'enfant voit d'un titre sans choix de ses parents.
  bool visibleByAge = false;

  @override
  Future<List<User>> getUsers() async => users;

  @override
  Future<User> setGuardians(int childId, Set<int> guardianIds) async {
    guardians.add((childId, guardianIds));
    final child = _account(childId, 'lea', childMaxAge: 10, guardians: [
      for (final user in users)
        if (guardianIds.contains(user.id))
          AccountRef(id: user.id, username: user.username),
    ]);
    users = [for (final user in users) user.id == childId ? child : user];
    return child;
  }

  @override
  Future<TitleChildren> getTitleChildren(int mediaId) async {
    titleReads++;
    return title ?? (throw Exception('hors ligne'));
  }

  @override
  Future<TitleChildren> setTitleForChild(int mediaId, int childId,
      {required ChildTitleMark? mark}) async {
    changes.add((mediaId, childId, mark));
    return title = TitleChildren(age: title?.age, children: [
      ChildAccess(
        id: childId,
        username: 'lea',
        added: mark == ChildTitleMark.added,
        hidden: mark == ChildTitleMark.hidden,
        visible: mark == ChildTitleMark.added || (mark == null && visibleByAge),
        canHide: true,
      ),
    ]);
  }
}

class _Auth extends AuthProvider {
  _Auth(super.api, this._me);

  final User _me;

  @override
  User? get currentUser => _me;
}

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

  Future<void> pump(
      WidgetTester tester, _Api api, User me, Widget child) async {
    final auth = _Auth(api, me);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ));
    await tester.pumpAndSettle();
  }

  group('le compte', () {
    test('ses parents et ses enfants survivent au profil gardé sur l’appareil',
        () {
      final user = User.fromJson(
          _account(3, 'lea', guardians: const [_tom], children: const [_lea])
              .toJson());
      expect(user.supportsGuardians, isTrue);
      expect(user.guardians.single.username, 'tom');
      expect(user.children.single.id, 3);
    });

    test('« Parents… » n’existe que pour un profil enfant, sur un serveur '
        'qui sait le faire', () {
      List<UserAction> actions(User user) =>
          UserAccountTile.actionsFor(user, isMe: false, viewerIsOwner: true);
      expect(actions(_account(3, 'lea', childMaxAge: 10)),
          contains(UserAction.guardians));
      expect(actions(_account(5, 'maman')),
          isNot(contains(UserAction.guardians)));
      expect(actions(_account(3, 'lea', childMaxAge: 10, supported: false)),
          isNot(contains(UserAction.guardians)));
    });
  });

  testWidgets('l’administrateur choisit les parents d’un profil enfant',
      (tester) async {
    final api = _Api(users: [
      _account(5, 'maman'),
      _account(3, 'lea', childMaxAge: 10),
      _account(4, 'tom', childMaxAge: 6),
    ]);
    await pump(tester, api, _account(5, 'maman'),
        const SingleChildScrollView(child: UsersSection()));

    Future<void> openDialog() async {
      await tester.tap(find.byTooltip('Actions pour lea'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parents…'));
      await tester.pumpAndSettle();
    }

    await openDialog();
    expect(find.text('Parents de lea'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget,
        reason: 'un profil enfant n’est jamais proposé comme parent');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(api.guardians, isEmpty, reason: 'rien ne part avant « Enregistrer »');

    await openDialog();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.guardians.single.$1, 3);
    expect(api.guardians.single.$2, {5});
    expect(NoticeBench.message, 'Parents de lea enregistrés.');
    expect(find.text('Profil enfant, jusqu’à 10 ans · géré par maman'),
        findsOneWidget);

    await openDialog();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(api.guardians.last.$2, isEmpty);
    expect(NoticeBench.message, 'lea n’a plus de parent.');
  });

  group('le menu d’une fiche', () {
    final show = Media(
      id: 7,
      type: MediaType.show,
      title: 'Dexter',
      duration: 0,
      createdAt: DateTime(2026),
    );
    Widget menu() => ChildTitleItems(
          media: show,
          builder: (items) => Center(child: DetailMoreButton(items: items)),
        );

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(HeroPill, 'Plus'));
      await tester.pumpAndSettle();
    }

    testWidgets('un parent ajoute la série à son enfant, puis la reprend',
        (tester) async {
      final api = _Api(
        title: const TitleChildren(
            age: 16, children: [ChildAccess(id: 3, username: 'lea')]),
      );
      await pump(
          tester, api, _account(5, 'maman', children: const [_lea]), menu());

      await open(tester);
      expect(find.text('Caché · Dès 16 ans'), findsOneWidget);
      await tester.tap(find.text('Ajouter à lea'));
      await tester.pumpAndSettle();
      expect(api.changes, [(7, 3, ChildTitleMark.added)]);
      expect(NoticeBench.message, 'Dexter : ajouté à lea');

      await open(tester);
      expect(find.text('Ajouté par un parent'), findsOneWidget);
      await tester.tap(find.text('Retirer de lea'));
      await tester.pumpAndSettle();
      expect(api.changes.last, (7, 3, null));
      expect(NoticeBench.message, 'Dexter : plus visible par lea');
    });

    testWidgets('un parent cache un titre de son âge, puis le rend',
        (tester) async {
      final api = _Api(
        title: const TitleChildren(age: 6, children: [
          ChildAccess(id: 3, username: 'lea', visible: true, canHide: true),
        ]),
      )..visibleByAge = true;
      await pump(
          tester, api, _account(5, 'maman', children: const [_lea]), menu());

      await open(tester);
      expect(find.text('Déjà visible à son âge'), findsOneWidget);
      await tester.tap(find.text('Cacher à lea'));
      await tester.pumpAndSettle();
      expect(api.changes, [(7, 3, ChildTitleMark.hidden)]);
      expect(NoticeBench.message, 'Dexter : caché à lea');

      await open(tester);
      expect(find.text('Caché par un parent'), findsOneWidget);
      await tester.tap(find.text('Ne plus cacher à lea'));
      await tester.pumpAndSettle();
      expect(api.changes.last, (7, 3, null));
      expect(NoticeBench.message, 'Dexter : visible par lea, à son âge');
    });

    testWidgets('en sélection seulement, la ligne dit pourquoi c’est caché',
        (tester) async {
      final api = _Api(
        title: const TitleChildren(age: 6, children: [
          ChildAccess(
              id: 3, username: 'lea', selectionOnly: true, canHide: true),
        ]),
      );
      await pump(
          tester, api, _account(5, 'maman', children: const [_lea]), menu());

      await open(tester);
      expect(find.text('Caché · sélection seulement'), findsOneWidget);
      expect(find.text('Ajouter à lea'), findsOneWidget);
    });

    testWidgets('un serveur d’avant « Cacher à » grise un titre de son âge',
        (tester) async {
      final api = _Api(
        title: const TitleChildren(age: 6, children: [
          ChildAccess(id: 3, username: 'lea', visible: true),
          ChildAccess(id: 4, username: 'tom'),
        ]),
      );
      await pump(tester, api,
          _account(5, 'maman', children: const [_lea, _tom]), menu());

      await open(tester);
      expect(find.text('Déjà visible à son âge'), findsOneWidget);
      await tester.tap(find.text('Ajouter à lea'));
      await tester.pumpAndSettle();
      expect(api.changes, isEmpty);
      await tester.tap(find.text('Ajouter à tom'));
      await tester.pumpAndSettle();
      expect(api.changes, [(7, 4, ChildTitleMark.added)]);
    });

    testWidgets('un serveur muet laisse la ligne', (tester) async {
      final api = _Api(title: null);
      await pump(
          tester, api, _account(5, 'maman', children: const [_lea]), menu());

      await open(tester);
      expect(find.text('Ajouter à lea'), findsOneWidget);
    });

    testWidgets('sans enfant, rien n’est demandé ni montré', (tester) async {
      final api = _Api();
      await pump(tester, api, _account(5, 'maman'), menu());

      expect(api.titleReads, 0);
      expect(find.widgetWithText(HeroPill, 'Plus'), findsNothing);
    });
  });
}
