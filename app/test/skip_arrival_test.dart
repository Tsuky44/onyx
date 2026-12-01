import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/skip_arrival.dart';
import 'package:onyx/screens/player/playback/timeline_previews.dart';

/// Un PNG d'un pixel : de quoi décoder une image dans un test.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// L'image où un saut d'intro arrive se charge d'avance, une fois, et un
/// serveur qui ne la connaît pas n'est pas sollicité en boucle.
void main() {
  testWidgets('demande chaque cible une fois, et garde son image prête',
      (tester) async {
    final asked = <int>[];
    var ready = 0;
    final arrival = SkipArrival(
      fetch: (second) async {
        asked.add(second);
        return _png;
      },
      onReady: () => ready++,
    );
    addTearDown(arrival.dispose);

    // Le décodage d'une image est un vrai travail asynchrone.
    await tester.runAsync(() async {
      await arrival.prepare(118);
      await arrival.prepare(118);
    });

    expect(asked, [118]);
    expect(ready, 1);
    expect(arrival.imageAt(118), isNotNull);
    expect(arrival.imageAt(60), isNull);
    expect(arrival.canFlyTo(118), isFalse,
        reason: 'aucune pastille ne la montre');
  });

  test('un serveur sans cette image n’est plus sollicité après trois échecs',
      () async {
    var asked = 0;
    final arrival = SkipArrival(
      fetch: (second) async {
        asked++;
        throw StateError('no such picture');
      },
      onReady: () {},
    );
    for (var second = 0; second < 6; second++) {
      await arrival.prepare(second);
    }
    expect(asked, 3);
    expect(arrival.imageAt(0), isNull);
    arrival.dispose();
  });

  testWidgets('les aperçus de la barre la portent, et préviennent quand elle '
      'arrive', (tester) async {
    final previews = TimelinePreviews(
      open: () async => const <String, dynamic>{},
      fetch: (index) async => _png,
      fetchExact: (second) async => _png,
    );
    var notified = 0;
    previews.addListener(() => notified++);

    await tester.runAsync(() => previews.arrival!.prepare(42));
    expect(notified, 1);
    expect(previews.arrival!.imageAt(42), isNotNull);

    previews.dispose();
    expect(previews.arrival!.imageAt(42), isNull,
        reason: 'libérée avec les aperçus');
  });

  test('sans rien pour la demander, pas d’image d’arrivée', () {
    final previews = TimelinePreviews(
      open: () async => const <String, dynamic>{},
      fetch: (index) async => _png,
    );
    expect(previews.arrival, isNull);
    previews.dispose();
  });
}
