import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/stall_trace.dart';

/// Une lecture voulue qui ne défile pas laisse une ligne toutes les dix
/// secondes ; une lecture saine n'en laisse aucune.
void main() {
  late List<String> lines;
  late int positionMs;
  late bool wanted;
  late StallTrace trace;

  setUp(() {
    lines = [];
    positionMs = 1052000;
    wanted = true;
    trace = StallTrace(
      wanted: () => wanted,
      positionMs: () => positionMs,
      engine: () => 'moteur en lecture, tampon +12s, Direct Play',
      log: lines.add,
    );
  });

  /// [count] relevés d'une seconde.
  void run(int count, {int stepMs = 1000, int? frames, int framesStep = 0}) {
    for (var i = 0; i < count; i++) {
      trace.sample(frames == null ? null : frames + i * framesStep);
      positionMs += stepMs;
    }
  }

  test('une lecture saine n’écrit rien', () {
    run(60, frames: 1000, framesStep: 24);
    expect(lines, isEmpty);
  });

  test('une position qui avance sans image laisse une ligne par fenêtre', () {
    run(21, frames: 1000);
    expect(lines, hasLength(2));
    expect(
      lines.first,
      'Player: lecture voulue à 1062s qui ne défile pas — position +10.0 s '
      'en 10 s, images +0, moteur en lecture, tampon +12s, Direct Play',
    );
  });

  test('une position immobile, sans compte d’images, est dite aussi', () {
    run(11, stepMs: 0);
    expect(
        lines.single, contains('position +0.0 s en 10 s, images non comptées'));
  });

  test('une pause voulue n’écrit rien', () {
    wanted = false;
    run(60, stepMs: 0);
    expect(lines, isEmpty);
  });
}
