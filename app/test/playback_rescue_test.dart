import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:onyx/screens/player/playback/playback_rescue.dart';
import 'package:onyx/screens/player/playback/playback_session.dart';

/// Une minuterie que le test déclenche lui-même.
class _ManualTimer implements Timer {
  _ManualTimer(this._callback);

  final void Function() _callback;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

/// Un lecteur réduit à ce que [PlaybackRescue] en lit.
class _Player {
  bool waiting = false;
  bool busy = false;
  bool alive = true;
  int position = 0;

  /// Les échelons qui ne s'appliquent pas (rendent faux) ou qui échouent.
  final Set<RescueStep> skipped = {};
  final Set<RescueStep> failing = {};
  final List<(RescueStep, int)> ran = [];
  final List<_ManualTimer> timers = [];

  late final PlaybackRescue rescue = PlaybackRescue(
    waiting: () => waiting,
    busy: () => busy,
    positionSeconds: () => position,
    alive: () => alive,
    run: (step, seconds) async {
      ran.add((step, seconds));
      if (failing.contains(step)) throw StateError('serveur muet');
      return !skipped.contains(step);
    },
    schedule: (_, callback) {
      final timer = _ManualTimer(callback);
      timers.add(timer);
      return timer;
    },
  );

  /// Le délai en cours arrive à son terme.
  Future<void> elapse() async {
    timers.lastWhere((timer) => timer.isActive).fire();
    await pumpEventQueue();
  }

