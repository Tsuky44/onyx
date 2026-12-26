import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/notification_settings.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/notifications/notice_group_parts.dart';
import 'package:onyx/screens/settings/notifications/notice_group_phone.dart';
import 'package:onyx/screens/settings/notifications/notice_mock.dart';
import 'package:onyx/screens/settings/notifications/notice_settings_model.dart';
import 'package:onyx/screens/settings/pages/my_notifications_page.dart';
import 'package:onyx/screens/settings/pages/notification_groups_page.dart';
import 'package:onyx/screens/settings/settings_categories.dart';
import 'package:onyx/screens/settings/settings_sections.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les groupes de notifications et ce que chaque compte règle pour lui (ADR
/// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
Map<String, dynamic> _json(String name) =>
    jsonDecode(File('../contract/$name.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _kind(
        String kind, String category, bool on, String title) =>
    {
      'kind': kind,
      'category': category,
      'label': title,
      'on': on,
      'sample': {
        'kind': kind,
        'title': '$title !',
        'body': 'Un exemple de $title',
        'media_type': 'movie',
        'steps': [
          {'label': 'Demandée', 'at': '20:41', 'state': 'done'},
        ],
      },
    };

final _kinds = [
  _kind('request_ready', 'requests', true, 'Film prêt'),
  _kind('request_found', 'requests', false, 'Version trouvée'),
  _kind('new_episode', 'series', true, 'Nouvel épisode'),
];

class _Api extends ApiClient {
  bool supports = true;
  final saved = <PersonalNotices>[];
  final savedGroups = <NoticeGroup>[];
  final created = <NoticeGroup>[];
  PersonalNotices personal = const PersonalNotices();

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<bool> supportsNotificationKinds() async => supports;

  NotificationSettings _settings() => NotificationSettings.fromJson({
        ..._json('notification_settings'),
        'group': {'id': 2, 'name': 'Enfants', 'can_adjust': false},
        'personal': personal.toJson(),
        'devices': <Object?>[],
        'kinds': _kinds,
      });

  @override
  Future<NotificationSettings> getNotificationSettings() async => _settings();

  @override
  Future<NotificationSettings> saveNotificationSettings(
      PersonalNotices personal) async {
    saved.add(personal);
    this.personal = personal;
    return _settings();
  }

  NoticeGroups groups = NoticeGroups(
    groups: const [
      NoticeGroup(
        id: 1,
        name: '',
        kinds: {
          'request_ready': true,
          'request_found': false,
          'new_episode': true,
        },
        isDefault: true,
        members: [10, 11],
      ),
      NoticeGroup(
        id: 2,
        name: 'Famille',
        kinds: {
          'request_ready': true,
          'request_found': false,
          'new_episode': false,
        },
        members: [12],
      ),
    ],
    people: const [
      AccountRef(id: 10, username: 'camille'),
      AccountRef(id: 11, username: 'sacha'),
      AccountRef(id: 12, username: 'noa'),
    ],
    kinds: NoticeKind.listFromJson(_kinds),
  );

  NoticeGroups _answer(List<NoticeGroup> list) => groups = NoticeGroups(
      people: groups.people, kinds: groups.kinds, groups: list);

  @override
  Future<NoticeGroups> getNoticeGroups() async => groups;

  @override
  Future<NoticeGroups> saveNoticeGroup(NoticeGroup group) async {
    savedGroups.add(group);
    return _answer([
      for (final other in groups.groups)
        if (other.id == group.id)
          group
        else
          other.copyWith(members: [
            for (final id in other.members)
              if (!group.members.contains(id)) id,
          ]),
    ]);
  }

  @override
  Future<NoticeGroups> createNoticeGroup(NoticeGroup group) async {
    created.add(group);
    return _answer([
      ...groups.groups,
      NoticeGroup(id: 3, name: group.name, kinds: group.kinds),
    ]);
  }

  @override
  Future<NoticeGroups> deleteNoticeGroup(int id) async => _answer([
        for (final group in groups.groups)
          if (group.id != id) group,
      ]);
}

class _Auth extends AuthProvider {
  _Auth(super.api, this._permissions);

  final Permissions _permissions;

  @override
  Permissions get permissions => _permissions;
}

Finder _check(String label) => find.byWidgetPredicate(
    (widget) => widget is NoticeCheck && widget.label == label);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NoticeCenter.instance = NoticeCenter();
  });

  Future<_Api> pump(
    WidgetTester tester,
    Widget page, {
    double width = 1300,
    _Api? api,
    Permissions permissions = const Permissions(),
    void Function(String section)? openSection,
  }) async {
    final fake = api ?? _Api();
    tester.view
      ..physicalSize = Size(width, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: fake),
        ChangeNotifierProvider<AuthProvider>.value(
            value: _Auth(fake, permissions)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SettingsLayout(
            isWide: width >= 900,
            openSection: openSection ?? (_) {},
            child: page,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return fake;
  }

  const page = NotificationGroupsPage();

  test('Notifications est dans l’administration, pour qui gère les comptes',
      () {
    Iterable<SettingsCategory> of(Permissions permissions) =>
        settingsCategoriesFor(permissions)
            .where((c) => c.opens(SettingsSections.notifications));
    expect(of(const Permissions(manageUsers: true)).single.admin, isTrue);
    expect(of(const Permissions()), isEmpty);
    // L'ancien onglet d'Utilisateurs ouvre la même page.
    expect(
        settingsCategoriesFor(const Permissions(manageUsers: true))
            .singleWhere(
                (c) => c.opens(SettingsSections.notificationGroups))
            .id,
        SettingsSections.notifications);
  });

  testWidgets('cocher une notification la met dans le groupe affiché',
      (tester) async {
    final api = await pump(tester, page);
    expect(find.text('2 comptes, 2 notifications, groupe par défaut'),
        findsOneWidget);
    // Le film prêt se montre d'abord, avec son parcours et ses heures.
    expect(find.text('Film prêt !'), findsOneWidget);
    expect(find.text('20:41'), findsOneWidget);

    await tester.tap(_check('Version trouvée'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.single.id, 1);
    expect(api.savedGroups.single.kinds['request_found'], isTrue);
    expect(find.text('2 comptes, 3 notifications, groupe par défaut'),
        findsOneWidget);
    // Elle est aussi celle de l'aperçu.
    expect(find.text('Version trouvée !'), findsOneWidget);

    await tester.tap(find.text('Tout décocher'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.last.kinds, {
      'request_ready': false,
      'request_found': false,
      'new_episode': true,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('le nom du serveur est éteint au départ et se choisit par groupe',
      (tester) async {
    for (final width in [1300.0, 390.0]) {
      final api = _Api();
      NoticeGroup withName(NoticeGroup group) =>
          group.copyWith(nameServer: false);
      api._answer([for (final group in api.groups.groups) withName(group)]);
      await pump(tester, page, width: width, api: api);
      await tester.tap(find.text('Famille'));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(
          SettingsSwitchTile, 'Afficher le nom du serveur');
      expect(tester.widget<SettingsSwitchTile>(tile).value, isFalse);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(api.savedGroups.single.id, 2);
      expect(api.savedGroups.single.toJson()['name_server'], isTrue);
      expect(tester.widget<SettingsSwitchTile>(tile).value, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('un serveur qui ne garde pas ce choix ne le propose pas',
      (tester) async {
    await pump(tester, page);
    expect(find.text('Afficher le nom du serveur'), findsNothing);
    expect(const NoticeGroup(id: 1, name: '').toJson(),
        isNot(contains('name_server')));
  });

  testWidgets('montrer une notification ne la coche pas', (tester) async {
    final api = await pump(tester, page);
    await tester.tap(find.text('Version trouvée'));
    await tester.pumpAndSettle();
    expect(find.text('Version trouvée !'), findsOneWidget);
    expect(api.savedGroups, isEmpty);
  });

  testWidgets('mettre quelqu’un dans un groupe le sort de l’autre',
      (tester) async {
    final api = await pump(tester, page);
    await tester.tap(find.text('Famille'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comptes'));
    await tester.pumpAndSettle();
    expect(find.text('Dans Tout le monde'), findsNWidgets(2));

    await tester.tap(find.bySemanticsLabel('Ajouter, camille'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.single.id, 2);
    expect(api.savedGroups.single.members, [12, 10]);
    expect(find.text('2 comptes, 1 notification'), findsOneWidget);

    // Sortir quelqu'un le rend au groupe par défaut, sans quitter l'écran.
    await tester.tap(find.bySemanticsLabel('Retirer, noa'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.last.id, 1);
    expect(api.savedGroups.last.members, [11, 12]);
    expect(find.text('1 compte, 1 notification'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un groupe neuf est vide et se nomme tout de suite',
      (tester) async {
    final api = await pump(tester, page);
    await tester.tap(find.byTooltip('Nouveau groupe'));
    await tester.pumpAndSettle();
    expect(api.created.single.kinds.values, everyElement(isFalse));
    expect(api.created.single.members, isEmpty);

    await tester.enterText(find.byType(TextField), 'Parents');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(api.savedGroups.single.name, 'Parents');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Aucun compte, 0 notifications'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dupliquer garde les notifications, pas les comptes',
      (tester) async {
    final api = await pump(tester, page);
    await tester.tap(find.byTooltip('Plus d’actions'));
    await tester.pumpAndSettle();
    // Le groupe par défaut ne se supprime pas : les comptes sans groupe y vont.
    expect(find.text('Supprimer'), findsNothing);
    await tester.tap(find.text('Dupliquer'));
    await tester.pumpAndSettle();
    expect(api.created.single.name, 'Tout le monde (copie)');
    expect(api.created.single.kinds, api.groups.groups.first.kinds);
    expect(api.created.single.members, isEmpty);
  });

  testWidgets('« Tester » montre la carte de l’app sur un ordinateur',
      (tester) async {
    await pump(tester, page);
    await tester.tap(find.text('Tester'));
    await tester.pump();
    expect(NoticeCenter.instance.flight?.notice.message, 'Film prêt !');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('à toutes les largeurs, rien ne déborde', (tester) async {
    for (final width in [320.0, 390.0, 640.0, 900.0, 1100.0, 1700.0]) {
      await pump(tester, page, width: width);
      expect(tester.takeException(), isNull, reason: '$width');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('sur un téléphone, le bouton flottant essaie la notification',
      (tester) async {
    final api = await pump(tester, page, width: 390);
    expect(find.text('Par défaut'), findsOneWidget);
    await tester.tap(find.text('Famille'));
    await tester.pumpAndSettle();
    expect(find.byType(NoticeGroupScreen), findsOneWidget);
    expect(find.text('1 sur 3'), findsOneWidget);
    // Aucune notification posée dans la page.
    expect(find.byType(NoticeMock), findsNothing);

    await tester.tap(find.text('Version trouvée'));
    await tester.pumpAndSettle();
    expect(api.savedGroups, isEmpty);
    await tester.tap(find.bySemanticsLabel('Tester « Version trouvée »'));
    await tester.pumpAndSettle();
    expect(find.text('Version trouvée !'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(NoticeMock)).dy, lessThan(40));

    await tester.tap(find.byType(NoticeMock));
    await tester.pumpAndSettle();
    expect(find.text('20:41'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.byType(NoticeMock), findsNothing);

    await tester.tap(find.text('Tout'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.single.kinds.values, everyElement(isTrue));
    expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('sur un téléphone, supprimer un groupe revient à la liste',
      (tester) async {
    final api = await pump(tester, page, width: 390);
    await tester.tap(find.text('Famille'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Plus d’actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();
    expect(api.groups.groups.map((group) => group.id), [1]);
    expect(find.byType(NoticeGroupScreen), findsNothing);
    expect(find.text('Tout le monde'), findsOneWidget);
  });

  testWidgets('chacun règle le moment, son groupe choisit les notifications',
      (tester) async {
    final api = await pump(tester, const MyNotificationsPage(), width: 390);
    expect(find.textContaining('Votre groupe : Enfants'), findsOneWidget);
    expect(find.text('Film prêt'), findsOneWidget);
    expect(find.text('Version trouvée'), findsNothing);
    expect(find.text('Régler les groupes'), findsNothing);

    await tester.tap(find.text('Pas pendant un film'));
    await tester.pumpAndSettle();
    expect(api.saved.single.notDuringFilm,
        isNot(const PersonalNotices().notDuringFilm));
    expect(tester.takeException(), isNull);
  });

  testWidgets('qui gère les comptes va de ses notifications aux groupes',
      (tester) async {
    final opened = <String>[];
    await pump(tester, const MyNotificationsPage(inSettings: true),
        permissions: const Permissions(manageUsers: true),
        openSection: opened.add);
    await tester.tap(find.text('Régler les groupes'));
    expect(opened, [SettingsSections.notifications]);
  });

  testWidgets('un serveur plus ancien le dit au lieu de rester vide',
      (tester) async {
    for (final page in const [page, MyNotificationsPage()]) {
      await pump(tester, page, api: _Api()..supports = false);
      expect(find.textContaining('Votre serveur est trop ancien'),
          findsOneWidget);
    }
  });

  test('deux groupes changés d’affilée partent tous les deux', () async {
    final sent = <String>[];
    var done = 0;
    final saves = LatestSave<(int, String)>(
      save: (value) async => sent.add(value.$2),
      keyOf: (value) => value.$1,
      onSaved: () => done++,
      onError: (error) => fail('$error'),
    );
    saves
      ..push((1, 'a'))
      ..push((2, 'b'))
      ..push((1, 'c'))
      ..push((1, 'd'));
    await pumpEventQueue();
    expect(sent, ['a', 'b', 'd']);
    expect(done, 1);
  });
}
