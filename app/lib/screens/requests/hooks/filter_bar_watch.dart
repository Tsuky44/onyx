import 'package:flutter/widgets.dart';

/// Dit si la barre des filtres du catalogue se voit encore sous l'en-tête
/// épinglé : le bouton flottant des filtres n'entre que quand elle a disparu
/// ([inView] à faux).
///
/// L'écran pose [barKey] sur la barre et [headerKey] sur l'en-tête, puis
/// appelle [queueCheck] à chaque défilement et [check] après chaque image
/// qu'il construit. La barre a disparu quand son bas est passé sous celui de
/// l'en-tête.
class FilterBarWatch extends ValueNotifier<bool> {
  FilterBarWatch() : super(true);

  final barKey = GlobalKey(debugLabel: 'request-filter-bar');
  final headerKey = GlobalKey(debugLabel: 'request-pinned-header');

  /// En deçà, les quelques pixels de capsule qui dépassent ne se touchent
  /// plus : le bouton entre dès que la barre est presque entièrement cachée.
  static const double minVisible = 12;

  bool _queued = false;
  bool _disposed = false;

  bool get inView => value;

  /// Mesure tout de suite. Une barre absente (pas encore construite) ne se
  /// voit pas.
  void check() {
    if (_disposed) return;
    final bar = _box(barKey);
    var visible = false;
    if (bar != null) {
      final barBottom = bar.localToGlobal(Offset(0, bar.size.height)).dy;
      final header = _box(headerKey);
      final headerBottom = header == null
          ? 0.0
          : header.localToGlobal(Offset(0, header.size.height)).dy;
      visible = barBottom - headerBottom > minVisible;
    }
    value = visible;
  }

  /// La position de défilement change avant que la page ne se remette en
  /// place : mesurée tout de suite, la barre serait encore où elle était. La
  /// mesure attend la fin de l'image, une seule fois par image.
  void queueCheck() {
    if (_queued || _disposed) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      check();
    });
  }

  static RenderBox? _box(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
