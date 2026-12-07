import 'package:flutter/foundation.dart';

/// Une ligne au journal toutes les [window] secondes tant qu'une lecture
/// voulue ne défile pas comme elle devrait.
///
/// Le journal d'un gel de seize minutes en séance partagée (Galaxy S21,
/// 2026-12-06) ne contenait rien entre le démarrage et la coupure réseau :
/// ni l'état du moteur, ni sa position, ni ses images. Impossible de dire
/// s'il chargeait, s'il se croyait en lecture, ou si seule l'image manquait.
///
/// La règle : sur chaque fenêtre de [window] relevés où la lecture est
/// voulue, la position doit avoir avancé d'au moins [minAdvance] (la séance
/// fait varier la vitesse de 8 % au plus) et, si le moteur les compte, des
/// images doivent s'être affichées. Sinon, une ligne dit ce qu'on a vu.
/// Une lecture saine n'écrit rien.
class StallTrace {
  StallTrace({
    required this.wanted,
    required this.positionMs,
    required this.engine,
    this.window = 10,
    this.minAdvance = const Duration(seconds: 8),
    void Function(String line)? log,
  }) : _log = log ?? debugPrint;

  /// La lecture est voulue, sa première image est passée, et l'écran est vu.
  final bool Function() wanted;

  final int Function() positionMs;

  /// L'état du moteur en clair, pour la ligne.
  final String Function() engine;

  final int window;
  final Duration minAdvance;
  final void Function(String line) _log;

  int _count = 0;
  int? _startMs;
  int? _startFrames;

  /// Un relevé, une fois par seconde. [frames] : les images rendues, si le
  /// moteur les compte en direct.
  void sample(int? frames) {
    if (!wanted()) {
      _startMs = null;
      return;
    }
    final now = positionMs();
    final startMs = _startMs;
    if (startMs == null) {
      _restart(now, frames);
      return;
    }
    if (++_count < window) return;

    final advanced = now - startMs;
    final startFrames = _startFrames;
    final shown = frames != null && startFrames != null && frames >= startFrames
        ? frames - startFrames
        : null;
    _restart(now, frames);
    if (advanced >= minAdvance.inMilliseconds && shown != 0) return;
    _log('Player: lecture voulue à ${now ~/ 1000}s qui ne défile pas — '
        'position ${_signed(advanced)} en $window s, '
        'images ${shown == null ? 'non comptées' : '+$shown'}, '
        '${engine()}');
  }

  void _restart(int positionMs, int? frames) {
    _startMs = positionMs;
    _startFrames = frames;
    _count = 0;
  }

  /// L'état du moteur en clair : ce qu'il dit de lui-même, et non ce qu'on
  /// lui a demandé.
  static String describeEngine({
    required bool playing,
    required bool buffering,
    required bool reopening,
    required bool frozen,
    required Duration ahead,
    required String source,
  }) =>
      [
        playing ? 'moteur en lecture' : 'moteur à l’arrêt',
        if (buffering) 'en tampon',
        if (reopening) 'réouverture en cours',
        if (frozen) 'jugée figée',
        'tampon +${ahead.inSeconds}s',
        source,
      ].join(', ');

  /// Pourquoi le lecteur se dit en chargement pour la séance partagée.
  static String loadingReason({
    required bool awaitingFirstFrame,
    required bool buffering,
    required bool reopening,
    required bool frozen,
  }) =>
      [
        if (awaitingFirstFrame) 'première image attendue',
        if (buffering) 'tampon',
        if (reopening) 'réouverture',
        if (frozen) 'lecture figée',
      ].join(', ');

  static String _signed(int ms) {
    final seconds = (ms / 1000).toStringAsFixed(1);
    return ms >= 0 ? '+$seconds s' : '$seconds s';
  }
}
