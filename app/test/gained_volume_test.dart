import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/gained_volume.dart';

/// Le fondu d'un saut d'intro baisse le moteur, jamais le volume que la
/// personne a choisi.
void main() {
  late List<double> engine;
  late GainedVolume volume;

  setUp(() {
    engine = [];
    volume = GainedVolume(apply: (v) async => engine.add(v));
  });

  test('un gain baisse le moteur, pas le volume choisi', () async {
    await volume.choose(80);
    await volume.fade(0.5);
    expect(engine.last, 40);
    expect(volume.chosen, 80);

    await volume.fade(0);
    expect(engine.last, 0);
    expect(volume.chosen, 80, reason: 'le curseur ne doit pas bouger');

    await volume.fade(1);
    expect(engine.last, 80);
  });

  test('un volume changé pendant le fondu est celui qui revient', () async {
    await volume.choose(80);
    await volume.fade(0.5);
    await volume.choose(30);
    expect(engine.last, 15, reason: 'le fondu continue sur le nouveau volume');
    expect(volume.chosen, 30);
    await volume.fade(1);
    expect(engine.last, 30);
  });

  test('un son coupé reste coupé, sans un appel au moteur', () async {
    await volume.choose(0);
    engine.clear();
    await volume.fade(0.5);
    await volume.fade(0);
    await volume.fade(1);
    expect(engine, isEmpty);
    expect(volume.chosen, 0);
  });

  test('coupé pendant le fondu, il le reste quand le gain revient', () async {
    await volume.choose(80);
    await volume.fade(0.3);
    await volume.choose(0);
    await volume.fade(1);
    expect(engine.last, 0);
    expect(volume.chosen, 0);
  });

  test('rétabli pendant le fondu, il revient au volume demandé', () async {
    await volume.choose(0);
    await volume.fade(0);
    await volume.choose(60);
    expect(engine.last, 0);
    await volume.fade(1);
    expect(engine.last, 60);
  });

  test('un moteur rendu en plein fondu retrouve le volume choisi', () async {
    await volume.choose(70);
    await volume.fade(0.1);
    await volume.restore();
    expect(engine.last, 70);

    engine.clear();
    await volume.restore();
    expect(engine, isEmpty, reason: 'rien à rendre hors fondu');
  });

  test('un moteur qui refuse ne retient pas sa libération', () async {
    var refuse = false;
    final fragile = GainedVolume(apply: (_) async {
      if (refuse) throw StateError('moteur fermé');
    });
    await fragile.fade(0);
    refuse = true;
    await fragile.restore();
  });

  group('un moteur qui tient son volume (mpv)', () {
    test('est relu tant qu’aucun fondu n’a eu lieu', () async {
      var state = 55.0;
      final mpv = GainedVolume(
        apply: (v) async => state = v,
        read: () => state,
      );
      expect(mpv.chosen, 55);
      state = 40;
      expect(mpv.chosen, 40);
      await mpv.fade(0.5);
      expect(state, 20);
      expect(mpv.chosen, 40);
    });

    test('rapporte son volume en retard : l’épisode suivant n’hérite pas du '
        'silence', () async {
      // Le moteur n'a pas encore pris le retour du gain à 1.
      var state = 100.0;
      var lagging = false;
      final mpv = GainedVolume(
        apply: (v) async {
          if (!lagging) state = v;
        },
        read: () => state,
      );
      await mpv.fade(0);
      expect(state, 0);
      lagging = true;
      await mpv.fade(1);
      expect(state, 0);
      expect(mpv.chosen, 100);
    });
  });
}
