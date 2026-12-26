import 'dart:async';

import 'package:flutter/foundation.dart';

/// Une suite d'avances et de reculs aux flèches : ce que la bulle de la barre
/// en dit (« +30 s » au troisième appui), et d'où part l'appui suivant.
///
/// La barre se montre alors seule ([timelineOnly]) : une flèche demande où on
/// en est, pas les boutons ni le titre par-dessus l'image.
///
/// Au clavier, [go] envoie aussi la recherche : le premier appui part tout de
/// suite, ceux qui le suivent de près ne font qu'une recherche, vers la
/// dernière cible. Une touche maintenue en demandait une trentaine par
/// seconde, que le moteur vidait et rechargeait l'une après l'autre.
class KeySeek extends ChangeNotifier {
  KeySeek({required this.onSeek});

  /// Reçoit la cible, en secondes, quand il est temps d'y aller.
  final void Function(int seconds) onSeek;

  /// Le temps sans appui au bout duquel les appuis regroupés partent.
  static const Duration merge = Duration(milliseconds: 250);

  /// Le temps sans appui au bout duquel la suite est finie : la bulle part, et
  /// l'appui d'après recompte depuis zéro.
  static const Duration settle = Duration(milliseconds: 1200);

  /// Après la suite, le temps laissé au moteur pour rejoindre la cible. Sans
  /// lui, une recherche lente ramenait la barre à l'ancienne position.
  static const Duration arrival = Duration(seconds: 3);

  /// Rejointe : la lecture est à la cible, ou l'a dépassée de moins d'un pas.
  static const int _playedAhead = 9;

  /// Le chrome à l'image se réduit à la barre et à ses temps.
  bool timelineOnly = false;

  int _total = 0;
  int? _target;
  Timer? _end;
  Timer? _merge;
  bool _waiting = false;

  /// Le déplacement cumulé de la suite en cours, en secondes ; nul hors d'une
  /// suite.
  int? get delta => _target == null || _total == 0 ? null : _total;

  /// Où la suite en cours a envoyé la lecture, en secondes.
  int? get target => _target;

  /// La position à montrer, et d'où part l'appui suivant.
  ///
  /// Un moteur ne rapporte sa nouvelle position qu'une fois la recherche
  /// faite : trois appuis rapides partis de [position] visaient trois fois la
  /// même seconde. La cible fait foi tant que la lecture ne l'a pas rejointe.
  int resolve(int position) {
    final target = _target;
    if (target == null) return position;
    final reached = position >= target && position <= target + _playedAhead;
    if (!reached) return target;
    // La suite est finie et le moteur est arrivé : il fait foi.
    if (_total == 0) _drop();
    return position;
  }

  /// Un appui au clavier : [moved], et la recherche.
  void go({required int from, required int to}) {
    moved(from: from, to: to);
    if (_merge != null) {
      _waiting = true;
      _merge!.cancel();
      _merge = Timer(merge, _sendWaiting);
      return;
    }
    _merge = Timer(merge, _sendWaiting);
    onSeek(to);
  }

  void _sendWaiting() {
    _merge = null;
    final target = _target;
    if (!_waiting || target == null) return;
    _waiting = false;
    onSeek(target);
  }

  /// Un appui a déplacé la lecture de [from] à [to]. Changer de sens recompte
  /// depuis zéro, comme le double tap (`GestureHints.showSeek`).
  void moved({required int from, required int to}) {
    final step = to - from;
    _total = step * _total < 0 ? step : _total + step;
    _target = to;
    _end?.cancel();
    _end = Timer(settle, _finish);
    notifyListeners();
  }

  /// Les appuis se sont arrêtés : la bulle part, la cible attend le moteur.
  void _finish() {
    _total = 0;
    _end = Timer(arrival, clear);
    notifyListeners();
  }

  /// Une autre recherche remplace la suite : rien de ce qui attendait ne part.
  void clear() {
    if (_target == null) return;
    _drop();
    notifyListeners();
  }

  void _drop() {
    _end?.cancel();
    _merge?.cancel();
    _merge = null;
    _waiting = false;
    _target = null;
    _total = 0;
  }

  @override
  void dispose() {
    _end?.cancel();
    _merge?.cancel();
    super.dispose();
  }
}
