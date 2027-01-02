import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/l10n/app_language.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/screens/settings/pages/dashboard_page.dart';
import 'package:onyx/screens/settings/widgets/admin/online_now_section.dart';
import 'package:onyx/screens/settings/widgets/admin/overview_tiles.dart';
import 'package:onyx/screens/settings/widgets/admin/visits_section.dart';
import 'package:onyx/screens/settings/widgets/admin/week_section.dart';
import 'package:onyx/screens/settings/widgets/now_playing_card.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/live_activity_watch.dart';
import 'package:onyx/theme/app_theme.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

OnlineApp _app(String id, String name,
        {int user = 1, Duration open = const Duration(minutes: 12)}) =>
    OnlineApp(
      sessionId: id,
      userId: user,
      username: name,
      avatar: '',
      deviceName: 'Appareil très long du salon de $name',
      client: 'Android TV 1.4.2',
      isLocal: true,
      isCurrent: false,
      open: open,
    );

AppVisit _visit(int id, String name, DateTime at,
        {bool online = false, bool fresh = false}) =>
    AppVisit(
      id: id,
      userId: id,
      username: name,
      avatar: '',
      deviceName: 'TV $id',
      client: 'Android TV 1.4.2',
      isLocal: false,
      newSession: fresh,
      startedAt: at,
      lastSeenAt: at.add(const Duration(minutes: 34)),
      online: online,
    );

NowPlayingSession _play(String id, String name, {bool paused = false}) =>
    NowPlayingSession(
      sessionId: id,
      userId: 1,
      username: name,
      deviceName: 'Télé du salon',
      client: 'Android TV 1.4.2',
      address: '',
      isLocal: true,
      mediaId: 7,
      mediaType: 'episode',
      title: 'La ligne de crête',
      subtitle: 'S02E05',
      showTitle: 'Une série au titre vraiment très long qui déborde',
      posterUrl: '',
      positionSeconds: 2003,
      durationSeconds: 3120,
      paused: paused,
      playMethod: PlayMethod.transcode,
      quality: '4K HDR',
      startedAt: DateTime.now().subtract(const Duration(minutes: 81)),
      watchedSeconds: 2000,
      live: LivePosition(
        position: const Duration(seconds: 2003),
        rate: paused ? 0 : 1,
        jump: 1,
      ),
    );

class _Api extends ApiClient {
  List<NowPlayingSession> sessions = [];

  /// Null : un serveur qui ne dit pas qui est en ligne.
  List<OnlineApp>? online = [];
  List<AppVisit> visits = [];
  int visitCalls = 0;
  int activityCalls = 0;
  int plays = 7;
  int _revision = 0;
  Completer<LiveActivity>? _held;

  LiveActivity get _answer => LiveActivity(
        revision: '$_revision',
        hold: const Duration(seconds: 10),
        sessions: sessions,
        online: online,
      );

  void changed() {
    _revision++;
    final held = _held;
    if (held != null && !held.isCompleted) held.complete(_answer);
    _held = null;
  }

  @override
  String get baseUrl => 'http://maison.local';

  @override
  Future<bool> supportsLiveActivity() async => true;

  @override
  Future<List<NowPlayingSession>> getNowPlaying() async => sessions;

  @override
  Future<LiveActivity> pollLiveActivity(
      {String? since, CancelToken? cancelToken}) {
    if (since != '$_revision') return Future.value(_answer);
    final held = _held = Completer<LiveActivity>();
    final hold = Timer(_answer.hold, () {
      if (!held.isCompleted) held.complete(_answer);
    });
    cancelToken?.whenCancel.then((_) {
      if (!held.isCompleted) held.completeError(StateError('annulée'));
    });
    return held.future.whenComplete(hold.cancel);
  }

  @override
  Future<List<AppVisit>> getAppVisits({int limit = 20}) async {
    visitCalls++;
    return visits.take(limit).toList();
  }

  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      throw StateError('pas de fiche');

