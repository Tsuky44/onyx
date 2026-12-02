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

  test('aucune image de la barre de lecture ne passe pour celle du film', () {
    for (final name in [
      'hooks/use_intro_skip_fade.dart',
      'widgets/intro_fade_veil.dart',
      'widgets/skip_arrival_flight.dart',
      'widgets/onyx/onyx_skip_intro_button.dart',
      'widgets/onyx/onyx_skip_intro_peek.dart',
    ]) {
      expect(read(name), isNot(matches(RegExp(r'\bOverlay(Entry|Portal)?\b'))),
          reason: 'Posée sur la page, une image survivrait au lecteur et '
              'couvrirait l’écran qu’on rejoint ($name).');
    }
    expect(read('widgets/skip_arrival_flight.dart'),
        isNot(contains('.imageFor(')),
        reason: 'Ce qui s’ouvre sur l’écran est l’image exacte de l’arrivée '
            '(`SkipArrival.imageAt`), jamais une vignette de la barre.');

    final shownBy = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.readAsStringSync().contains('.imageFor('))
        .map((file) => file.uri.pathSegments.last)
        .toSet();
    expect(
      shownBy,
      {'onyx_progress_bar.dart', 'onyx_skip_intro_peek.dart'},
      reason: 'Les images de la barre de lecture se montrent en vignette, sous '
          'le pointeur et dans la pastille. Ailleurs, elles passeraient pour '
          'l’image du film, dont elles n’ont ni l’instant ni le cadrage.',
    );
  });

  test('l’image d’arrivée se charge pendant le compte à rebours et s’ouvre '
      'par-dessus le chrome', () {
    final screen = read('player_screen.dart');
    final chrome = screen.indexOf('_buildChrome(isTv)');
    final ring = screen.indexOf('_buildLoadingRing(isTv),');
    final flight = screen.indexOf('_buildSkipArrival()');
    final question = screen.indexOf('StillWatchingPrompt(');

    expect(flight, greaterThan(chrome),
        reason: 'Sous le chrome, elle sortirait de derrière la pastille.');
    expect(flight, greaterThan(ring),
        reason: 'Sous l’anneau, la recherche du saut se verrait tourner.');
    expect(question, greaterThan(flight),
        reason: 'Une question posée reste au-dessus de tout.');
    expect(screen, contains('hasArrival: (target) =>'),
        reason: 'Sans elle le fondu ne sait pas qu’une image est prête.');
    expect(read('player_screen_flow.dart'),
        contains('if (target > now) unawaited(arrival.prepare(target));'),
        reason: 'Demandée au moment du saut, elle arriverait après lui : la '
            'pastille doit l’avoir dès qu’elle se montre.');
    expect(read('player_screen_flow.dart'), contains('_prepareSkipArrivals();'));
    expect(read('player_screen_chrome.dart'),
        contains('fit: engineVideoFit(_displayMode.fit),'),
        reason: 'À une autre place que l’image du film, elle sauterait en lui '
            'rendant l’écran.');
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

  test('aucun anneau d’attente ne se montre derrière un saut couvert, ni sur '
      'le film qui en repart', () {
    expect(read('player_screen_chrome.dart'),
        contains('bool get _awaitingPicture => _engineWaits && '
            '!_introFade.holdsScreen;'),
        reason: 'Allumé sous l’image d’arrivée, l’anneau restait le temps de '
            'son fondu sur le film qui reprenait.');
    expect(read('player_screen.dart'), contains('waiting: () => _engineWaits,'),
        reason: 'Rendu pendant que le moteur attend, l’écran montrerait '
            'l’anneau aussitôt.');
    expect(read('player_screen_flow.dart'),
        contains('seekToAbsoluteSeconds(target, quiet: introSkip)'),
        reason: 'mpv se dit en tampon une fois reparti : seul un film qui '
            'n’avance pas mérite l’anneau.');
    expect(read('player_screen.dart'),
        contains('_introFade.arrival.addListener(_rebuild);'),
        reason: 'Rendu par la garde sur un film figé, l’écran ne se '
            'redessinait pas : ni image, ni anneau.');
    expect(read('player_screen_flow.dart'),
        contains('awaitingPicture: _engineWaits,'),
        reason: 'La sortie doit voir l’attente même cachée : sinon elle reste '
            'figée sur le serveur, et un second Retour dépile deux écrans.');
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
