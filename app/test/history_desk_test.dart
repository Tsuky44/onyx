import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/pages/activity_page.dart';
import 'package:onyx/screens/settings/widgets/admin/history_desk.dart';
import 'package:onyx/screens/settings/widgets/admin/history_feed.dart';
import 'package:onyx/screens/settings/widgets/admin/history_filter_bar.dart';
import 'package:onyx/screens/settings/widgets/admin/history_play_card.dart';
import 'package:onyx/screens/settings/widgets/history_tile.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/tv_mode.dart';

final _now = DateTime.now();
final _yesterday = DateTime(_now.year, _now.month, _now.day - 1, 20);

PlaybackHistoryEntry _film(int id, {int userId = 1, int? buffering}) =>
    PlaybackHistoryEntry(
      id: id,
      userId: userId,
      username: userId == 1 ? 'mathis' : 'lea',
      mediaId: id,
      mediaType: 'movie',
      title: 'Film $id',
      subtitle: '',
      showTitle: '',
      posterUrl: '',
      deviceName: 'Salon',
      client: 'Windows 1.4.0',
      playMethod: PlayMethod.direct,
      startedAt: _yesterday,
      endedAt: _yesterday.add(const Duration(minutes: 30)),
      watchedSeconds: 1500,
      positionSeconds: 1500,
      durationSeconds: 3000,
      bufferingEvents: buffering,
    );

PlaybackHistoryEntry _episode(int id) => PlaybackHistoryEntry(
      id: id,
      userId: 1,
      username: 'mathis',
      mediaId: id,
      showId: 9000,
      mediaType: 'episode',
      title: 'Episode $id',
      subtitle: 'S03E$id',
      showTitle: 'Bluey',
      posterUrl: '',
      deviceName: 'Salon',
      client: '',
      playMethod: PlayMethod.direct,
      startedAt: _yesterday,
      endedAt: _yesterday.add(const Duration(minutes: 7)),
      watchedSeconds: 420,
      positionSeconds: 420,
      durationSeconds: 420,
      bufferingEvents: id == 51 ? 2 : 0,
    );

typedef _Call = ({int limit, int? beforeId, int? userId, HistoryFilter? filter});

class _Api extends ApiClient {
  _Api(this.entries, {this.detailed = true});

  final List<PlaybackHistoryEntry> entries;
  final bool detailed;
  final List<_Call> calls = [];
  int titleCalls = 0;

  @override
  Future<bool> supportsHistoryDetails() async => detailed;

  @override
  Future<List<User>> getUsers() async => [
        User(id: 1, username: 'mathis', permissions: Permissions.all),
        User(id: 2, username: 'lea', permissions: Permissions.all),
      ];

  @override
  Future<List<PlaybackHistoryEntry>> getPlaybackHistory({
    int limit = 50,
    int? beforeId,
    int? userId,
    HistoryFilter? filter,
  }) async {
    calls.add((
      limit: limit,
      beforeId: beforeId,
      userId: userId,
      filter: filter,
    ));
    return entries
        .where((e) => beforeId == null || e.id < beforeId)
        .where((e) => userId == null || e.userId == userId)
        .where((e) => !(filter?.issues ?? false) || e.hasIssue)
        .where((e) => filter == null || e.headline.contains(filter.query))
        .take(limit)
        .toList();
  }

  @override
  Future<HistoryFacets> getHistoryFacets(HistoryFilter filter) async =>
      const HistoryFacets(devices: ['Salon', 'Bureau'], issues: 1);

  @override
  Future<HistoryTitleStats> getHistoryTitleStats(int historyId) async {
    titleCalls++;
    return const HistoryTitleStats(users: 3, plays: 61, watchedSeconds: 28080);
  }

  @override
  Future<PlaybackLogs> getPlaybackLogs(int historyId) async =>
      PlaybackLogs.empty;

  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      throw Exception('pas de fiche dans ce test');
}

