@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ce que l'écran du lecteur doit au fondu de l'intro, et qu'aucun test ne
/// peut lui faire jouer : `PlayerScreen` ne se monte pas sans moteur ni
/// serveur. Les règles sont éprouvées dans `intro_skip_fade_test.dart` ; ici,
/// seulement que l'écran passe bien par elles. Une fusion qui perdrait un de
/// ces appels laisserait un écran noir ou un film muet.
void main() {
  String read(String name) =>
      File('lib/screens/player/$name').readAsStringSync();

  test('le voile est au-dessus de l’image et sous la pastille', () {
    final screen = read('player_screen.dart');
    final stage = screen.indexOf('PlayerVideoStage(');
    final veil = screen.indexOf('IntroFadeVeil(fade: _introFade)');
    final chrome = screen.indexOf('_buildChrome(isTv)');

    expect(stage, isNonNegative);
    expect(veil, greaterThan(stage),
        reason: 'Sous l’image, le voile n’éteint rien.');
    expect(chrome, greaterThan(veil),
        reason: 'Au-dessus du chrome, il éteint la pastille avec l’image.');
  });

  test('rien d’autre que la vidéo et le noir ne se voit pendant le saut', () {
    for (final name in [
      'hooks/use_intro_skip_fade.dart',
      'widgets/intro_fade_veil.dart',
      'widgets/onyx/onyx_skip_intro_button.dart',
      'widgets/onyx/onyx_skip_intro_strip.dart',
    ]) {
      expect(read(name), isNot(matches(RegExp(r'\bOverlay(Entry|Portal)?\b'))),
          reason: 'Une image de la barre de lecture posée sur la page '
              'recouvrait la vidéo au moment du saut : un autre plan, en '
              'plein cadre ($name).');
    }

    final shownBy = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.readAsStringSync().contains('.imageFor('))
        .map((file) => file.uri.pathSegments.last)
        .toSet();
    expect(
      shownBy,
      {'onyx_progress_bar.dart', 'onyx_skip_intro_strip.dart'},
      reason: 'Les images de la barre de lecture se montrent en vignette, sous '
          'le pointeur et dans la pastille. Ailleurs, elles passeraient pour '
          'l’image du film, dont elles n’ont ni l’instant ni le cadrage.',
    );
  });

  test('le saut attend le noir, et rien ne se propose derrière', () {
    final flow = read('player_screen_flow.dart');
    expect(flow, contains('if (!await _introFade.beginSkip('),
        reason: 'Parti avant le noir, le saut se verrait.');
    expect(flow, contains('if (_introFade.awaitsBlack) return;'),
        reason: 'Le second clic d’un double clic sur la pastille mettrait le '
            'film en pause, et annulerait le saut.');
    expect('forgetSkip();'.allMatches(flow), hasLength(2),
        reason: 'Un saut refusé, ou demandé et raté : la pastille revient.');
    expect(flow, contains('_playerController.hasFirstFrame && '
        '!_introFade.holdsScreen'),
        reason: 'L’intro qui suit un récap armerait son compte à rebours sur '
            'la cible annoncée, avant que l’image n’y soit.');
  });

  test('le son est rendu avant que le moteur ne le soit', () {
    final screen = read('player_screen.dart');
    final fade = screen.indexOf('_introFade.dispose();');
    final engine = screen.indexOf('_playerController.dispose();');
    expect(fade, isNonNegative);
    expect(engine, greaterThan(fade));
  });

  test('tout ce qui déplace ou arrête la lecture rend l’image et le son', () {
    final flow = read('player_screen_flow.dart');
    final startup = read('player_screen_startup.dart');
    final chrome = read('player_screen_chrome.dart');

    expect(flow, contains('if (!introSkip) _introFade.interrupt();'),
        reason: 'une recherche');
    expect(flow, contains('_introFade.notePosition('),
        reason: 'l’atterrissage du saut');
    expect('_introFade.cut();'.allMatches(flow), hasLength(3),
        reason: 'l’épisode suivant, le remplacement du lecteur, la sortie');
    expect(startup, contains('if (!_wantsPlayback) _introFade.interrupt();'),
        reason: 'une pause');
    expect('_introFade.interrupt();'.allMatches(startup), hasLength(2),
        reason: 'une pause et une panne');
    expect('_introFade.interrupt();'.allMatches(chrome), hasLength(3),
        reason: 'un doigt sur la barre et les deux petites fenêtres');
    expect(read('player_screen_overlays.dart'),
        contains('_introFade.follow(_episodeNav);'),
        reason: 'le compte à rebours');
  });

  test('le fondu ne connaît que le gain, jamais le volume de la personne', () {
    for (final name in [
      'hooks/use_intro_skip_fade.dart',
      'widgets/intro_fade_veil.dart',
    ]) {
      expect(read(name), isNot(contains('setVolume')), reason: name);
    }
  });

  test('chaque moteur tient le volume choisi à part du gain', () {
    for (final name in [
      'playback/mpv_playback_session.dart',
      'playback/exo_playback_session.dart',
      'playback/aether_playback_session.dart',
      'playback/webos_playback_session_web.dart',
    ]) {
      final source = read(name);
      expect(source, contains('double get volume => _volume.chosen;'),
          reason: 'Sans lui, le curseur et l’épisode suivant liraient le '
              'volume éteint par le fondu ($name).');
      expect(source, contains('_volume.fade(gain)'), reason: name);
    }
    expect(read('playback/mpv_playback_session.dart'),
        contains('await _volume.restore();'),
        reason: 'L’instance mpv mise en commun garde son volume : rendue en '
            'plein fondu, elle jouerait le film suivant en sourdine.');
  });
}
