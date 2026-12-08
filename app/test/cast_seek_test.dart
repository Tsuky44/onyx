import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/services/cast/cast_seek.dart';

void main() {
  // Session ouverte à 600 s du fichier, le téléviseur en lit la 900e.
  CastSeekPlan plan(int target) =>
      CastSeekPlan.of(target: target, sessionStart: 600, playing: 900);

  test('reculer dans ce que la session a déjà écrit reste dans la session', () {
    expect(plan(890), isA<CastSeekWithin>().having((p) => p.offset, 'offset', 290));
    expect(plan(600), isA<CastSeekWithin>().having((p) => p.offset, 'offset', 0));
  });

  test('avancer de quelques secondes reste dans la session', () {
    expect(plan(910), isA<CastSeekWithin>().having((p) => p.offset, 'offset', 310));
    expect(plan(900 + CastSeekPlan.aheadInSession), isA<CastSeekWithin>());
  });

  test('plus loin que ce que le serveur a sûrement écrit, il faut une '
      'session neuve à cet endroit', () {
    expect(plan(900 + CastSeekPlan.aheadInSession + 1),
        isA<CastSeekReopen>().having((p) => p.start, 'start', 931));
    expect(plan(4000), isA<CastSeekReopen>().having((p) => p.start, 'start', 4000));
  });

  test('avant le début de la session, il faut une session neuve', () {
    expect(plan(599), isA<CastSeekReopen>().having((p) => p.start, 'start', 599));
    expect(plan(0), isA<CastSeekReopen>().having((p) => p.start, 'start', 0));
  });
}
