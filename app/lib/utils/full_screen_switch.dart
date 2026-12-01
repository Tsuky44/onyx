import 'dart:async';

import 'package:flutter/foundation.dart';

/// Les demandes de plein écran, traitées une à la fois et dans l'ordre.
///
/// Une bascule lit l'état puis écrit son contraire : deux bascules lancées
/// ensemble (double-clic sur l'image et touche F, deux clics rapides sur le
/// bouton) lisaient le même état et écrivaient la même chose, et la seconde
/// était perdue. Ici chacune attend la fin de la précédente, et relit l'état
/// une fois son tour venu.
class FullScreenSwitch {
  FullScreenSwitch({
    required Future<bool> Function() read,
    required Future<void> Function(bool value) write,
  })  : _read = read,
        _write = write;

  final Future<bool> Function() _read;
  final Future<void> Function(bool value) _write;

  Future<void> _last = Future<void>.value();

  /// Passe en plein écran ou en sort, selon l'état au moment où vient son
  /// tour.
  Future<void> toggle() => _queue(() async => _write(!await _read()));

  /// Demande [value], sans rien écrire si la fenêtre y est déjà.
  Future<void> set(bool value) => _queue(() async {
        if (await _read() != value) await _write(value);
      });

  /// Une demande qui échoue est journalisée et ne remonte pas : les appelants
  /// (un bouton, une touche) n'ont rien à en faire, et la file doit continuer
  /// pour que la suivante ne reste pas bloquée derrière.
  Future<void> _queue(Future<void> Function() step) {
    final run = _last.then((_) => step()).catchError((Object error) {
      debugPrint('FullScreenSwitch: demande en échec ($error)');
    });
    _last = run;
    return run;
  }
}
