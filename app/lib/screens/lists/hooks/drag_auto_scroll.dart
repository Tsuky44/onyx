import 'dart:async';

import 'package:flutter/widgets.dart';

/// Fait défiler une page pendant qu'on y glisse quelque chose : près du haut
/// ou du bas de l'écran, la page avance vers ce bord, d'autant plus vite que
/// le pointeur s'en approche. Sans cela, on ne range une affiche que dans ce
/// que l'écran montre déjà.
class DragAutoScroll {
  DragAutoScroll(this._controller);

  final ScrollController _controller;

  /// La bande, en haut et en bas, où le défilement s'enclenche.
  static const double _edge = 96;

  /// Le pas de la minuterie : une image à 60 Hz.
  static const Duration _tick = Duration(milliseconds: 16);

  /// Le pas le plus long, au ras du bord : un écran en une seconde environ.
  static const double _maxStep = 16;

  Timer? _timer;
  double _speed = 0;

  /// La vitesse pour un pointeur à la hauteur [y] d'un écran haut de
  /// [height] : de -1 (tout en haut) à 1 (tout en bas), 0 hors des bandes.
  @visibleForTesting
  static double speedAt(double y, double height) {
    if (y < _edge) return -((_edge - y) / _edge).clamp(0.0, 1.0);
    if (y > height - _edge) {
      return ((y - (height - _edge)) / _edge).clamp(0.0, 1.0);
    }
    return 0;
  }

  /// Le pointeur est à la hauteur [y] de l'écran, haut de [height].
  void update(double y, double height) {
    _speed = speedAt(y, height);
    if (_speed == 0) {
      stop();
      return;
    }
    _timer ??= Timer.periodic(_tick, (_) {
      if (!_controller.hasClients) return;
      final position = _controller.position;
      final next = (position.pixels + _speed * _maxStep)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (next != position.pixels) _controller.jumpTo(next);
    });
  }

  /// Le glissé est fini, ou sorti des bandes.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _speed = 0;
  }

  void dispose() => stop();
}
