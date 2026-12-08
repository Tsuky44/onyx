import 'package:flutter/widgets.dart';

/// D'où naît la réponse à un geste : ce qu'on vient de toucher.
///
/// Les appelants ne disent pas quel bouton a été pressé : il y en a plus de
/// cent, et beaucoup répondent après un `await`, quand le menu qui portait
/// le bouton est déjà fermé. L'app retient donc le dernier appui (un
/// `Listener` à la racine, `main.dart`) et le dernier déplacement du focus
/// (clavier, télécommande) ; le plus récent des deux gagne.
abstract final class NoticeAnchor {
  static Offset? _point;
  static DateTime? _pointAt;
  static DateTime? _focusAt;
  static bool _watching = false;

  /// Au-delà, le geste n'a plus de rapport avec le message : un résultat
  /// réseau très lent se pose en bas de l'écran.
  static const Duration recent = Duration(seconds: 12);

  /// La taille d'un bouton, autour du point touché.
  static const double _touch = 44;

  /// Un widget plus grand que cela (une page, une rangée entière) ne dit pas
  /// où l'on a agi : la bulle part du point touché.
  static const double _largest = 260;

  /// Suit les déplacements du focus. Un écouteur de [FocusManager], pas un
  /// gestionnaire de touches : il ne voit passer aucune touche (ADR-0110).
  static void watchFocus() {
    if (_watching) return;
    _watching = true;
    FocusManager.instance.addListener(_noteFocus);
  }

  static void _noteFocus() => _focusAt = DateTime.now();

  static void notePointer(Offset global, {DateTime? at}) {
    _point = global;
    _pointAt = at ?? DateTime.now();
  }

  @visibleForTesting
  static void reset() {
    _point = null;
    _pointAt = null;
    _focusAt = null;
  }

  /// Le rectangle d'où part la bulle, dans le repère de l'écran, ou nul.
  ///
  /// [context] : le widget du geste, quand l'appelant le connaît. Sinon le
  /// geste le plus récent, appui ou focus, s'il date de moins de [recent].
  static Rect? resolve({BuildContext? context, required DateTime now}) {
    if (context != null && context.mounted) {
      final rect = _rectOf(context);
      if (rect != null && rect.longestSide <= _largest) return rect;
    }
    final pointAt = _pointAt;
    final focusAt = _focusAt;
    final DateTime? freshPoint =
        pointAt != null && now.difference(pointAt) <= recent ? pointAt : null;
    final DateTime? freshFocus =
        focusAt != null && now.difference(focusAt) <= recent ? focusAt : null;
    // Un clic de souris peut aussi déplacer le focus, au même instant : à
    // égalité, c'est le point du clic qui dit où l'on a agi.
    final byFocus = freshFocus != null &&
        (freshPoint == null || freshFocus.isAfter(freshPoint));
    if (byFocus) {
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null && focused.mounted) {
        final rect = _rectOf(focused);
        if (rect != null) return rect;
      }
    }
    final point = _point;
    if (freshPoint != null && point != null) {
      return Rect.fromCenter(center: point, width: _touch, height: _touch);
    }
    return null;
  }

  static Rect? _rectOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    return origin & box.size;
  }
}
