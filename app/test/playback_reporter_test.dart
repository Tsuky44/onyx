import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/player/hooks/announced_position.dart';
import 'package:onyx/screens/player/hooks/playback_reporter.dart';
import 'package:onyx/screens/player/playback/playback_stats.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/client_log.dart';
import 'package:onyx/services/pending_playback_logs.dart';

/// Un signal d'activité, tel que le serveur le reçoit.
typedef _Signal = ({
  String event,
  Duration position,
  bool paused,
  double rate,
  Duration beat,
  String playId,
});

/// Un serveur qui note ce qu'on lui envoie, dans l'ordre.
class _RecordingApi extends ApiClient {
  final List<String> calls = [];
  final List<_Signal> signals = [];

  /// Posé, le serveur ne répond aux signaux qu'une fois complété.
  Completer<void>? slow;

  /// Vrai : aucun signal n'arrive, comme un réseau coupé.
  bool failSignals = false;

  /// Posé, l'envoi d'un journal ne se termine qu'une fois complété.
  Completer<void>? slowLogs;
  bool? lastFinished;
  bool failUploads = false;
  final List<int?> historyIds = [];

  @override
  Future<void> reportPlayback({
    required int mediaId,
    required int positionSeconds,
    required int durationSeconds,
    required bool paused,
    required PlayMethod playMethod,
    String quality = '',
    String event = 'progress',
    PlaybackPace? pace,
  }) async {
    calls.add('playing:$event@$positionSeconds');
    signals.add((
      event: event,
      position: pace!.position,
      paused: paused,
      rate: pace.rate,
      beat: pace.beat,
      playId: pace.playId,
    ));
    if (failSignals) throw StateError('hors ligne');
    await slow?.future;
  }

  @override
  Future<int?> uploadPlaybackLogs(List<LogEntry> lines,
      {Map<String, dynamic>? stats, int? historyId}) async {
    calls.add('logs');
    historyIds.add(historyId);
    await slowLogs?.future;
    if (failUploads) throw Exception('hors ligne');
    return 42;
  }

  @override
  Future<bool> sendProgress({
    required int mediaId,
    required int currentPositionSeconds,
    required int duration,
    required bool isFinished,
    DateTime? clientUpdatedAt,
  }) async {
    calls.add('progress@$currentPositionSeconds');
    lastFinished = isFinished;
    return isFinished;
  }
}

