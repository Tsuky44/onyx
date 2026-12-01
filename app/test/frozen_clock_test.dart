import 'package:flutter_test/flutter_test.dart';

import 'package:onyx/screens/player/playback/frozen_clock.dart';

/// Vu sur un Galaxy S21 en séance partagée : treize minutes « en lecture » sur
/// une image fixe, sans tampon ni erreur, pendant que la séance la faisait
/// sauter vers les autres toutes les deux secondes.
void main() {
  /// [count] relevés d'une seconde, la position avançant de [stepMs] à chacun.
  /// Vrai si l'un d'eux a dit la lecture figée.
  bool run(FrozenClock clock, int count,
      {required int fromMs, int stepMs = 0, bool advance = true}) {
    var became = false;
    for (var i = 0; i < count; i++) {
      became |= clock.observe(
          shouldAdvance: advance, positionMs: fromMs + i * stepMs);
    }
    return became;
  }

  test('une lecture qui défile ne se fige jamais', () {
    final clock = FrozenClock();
    expect(run(clock, 60, fromMs: 0, stepMs: 1000), isFalse);
    expect(clock.frozen, isFalse);
  });

  test('ralentie de 8 % par la séance, elle défile encore', () {
    final clock = FrozenClock();
    expect(run(clock, 30, fromMs: 0, stepMs: 920), isFalse);
  });

  test('une position immobile six secondes est figée, dite une seule fois',
      () {
    final clock = FrozenClock();
    // L'ancrage, puis cinq relevés immobiles : pas encore.
    expect(run(clock, 6, fromMs: 2159000), isFalse);
    expect(clock.observe(shouldAdvance: true, positionMs: 2159000), isTrue);
    expect(clock.frozen, isTrue);
    expect(run(clock, 10, fromMs: 2159000), isFalse,
        reason: 'la lecture figée ne se redit pas à chaque relevé');
    expect(clock.frozen, isTrue);
  });

  test('les recalages de la séance ne font pas passer une image fixe pour '
      'une lecture', () {
    final clock = FrozenClock();
    var position = 2159000;
    var became = false;
    for (var second = 0; second < 8; second++) {
      if (second.isEven && second > 0) {
        // La séance cherche vers les autres, deux secondes plus loin.
        position += 2000;
        clock.expectJumpTo(position);
      }
      became |= clock.observe(shouldAdvance: true, positionMs: position);
    }
    expect(became, isTrue);
  });

  test('une recherche suivie d’une lecture qui défile n’est pas figée', () {
    final clock = FrozenClock();
    run(clock, 3, fromMs: 100000, stepMs: 1000);
    clock.expectJumpTo(600000);
    expect(run(clock, 20, fromMs: 600000, stepMs: 1000), isFalse);
  });

  test('un bond qui n’arrive pas ne masque rien', () {
    final clock = FrozenClock();
    clock.observe(shouldAdvance: true, positionMs: 50000);
    clock.expectJumpTo(900000);
    expect(run(clock, 6, fromMs: 50000), isTrue);
  });

  test('en tampon, en pause ou en ouverture, le compte repart de zéro', () {
    final clock = FrozenClock();
    run(clock, 5, fromMs: 1000);
    clock.observe(shouldAdvance: false, positionMs: 1000);
    expect(run(clock, 6, fromMs: 1000), isFalse);
    expect(clock.observe(shouldAdvance: true, positionMs: 1000), isTrue);
  });

  test('une lecture figée qui repart ne l’est plus', () {
    final clock = FrozenClock();
    run(clock, 7, fromMs: 1000);
    expect(clock.frozen, isTrue);
    clock.observe(shouldAdvance: true, positionMs: 2000);
    expect(clock.frozen, isFalse);
  });
}