/// L'Historique d'un écran de bureau : la fiche d'une lecture à gauche, la
/// liste à droite, et les filtres qui ne quittent jamais l'écran.
void main() {
  Future<void> pump(
    WidgetTester tester,
    _Api api, {
    Size size = const Size(1600, 960),
    bool wide = true,
    bool tv = false,
    Widget page = const ActivityPage(),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: MaterialApp(
        home: TvScope(
          isTv: tv,
          child: Scaffold(
            body: SettingsLayout(
              isWide: wide,
              openSection: (_) {},
              child: page,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder inFeed(String text) =>
      find.descendant(of: find.byType(HistoryFeed), matching: find.text(text));

  PlaybackHistoryEntry shown(WidgetTester tester) =>
      tester.widget<HistoryPlayCard>(find.byType(HistoryPlayCard)).entry;

  ScrollController feedScroll(WidgetTester tester) =>
      tester.widget<HistoryFeed>(find.byType(HistoryFeed)).controller;

  testWidgets('les deux volets prennent tout l’écran et finissent ensemble',
      (tester) async {
    await pump(tester, _Api([for (var id = 40; id > 0; id--) _film(id)]));

    final card = tester.getRect(find.byType(HistoryPlayCard));
    final feed = tester.getRect(find.byType(HistoryFeed));
    expect(card.left, 20);
    expect(feed.right, 1580);
    expect(card.top, feed.top);
    expect(card.bottom, feed.bottom);
    expect(card.bottom, 940);
    expect(tester.takeException(), isNull);
  });

  testWidgets('descendre garde les filtres, le jour et la fiche à l’écran',
      (tester) async {
    await pump(tester, _Api([for (var id = 40; id > 0; id--) _film(id)]));
    final filters = tester.getRect(find.byType(HistoryFilterBar));
    final card = tester.getRect(find.byType(HistoryPlayCard));
    final day = tester.getRect(inFeed('Hier'));

    await tester.drag(find.byType(HistoryFeed), const Offset(0, -900));
    await tester.pumpAndSettle();

    expect(inFeed('Film 40'), findsNothing);
    expect(tester.getRect(find.byType(HistoryFilterBar)), filters);
    expect(tester.getRect(find.byType(HistoryPlayCard)), card);
    expect(tester.getRect(inFeed('Hier')), day);
  });

  testWidgets('choisir une lecture ouvre sa fiche, avec les chiffres du titre',
      (tester) async {
    final api = _Api([_film(2), _film(1, userId: 2)]);
    await pump(tester, api);
    expect(shown(tester).id, 2);

    await tester.tap(inFeed('Film 1'));
    await tester.pumpAndSettle();

    expect(shown(tester).id, 1);
    expect(find.text('3 comptes'), findsOneWidget);
    expect(find.text('61 lectures'), findsOneWidget);
    expect(api.titleCalls, 2);
  });

  testWidgets('ouvrir le titre puis revenir retrouve la page telle quelle',
      (tester) async {
    final opened = <int>[];
    final api = _Api([for (var id = 40; id > 0; id--) _film(id)]);
    await pump(
      tester,
      api,
      page: HistoryDesk(openTitle: (context, entry) {
        opened.add(entry.titleId);
        Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('La fiche'))));
      }),
    );
    await tester.tap(find.descendant(
        of: find.byType(HistoryFilterBar), matching: find.text('mathis')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(HistoryFeed), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(inFeed('Film 30'));
    await tester.pumpAndSettle();
    final offset = feedScroll(tester).offset;
    final calls = api.calls.length;
    expect(offset, greaterThan(0));

    await tester.tap(find.text('Ouvrir le film'));
    await tester.pumpAndSettle();
    expect(opened, [30]);
    expect(find.text('La fiche'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    expect(feedScroll(tester).offset, offset);
    expect(shown(tester).id, 30);
    expect(
        tester
            .widget<HistoryFilterBar>(find.byType(HistoryFilterBar))
            .filter
            .userId,
        1);
    expect(api.calls, hasLength(calls));
  });

  testWidgets('les épisodes d’affilée se replient et se déplient',
      (tester) async {
    await pump(tester, _Api([
      _film(80),
      for (var id = 60; id > 48; id--) _episode(id),
    ]));
    // 12 épisodes : la ligne de la suite, et rien d'autre.
    expect(find.textContaining('12 épisodes d’affilée'), findsOneWidget);
    expect(find.text('1 à problème'), findsOneWidget);
    expect(inFeed('Episode 60'), findsNothing);

    await tester.tap(inFeed('Bluey'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(HistoryFeed), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(inFeed('Episode 53'), findsOneWidget);
    expect(inFeed('Episode 52'), findsNothing);

    await tester.tap(find.text('Afficher les 4 autres épisodes'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(HistoryFeed), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(inFeed('Episode 49'), findsOneWidget);
  });

  testWidgets('« À problème » montre chaque lecture, hors de sa suite',
      (tester) async {
    final api = _Api([for (var id = 60; id > 48; id--) _episode(id)]);
    await pump(tester, api);

    await tester.tap(find.text('À problème · 1'));
    await tester.pumpAndSettle();

    expect(api.calls.last.filter!.issues, isTrue);
    expect(find.textContaining('d’affilée'), findsNothing);
    expect(shown(tester).id, 51);
    expect(inFeed('2 mises en tampon'), findsOneWidget);
  });

  testWidgets('chercher attend la fin de la frappe', (tester) async {
    final api = _Api([_film(12), _film(3)]);
    await pump(tester, api);
    final before = api.calls.length;

    await tester.enterText(find.byType(TextField), 'Film');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'Film 3');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(api.calls, hasLength(before + 1));
    expect(api.calls.last.filter!.query, 'Film 3');
    expect(inFeed('Film 12'), findsNothing);
  });

  testWidgets('la suite se charge en descendant', (tester) async {
    final api = _Api([for (var id = 130; id > 0; id--) _film(id)]);
    await pump(tester, api);
    expect(api.calls, hasLength(1));
    // Le jour continue peut-être sur la page suivante : pas de total.
    expect(find.textContaining('100 lectures'), findsNothing);

    feedScroll(tester)
        .jumpTo(feedScroll(tester).position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(api.calls, hasLength(2));
    expect(api.calls.last.beforeId, 31);
    expect(inFeed('130 lectures · 54 h 10'), findsOneWidget);
  });

  testWidgets('une semaine vide propose tout l’historique', (tester) async {
    final api = _Api(const []);
    await pump(tester, api);
    expect(find.text('Aucune lecture sur cette période.'), findsOneWidget);

    await tester.tap(find.text('Voir tout l’historique'));
    await tester.pumpAndSettle();

    expect(api.calls.last.filter!.period, HistoryPeriod.all);
  });

  testWidgets('un serveur d’avant ne garde que le filtre par compte',
      (tester) async {
    final api = _Api([_film(2), _film(1, userId: 2)], detailed: false);
    await pump(tester, api);

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Méthode'), findsNothing);
    expect(api.calls.single.filter, isNull);
    expect(api.titleCalls, 0);

    await tester.tap(find.descendant(
        of: find.byType(HistoryFilterBar), matching: find.text('lea')));
    await tester.pumpAndSettle();
    expect(api.calls.last.userId, 2);
    expect(shown(tester).id, 1);
  });

  testWidgets('une fenêtre moyenne garde les deux volets sans déborder',
      (tester) async {
    await pump(
      tester,
      _Api([
        _film(80, buffering: 2),
        for (var id = 60; id > 48; id--) _episode(id),
      ]),
      size: const Size(980, 640),
    );

    expect(find.byType(HistoryPlayCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, wide, tv) in [
    ('un téléphone', const Size(420, 900), false, false),
    ('un téléviseur', const Size(1600, 900), true, true),
  ]) {
    testWidgets('sur $label, la liste de toujours', (tester) async {
      await pump(tester, _Api([_film(2), _film(1)]),
          size: size, wide: wide, tv: tv);

      expect(find.byType(HistoryDesk), findsNothing);
      expect(find.byType(HistoryTile), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }
}
