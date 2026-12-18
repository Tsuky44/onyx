import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/first_frame_edge.dart';

void main() {
  group('FirstFrameEdge', () {
    test('signale la première image une seule fois par ouverture', () {
      final edge = FirstFrameEdge();
      expect(edge.rises(false), isFalse);
      expect(edge.rises(true), isTrue);
      // Le natif republie son état à chaque événement et à chaque relevé.
      expect(edge.rises(true), isFalse);
      expect(edge.rises(true), isFalse);
    });

    test(
        'une nouvelle ouverture, qui fait retomber le drapeau, se signale à nouveau',
        () {
      final edge = FirstFrameEdge();
      edge.rises(true);
      expect(edge.rises(false), isFalse);
      expect(edge.rises(true), isTrue);
    });

    test('un état ancien encore en route ne passe pas pour une nouvelle image',
        () {
      final edge = FirstFrameEdge();
      edge.rises(true);
      // Ouverture suivante côté Dart, mais l'état du film précédent arrive
      // encore : sans front montant, rien n'est signalé.
      expect(edge.rises(true), isFalse);
    });
  });
}
