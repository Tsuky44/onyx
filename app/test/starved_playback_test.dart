import 'package:flutter_test/flutter_test.dart';

import 'package:onyx/screens/player/playback/starved_playback.dart';

class _Player {
  bool starving = true;
  int position = 4200000;
  int ahead = 0;
  final List<int> starved = [];

  late final StarvedPlayback watch = StarvedPlayback(
    starving: () => starving,
    positionMs: () => position,
    aheadMs: () => ahead,
    onStarved: starved.add,
  );

  void seconds(int count, {int fill = 0, int play = 0}) {
    for (var i = 0; i < count; i++) {
      ahead += fill;
      position += play;
      watch.sample();
    }
  }
}

/// Vu sur une Apple TV : l'anneau se pose en plein film, puis la lecture
/// s'arrête et ne repart jamais.
void main() {
  test('un tampon vide où plus rien n’arrive se rouvre après vingt secondes',
      () {
    final player = _Player()..seconds(20);
    expect(player.starved, isEmpty);
    player.seconds(1);
    expect(player.starved, [20]);
  });

  test('une ligne lente dont la réserve grossit n’est pas rouverte', () {
    final player = _Player()..seconds(120, fill: 50);
    expect(player.starved, isEmpty);
  });

  test('un moteur qui se dit en tampon pendant que l’image défile non plus',
      () {
    final player = _Player()..seconds(120, play: 1000);
    expect(player.starved, isEmpty);
  });

  test('une pause ou une reprise remet le compte à zéro', () {
    final player = _Player()..seconds(15);
    player.starving = false;
    player.seconds(1);
    player.starving = true;
    player.seconds(20);
    expect(player.starved, isEmpty);
  });

  test('toujours muette, elle se resignale au lieu de se taire', () {
    final player = _Player()..seconds(42);
    expect(player.starved, [20, 20]);
  });
}
