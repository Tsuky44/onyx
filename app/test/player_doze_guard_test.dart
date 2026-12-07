import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/away_from_screen.dart';
import 'package:onyx/screens/player/playback/player_doze_guard.dart';

/// Un lecteur et un serveur qui notent ce que le garde leur demande.
class _Player {
  DateTime now = DateTime(2026, 12, 7, 20);
  bool paused = false;
  bool enabled = true;
  AwayVerdict verdict = const StayHere();
  final List<String> calls = [];

  late final PlayerDozeGuard guard = PlayerDozeGuard(
    enabled: () => enabled,
    isPaused: () => paused,
    pause: () {
      paused = true;
      calls.add('pause');
    },
    leave: ({required keepPosition}) async =>
        calls.add(keepPosition ? 'home+position' : 'home'),
    reconcile: () async => verdict,
    apply: (verdict) async => calls.add(switch (verdict) {
      StayHere() => 'stay',
      SeekTo(:final seconds) => 'seek $seconds',
      LeavePlayer() => 'leave',
    }),
    now: () => now,
  );

  /// Avance l'heure du mur, relève, et laisse finir ce que le garde a lancé.
  Future<void> after(Duration elapsed) async {
    now = now.add(elapsed);
    guard.check();
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Le temps qui passe, relevé au rythme du garde.
  Future<void> waitFor(Duration span) async {
    for (var t = Duration.zero; t < span; t += PlayerDozeGuard.checkEvery) {
      await after(PlayerDozeGuard.checkEvery);
    }
  }
}

void main() {
  late _Player player;

  setUp(() {
    player = _Player();
    player.guard.check();
  });

  // La Fire TV en pause, télé éteinte : le téléphone proposait « Reprendre
  // depuis Fire TV » des heures plus tard. Règle de l'utilisateur : quinze
  // minutes de pause, et l'on revient à l'accueil.
  test('quinze minutes de pause ferment le lecteur, position gardée', () async {
    player.paused = true;
    await player.after(PlayerDozeGuard.checkEvery);
    await player
        .waitFor(PlayerDozeGuard.longPause - const Duration(seconds: 20));
    expect(player.calls, isEmpty);

    await player.waitFor(const Duration(seconds: 20));
    expect(player.calls, ['home+position']);

    await player.waitFor(const Duration(minutes: 1));
    expect(player.calls, ['home+position'], reason: 'fermé une seule fois');
  });

  test('une pause interrompue repart de zéro', () async {
    player.paused = true;
    await player.waitFor(const Duration(minutes: 10));
    player.paused = false;
    await player.after(PlayerDozeGuard.checkEvery);
    player.paused = true;
    await player.waitFor(const Duration(minutes: 10));
    expect(player.calls, isEmpty);
  });

  test('un film qui se lit ne ferme jamais', () async {
    await player.waitFor(PlayerDozeGuard.longPause * 2);
    expect(player.calls, isEmpty);
  });

  // Le Mac refermé en pleine lecture : au réveil, le lecteur repartait de sa
  // position d'avant et l'écrivait par-dessus l'épisode vu ailleurs.
  test('une longue veille ferme le lecteur sans écrire sa position', () async {
    await player.after(const Duration(hours: 3));
    expect(player.calls, ['home']);
  });

  test('la veille compte dans la pause commencée avant', () async {
    player.paused = true;
    await player.waitFor(const Duration(minutes: 10));
    await player.after(const Duration(minutes: 6));
    expect(player.calls, ['home']);
  });

  test('une courte veille met en pause et recale sur le serveur', () async {
    player.verdict = const SeekTo(1500);
    await player.after(const Duration(minutes: 5));
    expect(player.calls, ['pause', 'seek 1500']);

    // La veille a commencé la pause : dix minutes plus tard, l'accueil.
    await player.waitFor(const Duration(minutes: 10));
    expect(player.calls.last, 'home+position');
  });

  test('au réveil, un média fini ailleurs ferme le lecteur', () async {
    player.verdict = const LeavePlayer();
    await player.after(const Duration(minutes: 5));
    expect(player.calls, ['pause', 'leave']);
  });

  test('un relevé ralenti d\'une minute n\'est pas une veille', () async {
    await player.after(const Duration(minutes: 1));
    expect(player.calls, isEmpty);
  });

  test('pendant « Regarder ensemble », le garde ne fait rien', () async {
    player.enabled = false;
    player.paused = true;
    await player.waitFor(PlayerDozeGuard.longPause * 2);
    await player.after(const Duration(hours: 3));
    expect(player.calls, isEmpty);
  });
}
