import 'package:material_ui/material_ui.dart';

import 'onyx/onyx_chrome_theme.dart';

/// Le voile de l'écran de pause : léger au milieu, pour qu'on reconnaisse
/// l'image, et plus dense en bas à gauche, derrière la fiche. Un peu aussi en
/// bas, sous la barre et la carte, et en haut, sous l'heure et « En pause ».
///
/// Plat, sans flou (ADR-0048) et sans calque : quatre aplats, repeints
/// seulement quand l'image change de place.
class PauseInfoVeil extends StatelessWidget {
  const PauseInfoVeil({super.key, required this.picture});

  /// L'image affichée : les dégradés s'y calent, pas sur la fenêtre, dont les
  /// bandes noires n'ont rien à assombrir.
  final Rect picture;

  /// Le coin de la fiche, du coin vers le milieu de l'image.
  static const List<double> _cornerAlphas = [0.66, 0.5, 0];
  static const List<double> _cornerStops = [0, 0.5, 1];

  /// Un peu plus que la demi-diagonale : le dégradé s'éteint juste après le
  /// centre, quelle que soit la forme de l'image.
  static const double _cornerReach = 0.525;
  static const double _footAlpha = 0.5;
  static const double _footReach = 0.5;
  static const double _topAlpha = 0.42;
  static const double _topReach = 0.34;

  static double _cornerRadius(Rect picture) =>
      (picture.bottomRight - picture.topLeft).distance * _cornerReach;

  /// L'opacité du voile en [point], de 0 à 1 : ce que le peintre dessine, en
  /// un point. C'est ce qui se vérifie (assez clair au centre, assez dense
  /// sous chaque texte).
  static double opacityAt(Rect picture, Offset point) {
    double left(double alpha) => 1 - alpha;
    final corner = _cornerAt(
        (point - picture.bottomLeft).distance / _cornerRadius(picture));
    final foot = _footAlpha *
        (1 - (picture.bottom - point.dy) / (picture.height * _footReach))
            .clamp(0.0, 1.0);
    final top = _topAlpha *
        (1 - (point.dy - picture.top) / (picture.height * _topReach))
            .clamp(0.0, 1.0);
    return 1 -
        left(OnyxChromeTheme.pauseInfoVeil.a) *
            left(corner) *
            left(foot) *
            left(top);
  }

  static double _cornerAt(double distance) {
    for (var i = 1; i < _cornerStops.length; i++) {
      if (distance > _cornerStops[i]) continue;
      final t = (distance - _cornerStops[i - 1]) /
          (_cornerStops[i] - _cornerStops[i - 1]);
      return _cornerAlphas[i - 1] +
          (_cornerAlphas[i] - _cornerAlphas[i - 1]) * t;
    }
    return _cornerAlphas.last;
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _VeilPainter(picture));
}

class _VeilPainter extends CustomPainter {
  const _VeilPainter(this.picture);

  final Rect picture;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = OnyxChromeTheme.pauseInfoVeil,
    );
    if (picture.isEmpty) return;
    _wash(
      canvas,
      RadialGradient(
        center: Alignment.bottomLeft,
        radius: PauseInfoVeil._cornerRadius(picture) / picture.shortestSide,
        colors: [for (final alpha in PauseInfoVeil._cornerAlphas) _black(alpha)],
        stops: PauseInfoVeil._cornerStops,
      ),
    );
    _wash(
      canvas,
      LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [_black(PauseInfoVeil._footAlpha), _black(0)],
        stops: const [0, PauseInfoVeil._footReach],
      ),
    );
    _wash(
      canvas,
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_black(PauseInfoVeil._topAlpha), _black(0)],
        stops: const [0, PauseInfoVeil._topReach],
      ),
    );
  }

  static Color _black(double alpha) => Colors.black.withValues(alpha: alpha);

  void _wash(Canvas canvas, Gradient gradient) {
    canvas.drawRect(picture, Paint()..shader = gradient.createShader(picture));
  }

  @override
  bool shouldRepaint(_VeilPainter oldDelegate) => oldDelegate.picture != picture;
}
