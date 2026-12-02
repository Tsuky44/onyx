import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/utils/live_playback_clock.dart';

/// Une lecture telle que le serveur la rend, à [seconds].
NowPlayingSession _play(
  double seconds, {
  double? rate = 1,
  bool paused = false,
  bool silent = false,
  int jump = 1,
  int mediaId = 7,
  int duration = 3515,
}) =>
    NowPlayingSession(
      sessionId: 'tv',
      userId: 1,
      username: 'FyTrOz',
      deviceName: 'FTZ',
      client: 'Windows 1.2.9',
      address: '',
      isLocal: true,
      mediaId: mediaId,
      mediaType: 'episode',
      title: 'Le Bien contre le Mal',
      subtitle: 'S01E06',
      showTitle: 'Power Book II: Ghost',
      posterUrl: '',
      positionSeconds: seconds.floor(),
      durationSeconds: duration,
      paused: paused,
      playMethod: PlayMethod.direct,
      quality: '',
      startedAt: DateTime(2026, 12, 1),
      watchedSeconds: 0,
      silent: silent,
      live: rate == null
          ? null
          : LivePosition(
              position: Duration(milliseconds: (seconds * 1000).round()),
              rate: paused ? 0 : rate,
              jump: jump,
            ),
    );

void main() {
  late Duration now;
  late LivePlaybackClock clock;

  setUp(() {
    now = const Duration(hours: 5);
    clock = LivePlaybackClock(clock: () => now);
  });

  void later(int milliseconds) => now += Duration(milliseconds: milliseconds);

  /// La réponse arrive maintenant, et l'écran est relié.
  void receive(NowPlayingSession session) =>
      clock.update(session, receivedAt: now, linked: true);

  double seconds() => clock.position.inMilliseconds / 1000;

  test('en lecture, le temps défile depuis la réponse', () {
    receive(_play(75));
    expect(seconds(), 75);
    later(1000);
    expect(seconds(), 76);
    later(2500);
    expect(seconds(), 78.5);
  });

  test('la vitesse du lecteur est la sienne', () {
    receive(_play(75, rate: 2));
    later(3000);
    expect(seconds(), 81);
    receive(_play(81, rate: 1.25));
    later(4000);
    expect(seconds(), 86);
  });

  test('en pause, il ne bouge pas, et rien ne se réveille', () {
    receive(_play(75, paused: true));
    later(60000);
    expect(seconds(), 75);
    expect(clock.running, isFalse);
    expect(clock.untilNextSecond, isNull);
  });

  test('un tampon qui se remplit arrête le temps sans être une pause', () {
    receive(_play(75, rate: 0));
    later(4000);
    expect(seconds(), 75);
    expect(clock.untilNextSecond, isNull);
  });

  test('le temps passé entre la réception et l’affichage compte', () {
    final receivedAt = now;
    later(400);
    clock.update(_play(75), receivedAt: receivedAt, linked: true);
    expect(seconds(), 75.4);
  });

  test('un recalage en avant se prend tel quel', () {
    receive(_play(75));
    later(5000);
    receive(_play(80.6));
    expect(seconds(), 80.6);
  });

  // Le lecteur a ralenti, ou son signal a tardé : l'écran avait une seconde
  // d'avance. Il l'attend au lieu de reculer.
  test('un recalage en arrière fait patienter, jamais reculer', () {
    receive(_play(75));
    later(5000);
    receive(_play(79.2));
    expect(seconds(), 80);
    later(500);
    expect(seconds(), 80, reason: 'la lecture n’en est qu’à 79,7');
    later(500);
    expect(seconds(), closeTo(80.2, 0.001));
    later(1000);
    expect(seconds(), closeTo(81.2, 0.001));
  });

  test('une pause apprise en retard ne recule pas', () {
    receive(_play(75));
    later(5000);
    receive(_play(79.1, paused: true));
    expect(seconds(), 80);
    later(30000);
    expect(seconds(), 80);
    // Et la reprise repart d'où elle est, sans sauter.
    receive(_play(79.1));
    expect(seconds(), 80);
    later(900);
    expect(seconds(), closeTo(80, 0.001));
    later(1000);
    expect(seconds(), closeTo(81, 0.001));
  });

  test('un vrai saut arrière se montre, même petit', () {
    receive(_play(75));
    later(5000);
    receive(_play(78, jump: 2));
    expect(seconds(), 78);
    receive(_play(10, jump: 3));
    expect(seconds(), 10);
  });

  test('un saut avant se montre', () {
    receive(_play(75));
    later(1000);
    receive(_play(600));
    expect(seconds(), 600);
  });

  test('l’épisode suivant repart du début', () {
    receive(_play(3500));
    later(1000);
    receive(_play(0, mediaId: 8, jump: 2));
    expect(seconds(), 0);
  });

  test('le temps ne passe jamais la durée, et ne se réveille plus au bout', () {
    receive(_play(3514));
    later(10000);
    expect(seconds(), 3515);
    expect(clock.untilNextSecond, isNull);
    // Le générique dure, le serveur répète la fin.
    receive(_play(3515));
    expect(seconds(), 3515);
  });

  test('sans durée connue, il défile quand même', () {
    receive(_play(75, duration: 0));
    later(2000);
    expect(seconds(), 77);
  });

  test('un appareil muet ne défile plus', () {
    receive(_play(75));
    later(12000);
    receive(_play(87, silent: true));
    later(40000);
    expect(seconds(), 87);
    expect(clock.running, isFalse);
  });

  // L'app a été gelée puis rouverte en pause, loin derrière ce qu'on montrait :
  // le garder pendant toute la pause serait faux.
  test('au retour d’un appareil muet, une pause dit sa vraie position', () {
    receive(_play(75));
    later(12000);
    receive(_play(87, silent: true));
    receive(_play(76, paused: true));
    expect(seconds(), 76);
  });

  test('le serveur qui ne répond plus fige le temps, qui repart avec lui', () {
    final session = _play(75);
    receive(session);
    later(3000);
    clock.update(session, receivedAt: now, linked: false);
    later(20000);
    expect(seconds(), 78);
    expect(clock.untilNextSecond, isNull);
    receive(_play(98.5));
    expect(seconds(), 98.5);
    later(1000);
    expect(seconds(), 99.5);
  });

  test('un écran quitté des yeux ne saute pas en y revenant', () {
    final session = _play(75);
    receive(session);
    later(3000);
    clock.update(session, receivedAt: now, linked: false);
    later(600000);
    clock.update(session, receivedAt: now, linked: true);
    expect(seconds(), 78, reason: 'la lecture a pu être mise en pause depuis');
  });

  group('un serveur ou un lecteur plus ancien', () {
    test('ne fait rien défiler', () {
      receive(_play(75, rate: null));
      later(4000);
      expect(seconds(), 75);
      expect(clock.running, isFalse);
      expect(clock.untilNextSecond, isNull);
    });

    test('montre la position du signal, dans les deux sens', () {
      receive(_play(75, rate: null));
      receive(_play(90, rate: null));
      expect(seconds(), 90);
      receive(_play(88, rate: null));
      expect(seconds(), 88);
    });
  });

  group('le réveil suivant', () {
    test('tombe sur la seconde suivante', () {
      receive(_play(75.25));
      expect(clock.untilNextSecond, const Duration(milliseconds: 750));
      later(750);
      expect(clock.untilNextSecond, const Duration(seconds: 1));
    });

    test('est deux fois plus tôt à deux fois la vitesse', () {
      receive(_play(75.5, rate: 2));
      expect(clock.untilNextSecond, const Duration(milliseconds: 250));
    });

    test('attend que la lecture ait rejoint ce qui est affiché', () {
      receive(_play(75));
      later(5000);
      receive(_play(79.5));
      expect(seconds(), 80);
      expect(clock.untilNextSecond, const Duration(milliseconds: 1500));
    });
  });
}