  bool get armed => timers.any((timer) => timer.isActive);
}

/// Vu sur une Apple TV : un retour en arrière figeait l'image, l'anneau
/// tournait sans fin, puis l'écran passait au noir.
void main() {
  test('une recherche qui se pose ne déclenche rien', () async {
    final player = _Player();
    player.rescue.noteSeek(600);
    player
      ..waiting = false
      ..position = 612;
    await player.elapse();
    expect(player.ran, isEmpty);
    expect(player.armed, isFalse);
  });

  test('une recherche encore en attente sur sa cible rouvre le flux là',
      () async {
    final player = _Player()
      ..waiting = true
      ..position = 600;
    player.rescue.noteSeek(600);
    await player.elapse();
    expect(player.ran, [(RescueStep.reopen, 600)]);
    expect(player.armed, isTrue, reason: 'on vérifie que l’image revient');
  });

  test('en pause sur la cible, sans tampon, ce n’est pas une lecture figée',
      () async {
    final player = _Player()..position = 600;
    player.rescue.noteSeek(600);
    await player.elapse();
    expect(player.ran, isEmpty);
  });

  test(
      'toujours figée après la réouverture : transcodage, puis l’écran '
      'd’échec', () async {
    final player = _Player()
      ..waiting = true
      ..position = 600;
    player.rescue.noteSeek(600);
    await player.elapse();
    await player.elapse();
    await player.elapse();
    expect(player.ran, [
      (RescueStep.reopen, 600),
      (RescueStep.transcode, 600),
      (RescueStep.giveUp, 600),
    ]);
    expect(player.armed, isFalse, reason: 'tout a été essayé');
  });

  test('une lecture repartie remet l’échelle à zéro', () async {
    final player = _Player()
      ..waiting = true
      ..position = 600;
    player.rescue.noteSeek(600);
    await player.elapse();
    player
      ..waiting = false
      ..position = 640;
    await player.elapse();
    expect(player.rescue.nextStep, RescueStep.reopen);

    player
      ..waiting = true
      ..position = 100;
    player.rescue.noteSeek(100);
    await player.elapse();
    expect(player.ran.last, (RescueStep.reopen, 100));
  });

  test(
      'un échelon qui ne s’applique pas ou qui échoue laisse la place au '
      'suivant', () async {
    final player = _Player()
      ..waiting = true
      ..position = 600
      ..failing.add(RescueStep.reopen)
      ..skipped.add(RescueStep.transcode);
    player.rescue.noteSeek(600);
    await player.elapse();
    expect(player.ran.map((entry) => entry.$1), RescueStep.values);
  });

  test('insister sur une lecture figée ne repousse pas le délai', () async {
    final player = _Player()
      ..waiting = true
      ..position = 600;
    player.rescue.noteSeek(600);
    player.position = 590;
    player.rescue.noteSeek(590);
    expect(player.timers, hasLength(1));
    await player.elapse();
    expect(player.ran, [(RescueStep.reopen, 590)]);
  });

  test('une ouverture en cours est laissée finir avant de juger', () async {
    final player = _Player()
      ..waiting = true
      ..busy = true
      ..position = 600;
    player.rescue.noteSeek(600);
    await player.elapse();
    expect(player.ran, isEmpty);
    expect(player.armed, isTrue);
    player.busy = false;
    await player.elapse();
    expect(player.ran, [(RescueStep.reopen, 600)]);
  });

  test('une panne annoncée par le moteur rouvre tout de suite', () async {
    final player = _Player()..position = 1200;
    player.rescue.noteFailure(1200);
    await pumpEventQueue();
    expect(player.ran, [(RescueStep.reopen, 1200)]);
  });

  test('un fichier que l’appareil ne décode pas part droit au transcodage',
      () async {
    final player = _Player()..position = 1200;
    player.rescue.noteFailure(1200, undecodable: true);
    await pumpEventQueue();
    expect(player.ran, [(RescueStep.transcode, 1200)]);
  });

  test(
      'une session HLS lâchée en cours de lecture se rouvre au lieu de '
      'finir sur l’écran d’échec', () async {
    // AVPlayer rapporte en `unsupported` la playlist qui ne grossit plus
    // (Apple TV, 2026-12-08) : la source est transcodée, elle se lisait.
    const failure = PlaybackFailure(
        PlaybackFailureKind.unsupported, 'nativeItemFailed (-12888)');
    expect(failure.undecodable(transcoded: true), isFalse);
    expect(failure.undecodable(transcoded: false), isTrue);
    expect(
        const PlaybackFailure(PlaybackFailureKind.unknown, '')
            .undecodable(transcoded: false),
        isFalse);

    final player = _Player()
      ..position = 6728
      ..skipped.add(RescueStep.transcode);
    player.rescue
        .noteFailure(6728, undecodable: failure.undecodable(transcoded: true));
    await pumpEventQueue();
    expect(player.ran, [(RescueStep.reopen, 6728)]);
  });

  test('un lecteur démonté ne rattrape plus rien', () async {
    final player = _Player()
      ..waiting = true
      ..position = 600;
    player.rescue.noteSeek(600);
    player.alive = false;
    await player.elapse();
    expect(player.ran, isEmpty);

    final other = _Player()..waiting = true;
    other.rescue.noteSeek(0);
    other.rescue.dispose();
    expect(other.armed, isFalse);
  });

  group('une lecture qui se dit en cours mais ne défile plus', () {
    test('monte un échelon sans attendre de recherche, et le journal le dit',
        () async {
      final frozen = _FrozenPlayer();
      await frozen.seconds(6);
      expect(frozen.ran, isEmpty);
      await frozen.seconds(1);
      expect(frozen.frozenAt, [2159]);
      expect(frozen.ran, [(RescueStep.reopen, 2159)]);
      expect(frozen.rescue.isFrozen, isTrue);
    });

    test('rouverte et toujours figée, elle passe au transcodage', () async {
      final frozen = _FrozenPlayer();
      await frozen.seconds(7);
      // La réouverture : une ouverture, que le relevé ne juge pas.
      frozen.busy = true;
      await frozen.seconds(1);
      frozen.busy = false;
      await frozen.seconds(7);
      await frozen.elapse();
      expect(frozen.ran.map((r) => r.$1),
          [RescueStep.reopen, RescueStep.transcode]);
    });

    test('rouverte et repartie, l’échelle revient à zéro', () async {
      final frozen = _FrozenPlayer();
      await frozen.seconds(7);
      frozen.moving = true;
      await frozen.seconds(3);
      await frozen.elapse();
      expect(frozen.rescue.isFrozen, isFalse);
      expect(frozen.rescue.nextStep, RescueStep.reopen);
    });

    test(
        'une position qui avance sans nouvelle image monte un échelon, et '
        'chaque relevé est donné au journal', () async {
      final frozen = _FrozenPlayer()
        ..moving = true
        ..countFrames = true;
      await frozen.seconds(7);
      expect(frozen.ran.map((r) => r.$1), [RescueStep.reopen]);
      expect(frozen.rescue.isFrozenUnderRunningClock, isTrue);
      expect(frozen.sampled, hasLength(7));
      expect(frozen.sampled.toSet(), {500});
    });

    test('des images qui s’affichent avec la position : aucun échelon',
        () async {
      final frozen = _FrozenPlayer()
        ..moving = true
        ..countFrames = true
        ..framesStep = 24;
      await frozen.seconds(30);
      expect(frozen.ran, isEmpty);
    });

    test('en pause, ou en pause imposée par le système, rien ne bouge',
        () async {
      final frozen = _FrozenPlayer()..advancing = false;
      await frozen.seconds(30);
      expect(frozen.ran, isEmpty);
    });
  });
}

/// Un lecteur figé, relevé chaque seconde par la minuterie du test.
class _FrozenPlayer {
  bool busy = false;
  bool advancing = true;
  bool moving = false;
  bool countFrames = false;
  int frames = 500;
  int framesStep = 0;
  final List<int?> sampled = [];
  int positionMs = 2159000;
  final List<int> frozenAt = [];
  final List<(RescueStep, int)> ran = [];
  final List<_ManualTimer> timers = [];
  void Function(Timer)? _tick;

  late final PlaybackRescue rescue = PlaybackRescue(
    waiting: () => false,
    busy: () => busy,
    positionSeconds: () => positionMs ~/ 1000,
    alive: () => true,
    run: (step, seconds) async {
      ran.add((step, seconds));
      return true;
    },
    schedule: (_, callback) {
      final timer = _ManualTimer(callback);
      timers.add(timer);
      return timer;
    },
    advancing: () => advancing,
    positionMs: () => positionMs,
    onFrozen: frozenAt.add,
    frames: countFrames ? () async => frames : null,
    onSample: sampled.add,
    every: (_, tick) {
      _tick = tick;
      return _ManualTimer(() {});
    },
  );

  /// [count] secondes de lecture, un relevé chacune.
  Future<void> seconds(int count) async {
    rescue.nextStep; // Construit le rattrapage, donc sa minuterie.
    for (var i = 0; i < count; i++) {
      if (moving) positionMs += 1000;
      _tick!(_ManualTimer(() {}));
      frames += framesStep;
      await pumpEventQueue();
    }
  }

  /// Le délai de l'échelon en cours arrive à son terme.
  Future<void> elapse() async {
    timers.lastWhere((timer) => timer.isActive).fire();
    await pumpEventQueue();
  }
}
