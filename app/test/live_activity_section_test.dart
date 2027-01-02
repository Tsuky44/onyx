import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/widgets/live_activity_section.dart';
import 'package:onyx/screens/settings/widgets/live_playback_progress.dart';
import 'package:onyx/screens/settings/widgets/now_playing_card.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/live_activity_watch.dart';
import 'package:provider/provider.dart';

NowPlayingSession _play(
  int seconds, {
  double? rate = 1,
  bool paused = false,
  bool silent = false,
  int jump = 1,
}) =>
    NowPlayingSession(
      sessionId: 'tv',
      userId: 1,
      username: 'FyTrOz',
      deviceName: 'FTZ',
      client: 'Windows 1.2.9',
      address: '',
      isLocal: true,
      mediaId: 7,
      mediaType: 'episode',
      title: 'Le Bien contre le Mal',
      subtitle: 'S01E06',
      showTitle: 'Power Book II: Ghost',
      posterUrl: '',
      positionSeconds: seconds,
      durationSeconds: 3515,
      paused: paused,
      playMethod: PlayMethod.direct,
      quality: '',
      startedAt: DateTime(2026, 12, 1),
      watchedSeconds: 0,
      silent: silent,
      live: rate == null
          ? null
          : LivePosition(
              position: Duration(seconds: seconds),
              rate: paused ? 0 : rate,
              jump: jump,
            ),
    );

/// Sans fiche : la carte garde son fond uni.
class _Api extends ApiClient {
  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      throw StateError('pas de fiche');
}

/// Un serveur qui répond ce qu'on lui pose, et tient sa requête entre-temps.
class _Server {
  _Server(this.sessions);

  List<NowPlayingSession> sessions;
  bool modern = true;
  bool down = false;
  int _revision = 0;
  Completer<LiveActivity>? _held;

  LiveActivity get _answer => LiveActivity(
        revision: '$_revision',
        hold: const Duration(seconds: 10),
        sessions: sessions,
      );

  Future<bool> supports() async {
    if (down) throw StateError('hors ligne');
    return modern;
  }

  Future<List<NowPlayingSession>> list() async => sessions;

  Future<LiveActivity> poll(String? since, CancelToken cancelToken) {
    if (down) return Future.error(StateError('hors ligne'));
    if (since != '$_revision') return Future.value(_answer);
    final held = _held = Completer<LiveActivity>();
    cancelToken.whenCancel.then((_) {
      if (!held.isCompleted) held.completeError(StateError('annulée'));
    });
    return held.future;
  }

  void change(NowPlayingSession session) {
    sessions = [session];
    _revision++;
    _held?.complete(_answer);
    _held = null;
  }

  void cut() {
    down = true;
    _held?.completeError(StateError('coupée'));
    _held = null;
  }
}

