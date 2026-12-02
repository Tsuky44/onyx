import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// L'image exacte où un saut d'intro dépose la lecture, chargée pendant le
/// compte à rebours : la pastille la montre, puis elle s'ouvre sur tout
/// l'écran le temps que la lecture s'y pose (`SkipArrivalFlight`). Voir
/// `docs/adr/2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md`.
///
/// Ce n'est pas une image de la barre de lecture : le serveur la décode à la
/// seconde demandée, à la largeur d'un écran. Elle est décodée ici d'avance,
/// pour que rien ne se charge au moment de s'ouvrir.
class SkipArrival {
  SkipArrival({
    required Future<Uint8List> Function(int second) fetch,
    required VoidCallback onReady,
  })  : _fetch = fetch,
        _onReady = onReady;

  final Future<Uint8List> Function(int second) _fetch;

  /// Une image vient d'arriver : ce qui la montre se redessine.
  final VoidCallback _onReady;

  /// Le récap, puis l'intro : deux cibles au plus se suivent dans un épisode.
  /// Une image fait quelques mégaoctets une fois décodée.
  static const int _kept = 2;

  /// Passé ce nombre d'échecs de suite, plus rien n'est demandé : un serveur
  /// d'avant cette image, un ticket expiré.
  static const int _maxFailures = 3;

  final LinkedHashMap<int, ui.Image> _images = LinkedHashMap();
  final Set<int> _asked = {};
  ui.Rect? Function()? _origin;
  int _failures = 0;
  bool _disposed = false;

  /// Demande l'image de [second], une fois. Sans elle, le saut garde son
  /// fondu au noir.
  Future<void> prepare(int second) async {
    if (_disposed || _failures >= _maxFailures || !_asked.add(second)) return;
    try {
      final image = await _decode(await _fetch(second));
      if (_disposed) {
        image.dispose();
        return;
      }
      _failures = 0;
      _images[second] = image;
      while (_images.length > _kept) {
        final oldest = _images.keys.first;
        _images.remove(oldest)?.dispose();
        _asked.remove(oldest);
      }
      _onReady();
    } catch (e) {
      // Sans cette image le saut s'éteint au noir, comme avant elle.
      _failures++;
      debugPrint('SkipArrival: unavailable at ${second}s (${e.runtimeType})');
    }
  }

  /// L'image de [second], si elle est prête à être dessinée.
  ui.Image? imageAt(int? second) => _disposed ? null : _images[second];

  /// La pastille dit où elle montre l'image, dans les coordonnées de l'écran :
  /// c'est de là qu'elle s'ouvre. Nul quand elle ne la montre pas.
  void attachOrigin(ui.Rect? Function() origin) => _origin = origin;

  void detachOrigin(ui.Rect? Function() origin) {
    if (_origin == origin) _origin = null;
  }

  /// Où la pastille montre l'image en ce moment.
  ui.Rect? origin() => _origin?.call();

  /// L'image de [second] est prête et la pastille la montre : le saut peut se
  /// couvrir d'elle.
  bool canFlyTo(int second) => imageAt(second) != null && origin() != null;

  void dispose() {
    _disposed = true;
    _origin = null;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }
}
