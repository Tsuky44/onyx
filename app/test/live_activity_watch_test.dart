import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/services/live_activity_watch.dart';

/// Le serveur vu par l'écran : répond tout de suite quand la révision a bougé,
/// sinon garde la requête jusqu'au changement.
class _Server {
  bool modern = true;
  bool down = false;

  /// Vrai : ne rend plus la main, comme un réseau qui s'est perdu en route.
  bool mute = false;
  String revision = 'a';
  final asked = <String?>[];
  int pings = 0;
  int lists = 0;
  final _held = <Completer<LiveActivity>>[];

  LiveActivity get answer => LiveActivity(
        revision: revision,
        hold: const Duration(seconds: 10),
        sessions: const [],
      );

  int get open => _held.where((held) => !held.isCompleted).length;

  Future<bool> supports() async {
    pings++;
    if (down) throw StateError('hors ligne');
    return modern;
  }

  Future<List<NowPlayingSession>> list() async {
    lists++;
    if (down) throw StateError('hors ligne');
    return const [];
  }

  Future<LiveActivity> poll(String? since, CancelToken cancelToken) {
    asked.add(since);
    if (down) return Future.error(StateError('hors ligne'));
    if (!mute && since != revision) return Future.value(answer);
    final held = Completer<LiveActivity>();
    _held.add(held);
    cancelToken.whenCancel.then((_) {
      if (!held.isCompleted) held.completeError(StateError('annulée'));
    });
    return held.future;
  }

  void change(String next) {
    revision = next;
    _release();
  }

  /// La fenêtre du serveur se referme : même révision, rien de neuf.
  void closeWindow() => _release();

  void _release() {
    for (final held in _held) {
      if (!held.isCompleted) held.complete(answer);
    }
  }

  /// La connexion se coupe : toute requête ouverte échoue aussitôt.
  void cut() {
    down = true;
    for (final held in _held) {
      if (!held.isCompleted) held.completeError(StateError('coupée'));
    }
  }
}

void main() {
  late _Server server;
  late Duration now;
  late LiveActivityWatch watch;
  late int answers;

  setUp(() {
    server = _Server();
    now = Duration.zero;
    answers = 0;
    watch = LiveActivityWatch(
      supportsLive: server.supports,
      poll: server.poll,
      list: server.list,
      clock: () => now,
    )..addListener(() => answers++);
  });

  /// Avance l'horloge de l'app et les minuteries ensemble, par petits pas.
  Future<void> advance(WidgetTester tester, Duration duration) async {
    const step = Duration(milliseconds: 50);
    for (var done = Duration.zero; done < duration; done += step) {
      now += step;
      await tester.pump(step);
    }
  }

  testWidgets('apprend un changement à l’instant où il arrive', (tester) async {
    watch.start();
    await tester.pump();
    expect(watch.link, ActivityLink.live);
    expect(watch.sessions, isNotNull);
    await advance(tester, LiveActivityWatch.breath);
    expect(server.asked, [null, 'a']);
    expect(server.open, 1, reason: 'une requête reste ouverte, sans sondage');

    final before = answers;
    server.change('b');
    await tester.pump();
    expect(answers, before + 1);
    await advance(tester, LiveActivityWatch.breath);
    expect(server.asked.last, 'b');
    watch.stop();
  });

  testWidgets('une attente sans changement recale les positions et continue',
      (tester) async {
    watch.start();
    await tester.pump();
    await advance(tester, const Duration(seconds: 10));
    final before = answers;
    server.closeWindow();
    await tester.pump();
    expect(answers, before + 1);
    expect(watch.receivedAt, now);
    await advance(tester, LiveActivityWatch.breath);
    expect(server.open, 1);
    expect(server.asked, [null, 'a', 'a']);
    watch.stop();
  });

  testWidgets('des lectures qui changent en rafale ne martèlent pas le serveur',
      (tester) async {
    watch.start();
    await tester.pump();
    final before = server.asked.length;
    for (var i = 0; i < 40; i++) {
      server.change('r$i');
      await advance(tester, const Duration(milliseconds: 50));
    }
    expect(server.asked.length - before, lessThanOrEqualTo(8),
        reason: 'deux secondes, quatre réponses par seconde');
    watch.stop();
  });

  testWidgets('un serveur qui coupe le lien se voit tout de suite',
      (tester) async {
    watch.start();
    await tester.pump();
    await advance(tester, LiveActivityWatch.breath);
    expect(watch.linked, isTrue);
    server.cut();
    await tester.pump();
    expect(watch.link, ActivityLink.lost);
    expect(watch.linked, isFalse);
    expect(watch.sessions, isNotNull, reason: 'ce qu’on montrait reste');

    server.down = false;
    await advance(tester, LiveActivityWatch.retryDelay);
    expect(watch.link, ActivityLink.live);
    expect(server.pings, 2, reason: 'il a pu changer de version');
    watch.stop();
  });

  // Le Wi-Fi s'est perdu en route : rien n'échoue, rien n'arrive.
  testWidgets('un serveur muet est perdu peu après son attente annoncée',
      (tester) async {
    watch.start();
    await tester.pump();
    await advance(tester, LiveActivityWatch.breath);
    server.mute = true;
    await advance(tester, const Duration(seconds: 12));
    expect(watch.link, ActivityLink.live);
    await advance(tester, const Duration(milliseconds: 1500));
    expect(watch.link, ActivityLink.lost);
    watch.stop();
  });

  testWidgets('une réponse à vide que personne n’a tenue n’est pas redemandée',
      (tester) async {
    watch.start();
    await tester.pump();
    await advance(tester, LiveActivityWatch.breath);
    final before = server.asked.length;
    server.closeWindow();
    await tester.pump();
    await advance(tester, const Duration(milliseconds: 1500));
    expect(server.asked.length, before);
    await advance(tester, const Duration(seconds: 1));
    expect(server.asked.length, before + 1);
    watch.stop();
  });

  testWidgets('un serveur plus ancien est relu toutes les cinq secondes',
      (tester) async {
    server.modern = false;
    watch.start();
    await tester.pump();
    expect(watch.link, ActivityLink.polled);
    expect(watch.linked, isFalse, reason: 'rien ne doit défiler');
    expect(server.lists, 1);
    await advance(tester, const Duration(milliseconds: 4900));
    expect(server.lists, 1);
    await advance(tester, const Duration(milliseconds: 200));
    expect(server.lists, 2);
    expect(server.asked, isEmpty, reason: 'la route n’existe pas chez lui');
    watch.stop();
  });

  testWidgets('arrêté, il ne demande plus rien', (tester) async {
    watch.start();
    await tester.pump();
    await advance(tester, LiveActivityWatch.breath);
    final before = answers;
    watch.stop();
    expect(watch.isRunning, isFalse);
    await tester.pump();
    expect(server.open, 0, reason: 'la requête ouverte est annulée');
    final asked = server.asked.length;
    await advance(tester, const Duration(seconds: 30));
    expect(server.asked.length, asked);
    expect(answers, before, reason: 'une annulation n’est pas une panne');
  });
}
