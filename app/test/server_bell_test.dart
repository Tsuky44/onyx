import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/server_notice.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/notices/notice.dart';
import 'package:onyx/services/notices/notice_history_store.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:onyx/services/notices/server_bell_feed.dart';
import 'package:onyx/services/push/live_downloads.dart';
import 'package:onyx/widgets/global/notices/notice_panel.dart';

/// La cloche partagée entre les appareils d'un compte (ADR
/// 2026-12-25-fytroz-notifications-par-groupes).
class _Api extends ApiClient {
  final read = <List<int>>[];
  final live = <(String, String)>[];
  final _forever = Completer<ServerBell>();

  @override
  String? get accountId => 'maison';

  @override
  Future<bool> supportsNotificationCenter() async => true;

  @override
  Future<bool> supportsLiveDownloads() async => true;

  @override
  Future<ServerBell> getServerBell({int? after, CancelToken? cancelToken}) =>
      after == null
          ? Future.value(const ServerBell(revision: 1, items: []))
          : _forever.future;

  @override
  Future<void> markNoticesRead([List<int> ids = const []]) async => read.add(ids);

  @override
  Future<void> saveLiveActivity(String accountId,
          {required String endpoint}) async =>
      live.add((accountId, endpoint));
}

ServerNotice _notice(
  int id,
  String kind,
  String title, {
  String category = 'requests',
  bool read = false,
  bool alert = true,
  bool quiet = false,
  int? progress,
  int minutesAgo = 5,
  List<Map<String, String>> actions = const [],
}) =>
    ServerNotice.fromJson({
      'id': id,
      'kind': kind,
      'category': category,
      'thread': 'request:movie:$id',
      'title': title,
      'body': 'Le texte de $title',
      'media_type': 'movie',
      'media_title': 'Les Marées noires',
      'tmdb_id': id,
      'route': 'title',
      'steps': [
        {'label': 'Demandée', 'at': '20:41', 'state': 'done'},
        {'label': 'Prête', 'state': 'todo'},
      ],
      'progress': progress,
      'actions': actions,
      'at': DateTime.now()
          .subtract(Duration(minutes: minutesAgo))
          .toUtc()
          .toIso8601String(),
      'read': read,
      'alert': alert,
      'quiet': quiet,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NoticeCenter center;
  late _Api api;
  late ServerBellFeed feed;

  setUp(() async {
    center = NoticeCenter(
      playerOpen: ValueNotifier(false),
      store: MemoryNoticeHistoryStore(),
    );
    NoticeCenter.instance = center;
    api = _Api();
    feed = ServerBellFeed(announces: true)..use(api, 'maison');
    await pumpEventQueue();
  });

  tearDown(() {
    feed.dispose();
    center.dispose();
  });

  test('seule une nouvelle s’annonce, et une seule fois', () {
    expect(feed.supported, isTrue);
    feed.receive(ServerBell(revision: 2, items: [
      _notice(1, 'request_progress', 'Prêt dans 9 min',
          progress: 40, quiet: true),
      _notice(2, 'new_episode', 'Déjà lue', read: true),
      _notice(3, 'list_arrival', 'Cloche seule', alert: false),
    ]));
    expect(center.flight, isNull);

    final ready = _notice(1, 'request_ready', 'Les Marées noires est prêt');
    feed.receive(ServerBell(revision: 3, items: [ready]));
    expect(center.flight?.notice.message, 'Les Marées noires est prêt');
    // La cloche de l'appareil ne la garde pas : elle est dans l'autre.
    expect(center.history, isEmpty);

    center.flightLanded(center.flight!.id);
    feed.receive(ServerBell(revision: 4, items: [ready]));
    expect(center.flight, isNull);
  });

  test('lire répond tout de suite, et n’envoie que le nécessaire', () async {
    feed.receive(ServerBell(revision: 2, items: [
      _notice(1, 'request_ready', 'Un'),
      _notice(2, 'request_ready', 'Deux', read: true),
    ]));
    final done = feed.markRead([1, 2]);
    expect(feed.unread, 0);
    await done;
    await feed.markRead([1]);
    expect(api.read, [
      [1]
    ]);
  });

  test('changer de compte vide la cloche de l’autre', () {
    feed.receive(
        ServerBell(revision: 2, items: [_notice(1, 'request_ready', 'Un')]));
    feed.use(null, null);
    expect(feed.items, isEmpty);
    expect(feed.supported, isFalse);
  });

  testWidgets('le panneau trie, filtre, déplie et marque lu', (tester) async {
    tester.view
      ..physicalSize = const Size(700, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    center.announce(const Notice(message: 'Salon TV ne répond plus'));
    feed.receive(ServerBell(revision: 2, items: [
      _notice(1, 'request_ready', 'Film prêt',
          actions: [
            {'id': 'watch', 'label': 'Regarder'}
          ],
          minutesAgo: 1),
      _notice(2, 'new_episode', 'Épisode sorti',
          category: 'series', minutesAgo: 60 * 30),
    ]));
    NoticePanelChoice? choice;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ListenableBuilder(
            listenable: Listenable.merge([center, feed]),
            builder: (context, _) => NoticePanel(
              center: center,
              feed: feed,
              scale: 1,
              onChoice: (value) => choice = value,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Film prêt'), findsOneWidget);
    expect(find.text('Salon TV ne répond plus'), findsOneWidget);
    expect(find.text('Aujourd’hui'), findsOneWidget);

    await tester.tap(find.text('Séries'));
    await tester.pumpAndSettle();
    expect(find.text('Film prêt'), findsNothing);
    expect(find.text('Épisode sorti'), findsOneWidget);
    await tester.tap(find.text('Toutes'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Film prêt'));
    await tester.pumpAndSettle();
    expect(find.text('20:41'), findsOneWidget);
    await tester.tap(find.text('Regarder').first);
    expect(choice, isA<NoticePanelOpen>());
    expect((choice! as NoticePanelOpen).action, 'watch');

    await tester.tap(find.text('Tout marquer comme lu'));
    await tester.pumpAndSettle();
    expect(feed.unread, 0);
    expect(center.unread, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sur un téléphone, le titre de la cloche tient sur une ligne',
      (tester) async {
    tester.view
      ..physicalSize = const Size(375, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    feed.receive(
        ServerBell(revision: 2, items: [_notice(1, 'request_ready', 'Un')]));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NoticePanel(
            center: center, feed: feed, scale: 1, onChoice: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tout lire'), findsOneWidget);
    expect(tester.getSize(find.text('Notifications')).height, lessThan(36));
  });

  test('les téléchargements sont suivis sur une carte, puis rangés', () async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('onyx/push');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'startLive' &&
              calls.where((c) => c.method == 'startLive').length == 1
          ? 'https://push.test/v1/push/abc'
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    LiveDownloads(api, feed).follow();
    feed.receive(ServerBell(revision: 2, items: [
      _notice(1, 'request_progress', 'Prêt dans 9 min', progress: 64),
      _notice(2, 'request_ready', 'Déjà prêt'),
      _notice(3, 'request_importing', 'Dernière étape'),
    ]));
    await pumpEventQueue();
    final start = calls.firstWhere((call) => call.method == 'startLive');
    final downloads = (start.arguments as Map)['downloads'] as List;
    expect(downloads, hasLength(2));
    expect((downloads.first as Map)['title'], 'Les Marées noires');
    expect((downloads.first as Map)['progress'], 64);
    expect((downloads.first as Map)['step'], 'download');
    expect((downloads.last as Map)['step'], 'import');
    expect(api.live, [('maison', 'https://push.test/v1/push/abc')]);

    // « Disponible » reste sur la carte le temps d'être lu.
    calls.clear();
    feed.receive(ServerBell(revision: 3, items: [
      _notice(1, 'request_ready', 'C’est prêt', minutesAgo: 0),
    ]));
    await pumpEventQueue();
    expect(calls, isEmpty);

    feed.receive(ServerBell(
        revision: 4, items: [_notice(1, 'request_ready', 'C’est prêt')]));
    await pumpEventQueue();
    expect(calls.last.method, 'clearLive');
    expect(api.live, hasLength(1));
  });
}
