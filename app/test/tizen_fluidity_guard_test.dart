import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ce qui rendait l'app inutilisable sur un téléviseur Samsung, et qui ne se
/// voit ni sur un ordinateur ni sur une Apple TV. Voir l'ADR
/// 2026-12-22-tsuky-fluidite-sur-tizen.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('aucune trace n’est écrite à chaque touche de la télécommande', () {
    const allowed = {
      // Le journal D-pad, muet sauf si on l'allume.
      'tv_dpad_log.dart',
      // Des pannes du canal natif, écrites quand elles arrivent.
      'tv_mode.dart',
      'tv_navigation_sound.dart',
      'tv_touchpad.dart',
    };
    final traces = [
      for (final file in Directory('lib/tv').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !allowed.contains(file.uri.pathSegments.last) &&
            RegExp(r'\b(debugPrint|print)\(').hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(
      traces,
      isEmpty,
      reason: 'Une trace de débogage oubliée dans le focus TV part à chaque '
          'flèche, en release aussi. Passe par `TvDpadLog`.',
    );
  });

  test('l’arbre d’accessibilité web ne s’allume pas sur un téléviseur', () {
    final forced = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (file.readAsStringSync().contains('.ensureSemantics()')) file,
    ];
    expect(forced.map((f) => f.uri.pathSegments.last), ['login_screen.dart']);
    expect(
      forced.single.readAsStringSync(),
      matches(RegExp(
          r'if \(kIsWeb && !AppPlatform\.isWebTv\) \{\s+_webSemantics = ')),
      reason: 'Le moteur web ne l’éteint plus une fois allumé : toute l’app '
          'se double alors en HTML, à chaque image.',
    );
  });

  test('les onglets ne se montent pas d’avance en mode léger', () {
    expect(
      read('lib/screens/shell/main_shell.dart'),
      contains('if (mounted && !LiteMode.isLite) _warmOtherTabs();'),
    );
  });

  test('la console Tizen se tait avant tout autre script', () {
    final scripts = RegExp(r'<script[^>]*src="([^"]+)"')
        .allMatches(read('web/index.html'))
        .map((m) => m.group(1));
    expect(scripts.first, 'tizen_console.js');
  });
}
