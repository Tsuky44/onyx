import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/notification_settings.dart';
import 'package:onyx/models/user.dart';
import 'package:onyx/screens/settings/notifications/notice_settings_model.dart';
import 'package:onyx/screens/settings/pages/notification_groups_page.dart';
import 'package:onyx/screens/settings/pages/notifications_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La page « Notifications » et celle des groupes (ADR
/// 2026-12-25-fytroz-notifications-par-groupes).
Map<String, dynamic> _json(String name) =>
    jsonDecode(File('../contract/$name.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _kind(String kind, String category, int level,
        String title) =>
    {
      'kind': kind,
      'category': category,
      'level': level,
      'label': title,
      'channels': {'phone': level <= 2, 'desktop': level <= 2, 'bell': true},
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
  _kind('request_ready', 'requests', 1, 'Film prêt'),
  _kind('request_found', 'requests', 3, 'Version trouvée'),
  _kind('new_episode', 'series', 2, 'Nouvel épisode'),
];

class _Api extends ApiClient {
  bool supports = true;
  bool canAdjust = true;
  final saved = <PersonalNotices>[];
  final savedGroups = <NoticeGroup>[];
  PersonalNotices personal = const PersonalNotices();

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<bool> supportsNotificationCenter() async => supports;

  NotificationSettings _settings() => NotificationSettings.fromJson({
        ..._json('notification_settings'),
        'group': {
          'id': 2,
          'name': 'Enfants',
          'level': 2,
          'can_adjust': canAdjust,
        },
        'custom': personal.level != null || personal.overrides.isNotEmpty,
        'level': personal.level?.value ?? 2,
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
          level: NoticeLevel.balanced,
          isDefault: true,
          members: [10, 11]),
      NoticeGroup(
          id: 2, name: 'Famille', level: NoticeLevel.all, members: [12]),
    ],
    people: const [
      AccountRef(id: 10, username: 'camille'),
      AccountRef(id: 11, username: 'sacha'),
      AccountRef(id: 12, username: 'noa'),
    ],
    kinds: NoticeKind.listFromJson(_kinds),
  );

  @override
  Future<NoticeGroups> getNoticeGroups() async => groups;

  @override
  Future<NoticeGroups> saveNoticeGroup(NoticeGroup group) async {
    savedGroups.add(group);
    return groups = NoticeGroups(
      people: groups.people,
      kinds: groups.kinds,
      groups: [
        for (final other in groups.groups)
          if (other.id == group.id)
            group
          else
            other.copyWith(members: [
              for (final id in other.members)
                if (!group.members.contains(id)) id,
            ]),
      ],
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_Api> pump(WidgetTester tester, Widget page,
      {double width = 1300, _Api? api}) async {
    final fake = api ?? _Api();
    tester.view
      ..physicalSize = Size(width, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: fake,
      child: MaterialApp(
        home: Scaffold(
          body: SettingsLayout(
            isWide: width >= 900,
            openSection: (_) {},
            child: page,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('un niveau s’applique tout de suite, et se revient au groupe',
      (tester) async {
    final api = await pump(tester, const NotificationsPage());
    expect(find.text('Votre groupe : Enfants'), findsOneWidget);
    expect(find.text('Revenir au groupe'), findsNothing);
    expect(find.text('1 sur 2'), findsOneWidget);

    await tester.tap(find.text('Essentiel'));
    await tester.pump();
    expect(find.text('Vous avez changé des réglages pour vous seul'),
        findsOneWidget);
    await tester.pumpAndSettle();
    expect(api.saved.single.level, NoticeLevel.essential);
    expect(find.text('0 sur 1'), findsOneWidget);

    await tester.tap(find.text('Revenir au groupe'));
    await tester.pumpAndSettle();
    expect(api.saved.last.level, isNull);
    expect(api.saved.last.overrides, isEmpty);
    expect(find.text('Vous utilisez les réglages du groupe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un bouton ne change que son appareil, et l’aperçu le dit',
      (tester) async {
    final api = await pump(tester, const NotificationsPage());
    // Le film prêt se montre d'abord, avec son parcours et ses heures.
    expect(find.text('Film prêt !'), findsOneWidget);
    expect(find.text('20:41'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Film prêt, Téléphone'));
    await tester.pumpAndSettle();
    final channels = api.saved.single.overrides['request_ready']!;
    expect(channels.phone, isFalse);
    expect(channels.desktop, isTrue);
    expect(channels.bell, isTrue);
    expect(find.text('Avec ces réglages, elle n’arrive pas ici.'),
        findsOneWidget);

    await tester.tap(find.text('Ordinateur'));
    await tester.pumpAndSettle();
    expect(
        find.text('Avec ces réglages, elle n’arrive pas ici.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un groupe fermé ne laisse rien changer', (tester) async {
    final api = await pump(tester, const NotificationsPage(),
        api: _Api()..canAdjust = false);
    expect(
        find.text('Votre administrateur a choisi ces réglages pour vous'),
        findsOneWidget);
    await tester.tap(find.text('Tout'));
    await tester.tap(find.bySemanticsLabel('Film prêt, Cloche'));
    await tester.pumpAndSettle();
    expect(api.saved, isEmpty);
  });

  testWidgets('sur un téléphone, une famille puis une sorte ont leur page',
      (tester) async {
    final api = await pump(tester, const NotificationsPage(), width: 390);
    expect(tester.takeException(), isNull);
    // Trois niveaux de même largeur, et la phrase de celui qui est choisi.
    expect(find.text(NoticeLevel.balanced.hint), findsOneWidget);
    expect(find.text(NoticeLevel.all.hint), findsNothing);
    await tester.ensureVisible(find.text('Mes demandes'));
    await tester.tap(find.text('Mes demandes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Film prêt'));
    await tester.pumpAndSettle();
    expect(find.text('Ce que vous recevrez'), findsOneWidget);

    await tester.tap(find.widgetWithText(SettingsSwitchTile, 'Cloche'));
    await tester.pumpAndSettle();
    expect(api.saved.single.overrides['request_ready']!.bell, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un serveur plus ancien le dit au lieu de rester vide',
      (tester) async {
    await pump(tester, const NotificationsPage(),
        api: _Api()..supports = false);
    expect(find.textContaining('Votre serveur est trop ancien'),
        findsOneWidget);
  });

  testWidgets('mettre quelqu’un dans un groupe le sort de l’autre',
      (tester) async {
    final api = await pump(tester, const NotificationGroupsPage());
    expect(find.text('Tout le monde'), findsWidgets);
    expect(find.text('2 personnes, Équilibré'), findsOneWidget);

    await tester.tap(find.text('Famille'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('camille'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.single.id, 2);
    expect(api.savedGroups.single.members, [12, 10]);
    expect(find.text('1 personne, Équilibré'), findsOneWidget);
    expect(find.text('2 personnes, Tout'), findsOneWidget);

    // Sortir quelqu'un le rend au groupe par défaut, sans quitter l'écran.
    await tester.tap(find.byTooltip('Retirer noa du groupe'));
    await tester.pumpAndSettle();
    expect(api.savedGroups.last.id, 1);
    expect(api.savedGroups.last.members, [11, 12]);
    expect(find.widgetWithText(TextField, 'Famille'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
