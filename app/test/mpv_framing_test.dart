import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/mpv_native_surface.dart';

/// Dans la vue native, c'est mpv qui cadre l'image : le cadrage choisi à
/// l'écran doit lui arriver sous forme d'options, sinon il resterait figé.
void main() {
  test('contain garde le rapport et laisse les bandes', () {
    expect(MpvFraming.properties(BoxFit.contain, null), {
      'keepaspect': 'yes',
      'panscan': '0.0',
      'video-aspect-override': 'no',
      'video-zoom': '0.0000',
      'video-pan-x': '0.0000',
      'video-pan-y': '0.0000',
    });
  });

  test('cover remplit l\'écran en recadrant', () {
    expect(MpvFraming.properties(BoxFit.cover, null)['panscan'], '1.0');
    expect(MpvFraming.properties(BoxFit.cover, null)['keepaspect'], 'yes');
  });

  test('fill étire sans garder le rapport', () {
    expect(MpvFraming.properties(BoxFit.fill, null)['keepaspect'], 'no');
  });

  // Avec la place connue, le cadre se dit à mpv en zoom (log₂) depuis
  // l'image entière, pas en panscan (ADR-0067).
  test('remplir la hauteur zoome un film large, pas un film étroit', () {
    const tv = Size(1920, 1080);
    final wide = MpvFraming.properties(BoxFit.fitHeight, 2.39, box: tv);
    expect(wide['panscan'], '0.0');
    expect(wide['video-zoom'], '0.4269');
    expect(wide['video-pan-x'], '0.0000');
    expect(wide['video-pan-y'], '0.0000');
    expect(
      MpvFraming.properties(BoxFit.fitHeight, 4 / 3, box: tv)['video-zoom'],
      '0.0000',
    );
  });

  // La vignette de l'épisode suivant : la fenêtre de mpv ne couvre que la part
  // visible de la surface, et l'image doit y garder sa place (ADR-0061).
  test('la fenêtre réduite à une part de la place y garde l’image', () {
    const screen = Size(1920, 1536);
    // Juste l'image, sans les bandes du haut et du bas : mpv la pose entière.
    final bandless = MpvFraming.properties(
      BoxFit.contain,
      16 / 9,
      box: screen,
      window: const Rect.fromLTWH(0, 228, 1920, 1080),
    );
    expect(bandless['video-zoom'], '0.0000');
    expect(bandless['video-pan-x'], '0.0000');
    expect(bandless['video-pan-y'], '0.0000');

    // Le quart haut gauche de l'image : deux fois plus grande, décalée d'un
    // quart vers le bas à droite.
    final corner = MpvFraming.properties(
      BoxFit.contain,
      16 / 9,
      box: screen,
      window: const Rect.fromLTWH(0, 228, 960, 540),
    );
    expect(corner['video-zoom'], '1.0000');
    expect(corner['video-pan-x'], '0.2500');
    expect(corner['video-pan-y'], '0.2500');
  });

  test('sans place connue, seul cover rogne', () {
    expect(
      MpvFraming.properties(BoxFit.fitHeight, 2.39)['panscan'],
      '0.0',
    );
    expect(MpvFraming.properties(BoxFit.cover, 2.39)['panscan'], '1.0');
  });

  test('un rapport imposé passe à mpv, un rapport nul non', () {
    expect(
      MpvFraming.properties(BoxFit.contain, 2.39)['video-aspect-override'],
      '2.39',
    );
    expect(
      MpvFraming.properties(BoxFit.contain, 0)['video-aspect-override'],
      'no',
    );
  });
}
