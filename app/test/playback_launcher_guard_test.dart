@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Hors du lanceur, seul le lecteur peut se construire lui-même : il se
/// remplace par l'épisode suivant, ou par le même titre sur un autre flux.
const _playerItself = 'lib/screens/player/';

/// Fichiers autorisés à construire `PlayerScreen`, et pourquoi. La liste reste
/// courte : y ajouter un fichier « pour que le test passe » est exactement ce
/// que ce test existe pour empêcher.
const Map<String, String> _allowed = {
  'lib/navigation/playback_launcher.dart': 'le lanceur lui-même',
};

void main() {
  test('toute lecture part de PlaybackLauncher', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // La liste blanche est écrite en barres obliques ; Windows rend des
      // barres inverses.
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith(_playerItself) || _allowed.containsKey(path)) {
        continue;
      }
      final count = RegExp(r'\bPlayerScreen\(')
          .allMatches(entity.readAsStringSync())
          .length;
      if (count > 0) offenders.add('$path : $count');
    }

    expect(
      offenders,
      isEmpty,
      reason: 'Une lecture lancée sans PlaybackLauncher ne partirait pas sur '
          'la télé que le téléphone pilote : elle s’ouvrirait sur le '
          'téléphone. Passez par PlaybackLauncher.play (ce que la personne '
          'demande) ou PlaybackLauncher.playHere (ce qui ne peut que rester '
          'sur cet appareil) :\n\n'
          '${offenders.join('\n')}\n\n'
          'Voir lib/navigation/playback_launcher.dart.',
    );
  });

  test('la liste d’exceptions ne contient que des fichiers existants', () {
    for (final path in _allowed.keys) {
      expect(File(path).existsSync(), isTrue, reason: '$path n’existe plus');
    }
  });
}
