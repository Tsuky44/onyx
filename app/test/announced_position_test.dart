@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/hooks/announced_position.dart';

void main() {
  const target = Duration(minutes: 20);
  late Duration now;
  late AnnouncedPosition announced;

  setUp(() {
    now = const Duration(hours: 2);
    announced = AnnouncedPosition(clock: () => now);
  });

  test('sans changement de source, la position du moteur passe telle quelle',
      () {
    expect(announced.of(target), target);
    expect(announced.of(Duration.zero), Duration.zero);
  });

  test('pendant l’ouverture, seul l’endroit où l’on va s’annonce', () {
    announced.begin(target);
    expect(announced.of(const Duration(seconds: 12)), target);
    expect(announced.of(Duration.zero), target);
    expect(announced.of(target + const Duration(seconds: 1)), target,
        reason: 'l’ancienne source défile encore');
  });

  // AetherEngine rend la main avant d'avoir chargé.
  test('après l’ouverture, une position périmée ne passe toujours pas', () {
    announced
      ..begin(target)
      ..settle();
    expect(announced.of(target), target, reason: 'posée par le contrôleur');
    expect(announced.of(const Duration(seconds: 12)), target);
    expect(announced.of(Duration.zero), target);
  });

  // Le démarrage au point de reprise : la barre y est posée, puis le moteur
  // rapporte 0:00 en chargeant, puis le point lui-même une fois lancé.
  test('au démarrage, le 0:00 du chargement ne ramène pas la barre au début',
      () {
    announced.begin(target);
    expect(announced.of(Duration.zero), target, reason: 'ouverture en cours');
    announced.settle();
    expect(announced.of(Duration.zero), target, reason: 'pas encore chargé');
    expect(announced.of(target), target, reason: 'en pause, au point même');
    final playing = target + const Duration(milliseconds: 250);
    expect(announced.of(playing), playing, reason: 'la lecture est partie');
  });

  test('le moteur arrivé, sa position fait foi', () {
    announced
      ..begin(target)
      ..settle();
    final landed = target - const Duration(milliseconds: 1800);
    expect(announced.of(landed), landed, reason: 'l’image clé d’avant');
    expect(announced.of(const Duration(minutes: 3)), const Duration(minutes: 3),
        reason: 'un saut ensuite est un vrai saut');
  });

  test('une ouverture qui n’aboutit pas ne fige pas la position', () {
    announced
      ..begin(target)
      ..settle();
    now += AnnouncedPosition.limit - const Duration(milliseconds: 1);
    expect(announced.of(Duration.zero), target);
    now += const Duration(milliseconds: 1);
    expect(announced.of(Duration.zero), Duration.zero);
  });

  test('une recherche pendant l’ouverture s’annonce aussitôt', () {
    const sought = Duration(minutes: 45);
    announced.begin(target);
    announced.retarget(sought);
    expect(announced.of(Duration.zero), sought);
    announced.settle();
    expect(announced.of(const Duration(seconds: 12)), sought);

    announced.release();
    announced.retarget(target);
    expect(announced.of(Duration.zero), Duration.zero,
        reason: 'hors d’une ouverture, c’est le moteur qui dit où il est');
  });

  test('une ouverture ratée rend la parole au moteur', () async {
    await expectLater(
      announced.hold<void>(target, () async => throw StateError('refusée')),
      throwsStateError,
    );
    expect(announced.of(Duration.zero), Duration.zero);
  });

  test('une ouverture réussie rend son résultat et attend l’atterrissage',
      () async {
    final opened = await announced.hold(target, () async {
      expect(announced.of(Duration.zero), target);
      return true;
    });
    expect(opened, isTrue);
    expect(announced.of(Duration.zero), target);
  });

  // Rouvrir une source par un autre chemin enverrait au serveur les positions
  // que le moteur rapporte pendant l'ouverture.
  test('tout ce qui rouvre une source en cours de lecture l’annonce', () {
    const hooks = 'lib/screens/player/hooks';
    String read(String name) => File('$hooks/$name').readAsStringSync();

    final hls = read('player_controller_hls.dart');
    expect(hls, contains('announced.hold(position, () => _reopenDirectPlay('));
    expect(hls, contains('announced.begin(position);'));
    expect(hls, contains('announced.settle();'));
    expect(hls, contains('announced.release();'));
    expect('announced.retarget('.allMatches(hls), hasLength(2),
        reason: 'les deux recherches, à la seconde et à la milliseconde');
    expect(read('player_controller_cut.dart'),
        matches(RegExp(r'announced\.hold\([\s\S]*_reopenSource\(seconds\)')));
    expect(read('player_controller_transport.dart'),
        contains('position: announced.of(position)'));
    // La barre de lecture aussi : ouverte au point de reprise, elle retombait
    // une seconde à 0:00 pendant que le moteur chargeait.
    final startup = read('player_controller_startup.dart');
    expect(startup, contains('position = announced.of('),
        reason: 'la position affichée passe par le même filtre');
    expect(startup, contains('announced.begin(position);'),
        reason: 'la première ouverture au point de reprise le tient');
    expect(startup, contains('announced.settle();'));
    expect(startup, contains('announced.release();'));

    final opening = <String>[];
    for (final file in Directory(hooks).listSync().whereType<File>()) {
      final name = file.path.replaceAll('\\', '/').split('/').last;
      if (file.readAsStringSync().contains('session.open(')) opening.add(name);
    }
    expect(
      opening,
      unorderedEquals([
        'player_controller_hls.dart',
        'player_controller_cut.dart',
        // La première ouverture, tenue quand elle part d'un point de reprise.
        'player_controller_startup.dart',
      ]),
      reason: 'Un nouveau chemin rouvre la source : il doit tenir la position '
          'annoncée (AnnouncedPosition).',
    );
  });
}