  @override
  Future<ServerInfo> getServerInfo() async => ServerInfo.fromJson({
        'started_at': '2026-12-20T08:00:00Z',
        'uptime_seconds': 1100000,
        'go_version': 'go1.25',
        'os': 'linux',
        'arch': 'amd64',
        'cpus': 16,
        'cpu_usage': 0.24,
        'memory_bytes': 90000000,
        'database_bytes': 40000000,
        'users': 13,
        'active_devices': 9,
        'library': {
          'movies': 480,
          'shows': 271,
          'episodes': 9120,
          'total_bytes': 34200000000000,
          'duration_seconds': 30121200,
        },
      });

  @override
  Future<List<PlaybackHistoryEntry>> getPlaybackHistory(
      {int limit = 50,
      int? beforeId,
      int? userId,
      HistoryFilter? filter}) async {
    activityCalls++;
    return [
      PlaybackHistoryEntry.fromJson({
        'id': 1,
        'user_id': 2,
        'username': 'lea',
        'title': 'Le film d’hier soir',
        'media_type': 'movie',
        'started_at': '2026-12-20T20:00:00Z',
        'ended_at': '2026-12-20T22:00:00Z',
      }),
    ];
  }

  @override
  Future<PlaybackStats> getPlaybackStats({int days = 30, int? userId}) async {
    final today = DateTime.now();
    return PlaybackStats.fromJson({
      'days': days,
      'totals': {
        'plays': plays,
        'watched_seconds': 90000,
        'active_users': 5,
      },
      'daily': [
        for (var i = days - 1; i >= 0; i--)
          {
            'date': DateTime(today.year, today.month, today.day - i)
                .toIso8601String()
                .substring(0, 10),
            'plays': 2,
            'watched_seconds': 3600 * (i + 1),
          },
      ],
      'hour_of_day': List.filled(24, 0),
      'top_media': [
        {
          'key': 'show:1',
          'label': 'Severance',
          'media_type': 'show',
          'plays': 3,
          'watched_seconds': 7200,
        },
      ],
    });
  }
}

class _Auth extends AuthProvider {
  _Auth(super.api, this._permissions);

  final Permissions _permissions;

  @override
  Permissions get permissions => _permissions;
}

