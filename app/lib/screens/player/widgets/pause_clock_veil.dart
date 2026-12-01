import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'onyx/onyx_chrome_theme.dart';

/// Le fond de l'écran « Vous regardez » : un voile presque opaque posé sur
/// l'image en pause, où l'heure est découpée en très grands chiffres. L'image
/// ne se voit nette qu'à travers eux. Voir
/// `docs/adr/2026-12-01-fytroz-pause-l-heure-decoupee-dans-l-image.md`.
///
/// Rien n'est chargé pour cela : c'est l'image du lecteur, dessous, qui
/// paraît dans les trous. Le voile ne tient pas l'heure, il la reçoit.
class PauseClockVeil extends StatelessWidget {
  const PauseClockVeil({
    super.key,
    required this.time,
    required this.origin,
    required this.fontSize,
  });

  /// « 22:16 ».
  final String time;

  /// Le coin haut gauche des chiffres.
  final Offset origin;
  final double fontSize;

  /// La taille des chiffres dans un écran de [size] : l'heure tient sur la
  /// moitié de la largeur et sur un gros tiers de la hauteur.
  static double fontSizeFor(Size size) => math.max(
        96,
        math.min(size.width * 0.21, size.height * 0.36),
      );

  /// La hauteur que prennent les chiffres sous [origin], pour poser ce qui
  /// vient dessous. Un peu moins que le corps : la ligne n'a pas de jambage.
  static double heightFor(double fontSize) => fontSize * 0.9;

  @override
  Widget build(BuildContext context) {
    final inherited = DefaultTextStyle.of(context).style;
    return CustomPaint(
      painter: _VeilPainter(
        time: time,
        origin: origin,
        fontSize: fontSize,
        fontFamily: inherited.fontFamily,
        fontFamilyFallback: inherited.fontFamilyFallback,
      ),
    );
  }
}

class _VeilPainter extends CustomPainter {
  const _VeilPainter({
    required this.time,
    required this.origin,
    required this.fontSize,
    required this.fontFamily,
    required this.fontFamilyFallback,
  });

  final String time;
  final Offset origin;
  final double fontSize;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Un calque, puis les chiffres peints en `dstOut` : ils effacent le voile
    // là où ils tombent, et l'image du lecteur paraît dessous. Un chemin
    // découpé aurait demandé le contour des glyphes, que Flutter ne donne pas.
    canvas.saveLayer(rect, Paint());
    canvas.drawRect(rect, Paint()..color = OnyxChromeTheme.pauseInfoVeil);
    final digits = TextPainter(
      text: TextSpan(
        text: time,
        style: TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
          fontSize: fontSize,
          height: 1.0,
          // Le plus fin des Manrope embarqués (ADR-0025).
          fontWeight: FontWeight.w300,
          letterSpacing: -fontSize * 0.04,
          fontFeatures: const [FontFeature.tabularFigures()],
          foreground: Paint()
            ..blendMode = BlendMode.dstOut
            ..color = Colors.black,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    digits.paint(canvas, origin);
    digits.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VeilPainter oldDelegate) =>
      oldDelegate.time != time ||
      oldDelegate.origin != origin ||
      oldDelegate.fontSize != fontSize ||
      oldDelegate.fontFamily != fontFamily;
}
