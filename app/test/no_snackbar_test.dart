@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Fichiers autorisés à parler d'un `SnackBar`, et pourquoi.
///
/// La liste doit rester courte, et chaque entrée doit s'expliquer. Y ajouter un
/// fichier « pour que le test passe » est exactement ce que ce test existe pour
/// empêcher.
/// Vide aujourd'hui ; `SnackBarThemeData` du thème ne compte pas.
const Map<String, String> _allowed = {};

void main() {
  // Une barre de Material ne sait pas attendre la fin d'un film : posée par
  // le messager de la racine, elle s'affichait sur le lecteur. Les messages
  // passent par `Notices` (ADR 2026-12-08-fytroz-notifications-ancrees-et-cloche),
  // qui les retient pendant une lecture et les fait naître du geste.
  test('aucun écran ne montre de SnackBar : tout passe par Notices', () {
    final offenders = <String>[];
    final pattern = RegExp(r'\b(showSnackBar|SnackBar\(|SnackBarAction\()');

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (!pattern.hasMatch(source)) continue;
      // La liste blanche est écrite en barres obliques ; Windows rend des
      // barres inverses.
      final path = entity.path.replaceAll('\\', '/');
      if (_allowed.containsKey(path)) continue;
      offenders.add(path);
    }

    expect(
      offenders,
      isEmpty,
      reason: 'Ces fichiers montrent un SnackBar. Utilisez Notices.confirm '
          '(réponse à un geste) ou Notices.announce (ce qui arrive sans '
          'geste, rangé dans la cloche) : lib/services/notices/notices.dart.',
    );
  });
}