void main() {
  late Duration now;
  late _Server server;
  late LiveActivityWatch watch;

  Future<void> advance(WidgetTester tester, Duration duration) async {
    const step = Duration(milliseconds: 50);
    for (var done = Duration.zero; done < duration; done += step) {
      now += step;
      await tester.pump(step);
    }
  }

  /// La réponse arrive pendant la première image, l'écran se refait à la
  /// suivante.
  Future<void> deliver(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  Future<void> show(
    WidgetTester tester,
    NowPlayingSession session, {
    bool modern = true,
    bool visible = true,
    bool reduced = false,
  }) async {
    now = const Duration(hours: 1);
    server = _Server([session])..modern = modern;
    watch = LiveActivityWatch(
      supportsLive: server.supports,
      poll: server.poll,
      list: server.list,
      clock: () => now,
    );
    addTearDown(watch.dispose);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api(),
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
              size: const Size(900, 600), disableAnimations: reduced),
          child: Scaffold(
            body: ListView(children: [
              TickerMode(
                enabled: visible,
                child: LiveActivitySection(watch),
              ),
            ]),
          ),
        ),
      ),
    ));
    expect(find.text('EN DIRECT'), findsNothing,
        reason: 'rien n’est en direct avant la première réponse');
    watch.start();
    await deliver(tester);
  }

  double bar(WidgetTester tester) => tester
      .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
      .value!;

  testWidgets('en lecture, le temps défile seconde par seconde',
      (tester) async {
    await show(tester, _play(75));
    expect(find.text('EN DIRECT'), findsOneWidget);
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final before = bar(tester);

    for (final shown in ['01:16', '01:17', '01:18']) {
      await advance(tester, const Duration(seconds: 1));
      // Une minuterie compte en millisecondes entières : un pas de plus.
      await tester.pump(const Duration(milliseconds: 5));
      expect(find.text('$shown / 58:35'), findsOneWidget);
    }
    expect(bar(tester), greaterThan(before));
    watch.stop();
  });

  testWidgets('en pause, rien ne bouge et rien ne redessine', (tester) async {
    await show(tester, _play(75, paused: true));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await advance(tester, const Duration(seconds: 3));
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse,
        reason: 'ni le temps, ni la barre, ni le voyant');
    watch.stop();
  });

  testWidgets('la pause arrête le temps, la reprise le relance',
      (tester) async {
    await show(tester, _play(75));
    await advance(tester, const Duration(milliseconds: 500));
    server.change(_play(76, paused: true));
    await deliver(tester);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await advance(tester, const Duration(seconds: 5));
    expect(find.text('01:16 / 58:35'), findsOneWidget);

    server.change(_play(76));
    await deliver(tester);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await advance(tester, const Duration(milliseconds: 1100));
    expect(find.text('01:17 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('un saut se montre aussitôt, dans les deux sens', (tester) async {
    await show(tester, _play(75));
    await advance(tester, const Duration(milliseconds: 500));
    server.change(_play(600));
    await deliver(tester);
    expect(find.text('10:00 / 58:35'), findsOneWidget);
    await advance(tester, const Duration(milliseconds: 500));
    server.change(_play(30, jump: 2));
    await deliver(tester);
    expect(find.text('00:30 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('seule la ligne d’avancement se reconstruit chaque seconde',
      (tester) async {
    await show(tester, _play(75));
    final card = tester.widget(find.byType(NowPlayingCard));
    final progress = tester.widget(find.byType(LivePlaybackProgress));
    await advance(tester, const Duration(seconds: 3));
    expect(tester.widget(find.byType(NowPlayingCard)), same(card));
    expect(tester.widget(find.byType(LivePlaybackProgress)), same(progress));
    watch.stop();
  });

  testWidgets('sans réponse du serveur, le temps s’arrête et l’écran le dit',
      (tester) async {
    await show(tester, _play(75));
    await advance(tester, const Duration(milliseconds: 1500));
    server.cut();
    await deliver(tester);
    expect(find.text('EN DIRECT'), findsNothing);
    expect(find.text('CONNEXION PERDUE'), findsOneWidget);
    await advance(tester, const Duration(seconds: 10));
    expect(find.text('01:16 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('un appareil muet est figé, et l’écran le dit', (tester) async {
    await show(tester, _play(87, silent: true));
    expect(find.text('Plus de nouvelles de cet appareil'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    await advance(tester, const Duration(seconds: 3));
    expect(find.text('01:27 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('un lecteur qui remplit son tampon n’est pas en pause',
      (tester) async {
    await show(tester, _play(75, rate: 0));
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
    await advance(tester, const Duration(seconds: 3));
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('devant un serveur plus ancien, rien ne défile', (tester) async {
    await show(tester, _play(75, rate: null), modern: false);
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    await advance(tester, const Duration(seconds: 4));
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    server.sessions = [_play(90, rate: null)];
    await advance(tester, const Duration(seconds: 2));
    expect(find.text('01:30 / 58:35'), findsOneWidget);
    watch.stop();
  });

  testWidgets('hors de la vue, aucune minuterie ne tourne', (tester) async {
    await show(tester, _play(75), visible: false);
    await advance(tester, const Duration(seconds: 3));
    expect(find.text('01:15 / 58:35'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    watch.stop();
  });

  testWidgets('sous « réduire les animations », la barre se pose sans glisser',
      (tester) async {
    await show(tester, _play(75), reduced: true);
    await advance(tester, const Duration(milliseconds: 500));
    server.change(_play(1757));
    await deliver(tester);
    expect(bar(tester), closeTo(1757 / 3515, 0.001));
    // Le temps, lui, défile.
    await advance(tester, const Duration(milliseconds: 1100));
    expect(find.text('29:18 / 58:35'), findsOneWidget);
    watch.stop();
  });

  // Dit à la seconde, le temps serait annoncé sans fin.
  testWidgets('un lecteur d’écran entend l’état et les minutes, pas chaque '
      'seconde', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, _play(75));
    // La carte finit d'apparaître : invisible, elle ne se lit pas.
    await advance(tester, const Duration(milliseconds: 300));
    const label = 'En lecture, à 1 min sur 58, Direct Play';
    expect(find.bySemanticsLabel(label), findsOneWidget);
    await advance(tester, const Duration(seconds: 10));
    expect(find.text('01:25 / 58:35'), findsOneWidget);
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(find.bySemanticsLabel('01:25 / 58:35'), findsNothing);
    semantics.dispose();
    watch.stop();
  });

  testWidgets('sans lecture, la section le dit', (tester) async {
    now = Duration.zero;
    server = _Server(const []);
    watch = LiveActivityWatch(
      supportsLive: server.supports,
      poll: server.poll,
      list: server.list,
      clock: () => now,
    );
    addTearDown(watch.dispose);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: LiveActivitySection(watch))),
    );
    watch.start();
    await deliver(tester);
    expect(find.text('Personne ne regarde en ce moment.'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    watch.stop();
  });
}