void main() {
  late _RecordingApi api;
  late int position;
  late PlaybackReporter reporter;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _RecordingApi();
    position = 120;
    reporter = PlaybackReporter(
      moment: () => (
        position: Duration(seconds: position),
        durationSeconds: 1000,
        playing: true,
        paused: false,
        waiting: false,
        speed: 1,
        method: PlayMethod.direct,
        quality: '',
      ),
      stats: PlaybackStatsCollector(),
    );
    reporter.markLogStart();
    ClientLog.error('une panne à retrouver');
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('le journal part avant le signal qui ferme la séance', () async {
    reporter.open(mediaId: 1, apiClient: api);
    reporter.stop(mediaId: 1, apiClient: api);
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(api.calls, ['playing:start@120', 'logs', 'playing:stop@120']);
  });

  test('la séance ne se ferme qu\'une fois', () async {
    reporter.open(mediaId: 1, apiClient: api);
    reporter.stop(mediaId: 1, apiClient: api);
    reporter.stop(mediaId: 1, apiClient: api);
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(api.calls.where((c) => c.startsWith('playing:stop')), hasLength(1));
  });

  test('la fin marque vu au-delà de 90 %, et décrit l\'instant de l\'envoi',
      () async {
    reporter.open(mediaId: 1, apiClient: api);
    position = 950;
    await reporter.finish(mediaId: 1, apiClient: api);
    expect(api.calls, contains('progress@950'));
    expect(api.lastFinished, isTrue);
  });

  // La TV éteinte sur le lecteur, un épisode vu sur le téléphone, puis la TV
  // rallumée et quittée : sa position périmée écrasait celle du téléphone.
  test('une progression cédée ne s\'écrit plus en quittant', () async {
    reporter.open(mediaId: 1, apiClient: api);
    await reporter.suspend(mediaId: 1, apiClient: api);
    expect(api.calls.where((c) => c.startsWith('progress@')), hasLength(1));

    reporter.startHeartbeat(mediaId: 1, apiClient: api, announce: false);
    await reporter.finish(mediaId: 1, apiClient: api);
    reporter.cancelHeartbeat();
    expect(api.calls.where((c) => c.startsWith('progress@')), hasLength(1));
  });

  test('relire reprend la main sur la progression', () async {
    reporter.open(mediaId: 1, apiClient: api);
    reporter.yieldProgress();
    reporter.reclaimProgress();
    await reporter.finish(mediaId: 1, apiClient: api);
    expect(api.calls, contains('progress@120'));
  });

  // Le Mac refermé en pleine lecture : au réveil, le battement partait avant
  // que le lecteur ne se recale, et sa position d'avant la veille écrasait
  // l'épisode regardé entre-temps sur un autre appareil.
  testWidgets('au réveil d\'une veille, le battement n\'écrit plus la position',
      (tester) async {
    var wall = DateTime(2026, 12, 7, 20);
    final sleepy = PlaybackReporter(
      moment: () => (
        position: Duration(seconds: position),
        durationSeconds: 1000,
        playing: true,
        paused: false,
        waiting: false,
        speed: 1,
        method: PlayMethod.direct,
        quality: '',
      ),
      stats: PlaybackStatsCollector(),
      wallClock: () => wall,
    );
    int written() => api.calls.where((c) => c.startsWith('progress@')).length;
    sleepy.startHeartbeat(mediaId: 1, apiClient: api, announce: false);
    wall = wall.add(PlaybackReporter.progressInterval);
    await tester.pump(PlaybackReporter.progressInterval);
    expect(written(), 1);

    wall = wall.add(const Duration(hours: 3));
    await tester.pump(PlaybackReporter.progressInterval);
    wall = wall.add(PlaybackReporter.progressInterval);
    await tester.pump(PlaybackReporter.progressInterval);
    expect(written(), 1, reason: 'la position d\'avant la veille est partie');
    expect(sleepy.ownsProgress, isFalse);
    sleepy.cancelHeartbeat();
  });

  test('la séance rouverte au retour à l\'écran ne coupe pas les autres',
      () async {
    reporter.startHeartbeat(mediaId: 1, apiClient: api, announce: false);
    reporter.cancelHeartbeat();
    await settle();
    expect(api.calls, ['playing:progress@120']);
  });

  // Une lecture sans journal : l'app coupée du réseau juste avant sa
  // fermeture. La tranche attend sur disque, nommée par la ligne d'historique
  // apprise au premier envoi, et repart à la lecture suivante.
  test('un envoi raté est rejoué au lancement suivant, vers la même ligne',
      () async {
    reporter.open(mediaId: 1, apiClient: api);
    reporter.flushLogs(api);
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(api.historyIds, [null]);

    api.failUploads = true;
    reporter.stop(mediaId: 1, apiClient: api);
    for (var i = 0; i < 10; i++) {
      await settle();
    }
    expect(api.historyIds, [null, 42]);

    api.failUploads = false;
    api.historyIds.clear();
    final next = PlaybackReporter(
      moment: () => (
        position: Duration.zero,
        durationSeconds: 1000,
        playing: true,
        paused: false,
        waiting: false,
        speed: 1,
        method: PlayMethod.direct,
        quality: '',
      ),
      stats: PlaybackStatsCollector(),
    );
    next.open(mediaId: 2, apiClient: api);
    for (var i = 0; i < 10; i++) {
      await settle();
    }
    expect(api.historyIds, [42]);

    api.historyIds.clear();
    await PendingPlaybackLogs.replay(api);
    expect(api.historyIds, isEmpty, reason: 'la tranche rejouée est effacée');
  });

  test('les envois suivants nomment la ligne historique déjà apprise',
      () async {
    reporter.open(mediaId: 1, apiClient: api);
    reporter.flushLogs(api);
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    reporter.flushLogs(api);
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(api.historyIds, [null, 42]);
  });

  // Le tableau de bord montre la lecture en direct : il apprend ce qui la
  // change à l'instant où ça arrive, et rien d'autre.
  group('le signal d\'activité', () {
    late _Player player;

    setUp(() => player = _Player(api));

    // Rien ne bat entre l'ouverture et la première image : annoncé à quinze
    // secondes, un départ lent passait pour un appareil perdu.
    testWidgets('une ouverture lente ne passe pas pour un appareil muet',
        (tester) async {
      player.reporter.open(mediaId: 1, apiClient: api);
      expect(api.signals.single.beat, PlaybackReporter.openingBeat);
      await tester.pump();
      player.start();
      expect(api.signals.last.beat, PlaybackReporter.progressInterval);
      player.stop();
    });

    testWidgets('une lecture qui se déroule n\'envoie que son battement',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 21));
      expect(api.signals.map((s) => s.event),
          ['start', 'progress', 'progress', 'progress', 'progress']);
      expect(api.signals.last.position.inSeconds, 120 + 20);
      expect(api.signals.last.rate, 1);
      expect(api.signals.last.beat, const Duration(seconds: 5));
      player.stop();
    });

    testWidgets('une pause part aussitôt, puis le battement s\'espace',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.pause();
      expect(api.signals, hasLength(2), reason: 'sans attendre le battement');
      expect(api.signals.last.paused, isTrue);
      expect(api.signals.last.rate, 0);
      expect(api.signals.last.beat, const Duration(seconds: 15));

      await player.wait(tester, const Duration(seconds: 29));
      expect(api.signals, hasLength(4), reason: 'à 15 s et à 30 s');
      player.stop();
    });

    testWidgets('une reprise part quand l\'image repart, en un seul signal',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.pause();
      await player.wait(tester, const Duration(seconds: 2));
      final before = api.signals.length;

      // L'appui d'abord, le moteur un peu après.
      player.ask(play: true);
      await player.wait(tester, const Duration(milliseconds: 150));
      player.engineStarts();
      expect(api.signals, hasLength(before + 1));
      expect(api.signals.last.paused, isFalse);
      expect(api.signals.last.rate, 1);
      player.stop();
    });

    testWidgets('un saut part aussitôt, dans les deux sens et en pause aussi',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.seek(const Duration(minutes: 10));
      expect(api.signals.last.position, const Duration(minutes: 10));
      await player.play(tester, const Duration(seconds: 1));
      player.seek(const Duration(minutes: 9));
      expect(api.signals.last.position, const Duration(minutes: 9));
      await player.play(tester, const Duration(seconds: 1));
      player.pause();
      await player.wait(tester, const Duration(seconds: 1));
      player.seek(const Duration(minutes: 3));
      expect(api.signals.last.position, const Duration(minutes: 3));
      expect(api.signals.last.paused, isTrue);
      player.stop();
    });

    testWidgets('un saut glissé dans la frise ne fait pas de rafale',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      final before = api.signals.length;
      for (var i = 1; i <= 40; i++) {
        player.seek(Duration(minutes: 3, seconds: 10 * i));
        await player.wait(tester, const Duration(milliseconds: 50));
      }
      expect(api.signals.length - before, lessThanOrEqualTo(3),
          reason: 'deux secondes de glissé, un signal par 800 ms');
      await player.wait(tester, const Duration(milliseconds: 800));
      expect(api.signals.last.position,
          greaterThanOrEqualTo(const Duration(minutes: 3, seconds: 400)),
          reason: 'le dernier endroit part toujours');
      player.stop();
    });

    testWidgets('des pauses répétées disent la première et la dernière',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      final before = api.signals.length;
      player.pause();
      for (var i = 0; i < 3; i++) {
        await player.wait(tester, const Duration(milliseconds: 100));
        player.resume();
        await player.wait(tester, const Duration(milliseconds: 100));
        player.pause();
      }
      await player.wait(tester, const Duration(seconds: 2));
      expect(api.signals.length - before, 1,
          reason: 'revenu à ce que le premier signal a dit');

      player.resume();
      await player.wait(tester, const Duration(milliseconds: 100));
      player.pause();
      await player.wait(tester, const Duration(milliseconds: 100));
      player.resume();
      await player.wait(tester, const Duration(seconds: 1));
      expect(api.signals.last.paused, isFalse);
      player.stop();
    });

    testWidgets('la vitesse choisie part avec le signal', (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.speed = 2;
      await player.play(tester, const Duration(milliseconds: 250));
      expect(api.signals.last.rate, 2);
      final before = api.signals.length;
      await player.play(tester, const Duration(seconds: 2));
      expect(api.signals, hasLength(before),
          reason: 'deux secondes en quatre ne sont pas un saut');
      player.stop();
    });

    testWidgets('un tampon vide se dit, sans être une pause', (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.stall();
      await player.wait(tester, const Duration(milliseconds: 500));
      expect(api.signals, hasLength(1), reason: 'trop court pour se dire');
      await player.wait(tester, const Duration(milliseconds: 500));
      expect(api.signals.last.rate, 0);
      expect(api.signals.last.paused, isFalse);
      await player.wait(tester, const Duration(seconds: 1));
      player.recover();
      expect(api.signals.last.rate, 1);
      player.stop();
    });

    // mpv se dit encore « en tampon » deux secondes après avoir repris,
    // pendant que l'image défile.
    testWidgets('une image qui défile n\'est pas un tampon vide',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.stall();
      await player.wait(tester, const Duration(seconds: 1));
      player.engineStarts();
      await player.play(tester, const Duration(seconds: 1));
      expect(player.waiting, isTrue);
      expect(api.signals.last.rate, 1);
      player.stop();
    });

    // ExoPlayer et AetherEngine se disent à l'arrêt pendant une recherche.
    testWidgets('un moteur qui charge derrière « lecture » n\'est pas en pause',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player
        ..playing = false
        ..waiting = true
        ..seek(const Duration(minutes: 20));
      expect(api.signals.last.position, const Duration(minutes: 20));
      expect(api.signals.last.paused, isFalse);
      expect(api.signals.last.rate, 0);
      player.stop();
    });

    // Parties ensemble, deux requêtes peuvent arriver dans l'autre ordre : la
    // pause doublée par la reprise d'avant restait affichée en lecture.
    testWidgets('les signaux partent un par un, le plus récent en dernier',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      final slow = api.slow = Completer<void>();
      player.pause();
      final before = api.signals.length;
      await player.wait(tester, const Duration(seconds: 1));
      player.resume();
      await player.wait(tester, const Duration(milliseconds: 500));
      player.pause();
      await player.wait(tester, const Duration(milliseconds: 500));
      player.resume();
      await player.wait(tester, const Duration(milliseconds: 500));
      expect(api.signals, hasLength(before), reason: 'le premier est en route');

      api.slow = null;
      slow.complete();
      await tester.pump();
      expect(api.signals, hasLength(before + 1));
      expect(api.signals.last.paused, isFalse);
      player.stop();
    });

    testWidgets('l\'arrêt passe après le signal encore en route',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      final slow = api.slow = Completer<void>();
      player.pause();
      player.stop();
      await tester.pump();
      expect(api.signals.last.event, 'progress',
          reason: 'arrivé après, ce signal rouvrirait la séance');
      slow.complete();
      await tester.pump();
      expect(api.signals.last.event, 'stop');
      expect(api.signals.last.paused, isTrue);
    });

    testWidgets('un signal sans réponse ne retient pas les suivants',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      api.slow = Completer<void>();
      player.pause();
      api.slow = null;
      final before = api.signals.length;
      await player.wait(tester, const Duration(seconds: 1));
      player.resume();
      expect(api.signals, hasLength(before));
      await player.wait(tester, const Duration(seconds: 5));
      expect(api.signals.length, greaterThan(before));
      expect(api.signals.last.paused, isFalse);
      player.stop();
    });

    // Perdue, la pause n'était redite qu'au battement suivant : le tableau de
    // bord défilait jusqu'à quinze secondes derrière un film arrêté.
    testWidgets('une pause perdue se redit aussitôt', (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      api.failSignals = true;
      player.pause();
      await tester.pump();
      api.failSignals = false;
      final before = api.signals.length;
      await player.wait(tester, const Duration(seconds: 1));
      expect(api.signals, hasLength(before + 1));
      expect(api.signals.last.paused, isTrue);
      await player.wait(tester, const Duration(seconds: 10));
      expect(api.signals, hasLength(before + 1), reason: 'reçue, elle suffit');
      player.stop();
    });

    testWidgets('une pause perdue deux fois se redit encore', (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      api.failSignals = true;
      player.pause();
      await player.wait(tester, const Duration(seconds: 2));
      api.failSignals = false;
      final before = api.signals.length;
      await player.wait(tester, const Duration(seconds: 5));
      expect(api.signals.length, greaterThan(before));
      expect(api.signals.last.paused, isTrue);
      player.stop();
    });

    // Un film téléchargé, lu dans un train : chaque essai raté est une ligne
    // d'erreur au journal de la lecture.
    testWidgets('sans réseau, il ne reste que le battement de quinze secondes',
        (tester) async {
      api.failSignals = true;
      player.start();
      await player.play(tester, const Duration(seconds: 10));
      expect(api.signals, hasLength(PlaybackReporter.signalTries));
      await player.play(tester, const Duration(seconds: 60));
      expect(api.signals, hasLength(PlaybackReporter.signalTries + 4));

      api.failSignals = false;
      await player.play(tester, const Duration(seconds: 15));
      final back = api.signals.length;
      await player.play(tester, const Duration(seconds: 10));
      expect(api.signals, hasLength(back + 2),
          reason: 'le serveur revenu, le rythme court revient');
      player.stop();
    });

    testWidgets('un « start » perdu se redit en « start »', (tester) async {
      api.failSignals = true;
      player.start();
      await tester.pump();
      expect(player.reporter.announcing, isTrue,
          reason: 'le serveur ne le sait pas encore');
      api.failSignals = false;
      await player.play(tester, const Duration(seconds: 1));
      expect(api.signals.map((s) => s.event), ['start', 'start']);
      expect(player.reporter.announcing, isFalse);
      player.stop();
    });

    // Un évènement parti avant la redite ne doit pas la remplacer par un
    // simple « progress » : les autres appareils ne se mettraient pas en pause.
    testWidgets('un « start » perdu reste un « start » si autre chose part',
        (tester) async {
      api.failSignals = true;
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      api.failSignals = false;
      player.pause();
      expect(api.signals.last.paused, isTrue);
      expect(api.signals.last.event, 'start');
      player.stop();
    });

    testWidgets('un « start » qui attend derrière un autre signal se sait',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      expect(player.reporter.announcing, isFalse);
      final announcements = player.reporter.announcements;
      final slow = api.slow = Completer<void>();
      player.pause();
      player.reporter.announceHere(mediaId: 1, apiClient: api);
      expect(player.reporter.announcing, isTrue);
      expect(player.reporter.announcements, greaterThan(announcements));
      api.slow = null;
      slow.complete();
      await tester.pump();
      expect(api.signals.last.event, 'start');
      expect(player.reporter.announcing, isFalse);
      player.stop();
    });

    // Une TV qui se réveille sur un réseau pas encore revenu : l'envoi du
    // journal tenait l'arrêt, qui tenait le premier signal de la reprise.
    testWidgets('un journal qui n\'en finit pas ne retient pas la reprise',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      ClientLog.error('une ligne à envoyer');
      final logs = api.slowLogs = Completer<void>();
      unawaited(player.reporter.suspend(mediaId: 1, apiClient: api));
      player.reporter.startHeartbeat(
          mediaId: 1, apiClient: api, announce: false);
      await player.wait(tester, const Duration(seconds: 11));
      expect(api.signals.map((s) => s.event),
          containsAllInOrder(['stop', 'progress']));
      logs.complete();
      api.slowLogs = null;
      await tester.pump();
      player.stop();
      await tester.pump();
    });

    // L'arrêt raté d'une séance refermée n'est pas à redire sur celle qui
    // vient de rouvrir.
    testWidgets('un arrêt perdu ne ferme pas la séance rouverte',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      api.failSignals = true;
      player.stop();
      player.start();
      await tester.pump();
      api.failSignals = false;
      await player.play(tester, const Duration(seconds: 10));
      expect(api.signals.where((s) => s.event == 'stop'), hasLength(1));
      player.stop();
    });

    testWidgets('un lecteur porte le même nom du début à la fin, et le sien',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 6));
      player.stop();
      await tester.pump();
      expect(api.signals.map((s) => s.playId).toSet(), hasLength(1));
      expect(api.signals.first.playId, isNotEmpty);
      expect(_Player(api).reporter.playId, isNot(api.signals.first.playId));
    });

    // Retour en Direct Play : l'ancienne session HLS parle encore, lue sans
    // son décalage ; mpv annonce 0:00 ; AetherEngine rend la main avant
    // d'avoir chargé. Chacune passait pour un saut arrière.
    testWidgets('un changement de source n\'annonce que l\'endroit où il va',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      final target = player.position;
      final reopened = Completer<void>();
      final reopening =
          player.announced.hold(target, () => reopened.future);
      player
        ..playing = false
        ..waiting = true
        ..seek(const Duration(seconds: 7));
      await player.wait(tester, const Duration(seconds: 2));
      player.seek(Duration.zero);
      await player.wait(tester, const Duration(seconds: 2));
      player.seek(target);
      reopened.complete();
      await reopening;
      player.seek(const Duration(seconds: 9));
      await player.wait(tester, const Duration(seconds: 2));
      expect(api.signals.map((s) => s.position),
          everyElement(greaterThanOrEqualTo(const Duration(seconds: 120))));

      player
        ..playing = true
        ..waiting = false
        ..seek(target + const Duration(milliseconds: 40));
      await player.play(tester, const Duration(seconds: 6));
      expect(api.signals.last.rate, 1);
      expect(api.signals.last.position - target,
          lessThanOrEqualTo(const Duration(seconds: 7)));
      player.stop();
    });

    testWidgets('une fois la séance fermée, plus rien ne part',
        (tester) async {
      player.start();
      await player.play(tester, const Duration(seconds: 2));
      player.stop();
      await tester.pump();
      final before = api.signals.length;
      player
        ..pause()
        ..seek(const Duration(minutes: 30));
      await player.wait(tester, const Duration(seconds: 20));
      expect(api.signals, hasLength(before));
    });
  });
}