/// La vue d'ensemble d'Activité : qui est là, qui arrive, qui part (ADR
/// 2027-01-02-fytroz-qui-est-connecte-en-ce-moment).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // La vraie police : celle des tests est deux fois plus large, et cacherait
  // ce qui déborde vraiment derrière ce qui ne déborde que chez elle.
  setUpAll(() async {
    final font = FontLoader(AppTheme.fontFamily);
    for (final weight in [400, 500, 600, 700]) {
      font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
    }
    await font.load();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> page(
    WidgetTester tester,
    _Api api, {
    double width = 1500,
    bool tv = false,
    Permissions permissions = Permissions.all,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 5000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(
            value: _Auth(api, permissions)),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        home: TvScope(
          isTv: tv,
          child: Scaffold(
            body: SettingsLayout(
              isWide: width >= 900,
              openSection: (_) {},
              child: const DashboardPage(),
            ),
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  /// La page tient son long-poll et ses relevés : on l'enlève avant la fin.
  Future<void> leave(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  double top(WidgetTester tester, Type type) =>
      tester.getTopLeft(find.byType(type)).dy;

  _Api busy() {
    final now = DateTime.now();
    return _Api()
      ..sessions = [
        _play('tv', 'mathis'),
        _play('tel', 'lea', paused: true),
        _play('pc', 'paul'),
      ]
      ..online = [
        _app('tv', 'mathis'),
        _app('tel', 'lea', user: 2),
        _app('pc', 'paul', user: 3, open: const Duration(seconds: 20)),
      ]
      ..visits = [
        _visit(3, 'paul', now, online: true, fresh: true),
        _visit(2, 'lea', now.subtract(const Duration(days: 1))),
        _visit(1, 'zoe', now.subtract(const Duration(days: 9))),
      ];
  }

  for (final language in AppLanguage.values) {
    for (final width in [360.0, 800.0, 1100.0, 1900.0]) {
      testWidgets('rien ne déborde à $width de large (${language.name})',
          (tester) async {
        AppLanguage.notifier.value = language;
        addTearDown(AppLanguage.resetForTest);
        await page(tester, busy(), width: width);
        expect(tester.takeException(), isNull);
        expect(find.byType(NowPlayingCard), findsNWidgets(3));
        expect(find.byType(OverviewTile), findsNWidgets(5));
        await leave(tester);
      });
    }
  }

  testWidgets('chaque appareil en ligne dit ce qu’il fait', (tester) async {
    final api = busy()
      ..online = [
        _app('tv', 'mathis'),
        _app('tel', 'lea', user: 2),
        _app('tab', 'zoe', user: 4),
        _app('neuf', 'paul', user: 3, open: const Duration(seconds: 20)),
      ];
    await page(tester, api);
    final box = find.byType(OnlineNowSection);
    Finder line(String start) => find.descendant(
        of: box, matching: find.textContaining(RegExp('^$start')));
    expect(line('Regarde Une série'), findsOneWidget);
    expect(line('En pause sur Une série'), findsOneWidget);
    expect(line('Dans les menus'), findsOneWidget);
    expect(line('Vient d’ouvrir Onyx'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('une personne qui arrive se déplie, celle qui part se replie',
      (tester) async {
    final api = _Api()..online = [_app('a', 'mathis')];
    await page(tester, api);
    final box = find.byType(OnlineNowSection);
    Finder name(String name) =>
        find.descendant(of: box, matching: find.text(name));
    final alone = tester.getSize(box).height;

    api
      ..online = [_app('b', 'lea', user: 2), _app('a', 'mathis')]
      ..changed();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(name('lea'), findsOneWidget);
    final opening = tester.getSize(box).height;
    await settle(tester);
    final both = tester.getSize(box).height;
    expect(opening, greaterThan(alone));
    expect(both, greaterThan(opening));

    api
      ..online = [_app('b', 'lea', user: 2)]
      ..changed();
    await tester.pump();
    await tester.pump();
    expect(name('mathis'), findsOneWidget, reason: 'elle se replie d’abord');
    await settle(tester);
    expect(name('mathis'), findsNothing);
    expect(tester.getSize(box).height, alone);
    await leave(tester);
  });

  testWidgets('une personne qui revient pendant son départ reste une ligne',
      (tester) async {
    final api = _Api()..online = [_app('a', 'mathis')];
    await page(tester, api);
    for (final online in [
      <OnlineApp>[],
      [_app('a', 'mathis')],
    ]) {
      api
        ..online = online
        ..changed();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
    await settle(tester);
    expect(
        find.descendant(
            of: find.byType(OnlineNowSection), matching: find.text('mathis')),
        findsOneWidget);
    await leave(tester);
  });

  testWidgets('sous « réduire les animations », elle est là aussitôt',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final api = _Api()..online = [_app('a', 'mathis')];
    await page(tester, api);
    final box = find.byType(OnlineNowSection);
    final alone = tester.getSize(box).height;
    api
      ..online = [_app('b', 'lea', user: 2), _app('a', 'mathis')]
      ..changed();
    await tester.pump();
    await tester.pump();
    expect(tester.getSize(box).height, greaterThan(alone + 40));
    expect(tester.binding.hasScheduledFrame, isFalse,
        reason: 'aucune animation sans fin');
    await leave(tester);
  });

  testWidgets('le journal se relit quand quelqu’un arrive, pas en boucle',
      (tester) async {
    final api = busy();
    await page(tester, api);
    expect(api.visitCalls, 1);
    expect(find.text('Nouvel appareil'), findsOneWidget);
    expect(find.text('Hier'), findsOneWidget);
    expect(find.text('En ligne'), findsNWidgets(2), reason: 'tuile et ligne');
    await tester.pump(const Duration(minutes: 1));
    expect(api.visitCalls, 1);

    api
      ..online = [_app('neuf', 'zoe', user: 4), ...api.online!]
      ..changed();
    await settle(tester);
    expect(api.visitCalls, 2);
    await leave(tester);
  });

  testWidgets('une lecture qui commence relit la semaine et l’activité',
      (tester) async {
    final api = busy()..sessions = [];
    await page(tester, api);
    expect(api.activityCalls, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(api.activityCalls, 1, reason: 'le relevé de 15 s ne les relit pas');
    api
      ..sessions = [_play('tv', 'mathis')]
      ..changed();
    await settle(tester);
    expect(api.activityCalls, 2);
    await leave(tester);
  });

  testWidgets('personne ne regarde : la dernière lecture est rappelée',
      (tester) async {
    await page(tester, _Api());
    expect(find.text('Personne ne regarde en ce moment.'), findsOneWidget);
    expect(find.textContaining('Dernière lecture : Le film d’hier soir'),
        findsOneWidget);
    expect(find.text('Personne n’est connecté.'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('un serveur plus ancien ne montre ni connectés ni journal',
      (tester) async {
    final api = busy()..online = null;
    await page(tester, api);
    expect(find.byType(OnlineNowSection), findsNothing);
    expect(find.byType(VisitsSection), findsNothing);
    expect(api.visitCalls, 0);
    expect(find.text('Appareils actifs'), findsWidgets);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('sans le droit de voir les comptes, rien sur les personnes',
      (tester) async {
    final api = busy();
    await page(tester, api, permissions: const Permissions());
    expect(find.byType(OnlineNowSection), findsNothing);
    expect(find.byType(NowPlayingCard), findsNothing);
    expect(api.visitCalls, 0);
    expect(api.activityCalls, 0);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('sur un téléphone et une TV, les personnes passent avant la '
      'semaine', (tester) async {
    for (final (width, tv) in [(390.0, false), (1900.0, true)]) {
      await page(tester, busy(), width: width, tv: tv);
      expect(top(tester, OnlineNowSection), lessThan(top(tester, WeekSection)));
      expect(tester.takeException(), isNull);
      await leave(tester);
    }
  });

  testWidgets('sur une carte large, l’heure de fin touche le bord droit',
      (tester) async {
    await page(tester, busy()..sessions = [_play('tv', 'mathis')]);
    final bar = tester.getRect(find.byType(LinearProgressIndicator).first);
    final end = tester.getRect(find.textContaining('Fin à'));
    expect(end.right, moreOrLessEquals(bar.right, epsilon: 1));
    await leave(tester);
  });

  // Coupées à 10 s, les attentes de 20 s sortaient des connectés une personne
  // pourtant devant son navigateur.
  test('dans un navigateur, une attente longue n’est pas coupée', () {
    const receive = Duration(seconds: 30);
    expect(ApiClient.connectTimeoutFor(receive, web: true), receive);
    expect(ApiClient.connectTimeoutFor(receive, web: false),
        const Duration(seconds: 10));
  });

  test('la durée en ligne avance avec le direct', () async {
    var now = Duration.zero;
    final watch = LiveActivityWatch(
      supportsLive: () async => true,
      poll: (since, _) => since == null
          ? Future.value(LiveActivity(
              revision: '1',
              hold: const Duration(seconds: 10),
              sessions: const [],
              online: [_app('a', 'mathis')],
            ))
          : Completer<LiveActivity>().future,
      list: () async => const [],
      clock: () => now,
    );
    addTearDown(watch.dispose);
    watch.start();
    await pumpEventQueue();
    now = const Duration(minutes: 3);
    expect(watch.openFor(watch.online!.single), const Duration(minutes: 15));
  });
}