/// Un lecteur de cinéma : il défile, se met en pause, saute, charge, et
/// prévient son rapporteur comme le fait le contrôleur.
class _Player {
  _Player(this.api) {
    reporter = PlaybackReporter(
      moment: () => (
        position: announced.of(position),
        durationSeconds: 7200,
        playing: playing,
        paused: paused,
        waiting: waiting,
        speed: speed,
        method: PlayMethod.direct,
        quality: '',
      ),
      stats: PlaybackStatsCollector(),
      clock: () => now,
    )
      ..markLogStart()
      // Sa progression n'est pas le sujet ici, et l'écrirait sur le disque.
      ..yieldProgress();
  }

  final _RecordingApi api;
  late final PlaybackReporter reporter;
  late final AnnouncedPosition announced = AnnouncedPosition(clock: () => now);

  Duration now = const Duration(hours: 3);
  Duration position = const Duration(seconds: 120);
  bool playing = true;
  bool paused = false;
  bool waiting = false;
  double speed = 1;

  void start() => reporter.startHeartbeat(mediaId: 1, apiClient: api);

  void stop() {
    reporter.cancelHeartbeat();
    reporter.stop(mediaId: 1, apiClient: api);
  }

  /// Le temps passe, et l'image défile : le moteur dit sa position.
  Future<void> play(WidgetTester tester, Duration duration) =>
      _pass(tester, duration, moving: true);

  /// Le temps passe, l'image ne bouge pas.
  Future<void> wait(WidgetTester tester, Duration duration) =>
      _pass(tester, duration, moving: false);

  Future<void> _pass(WidgetTester tester, Duration duration,
      {required bool moving}) async {
    const step = Duration(milliseconds: 50);
    for (var done = Duration.zero; done < duration; done += step) {
      now += step;
      if (moving) position += step * speed;
      await tester.pump(step);
      if (moving) reporter.notice();
    }
  }

  void ask({required bool play}) {
    paused = !play;
    reporter.notice();
  }

  void engineStarts() {
    playing = true;
    reporter.notice();
  }

  void pause() {
    paused = true;
    reporter.notice();
    playing = false;
    reporter.notice();
  }

  void resume() {
    ask(play: true);
    engineStarts();
  }

  void seek(Duration target) {
    position = target;
    reporter.notice();
  }

  void stall() {
    playing = false;
    waiting = true;
    reporter.notice();
  }

  void recover() {
    playing = true;
    waiting = false;
    reporter.notice();
  }
}
