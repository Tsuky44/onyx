import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// L'affiche des titres inventés des exemples (`notify/samples.go`) : la mer
/// des « Marées noires », la montagne de « Station Borée ». Ils ne servent qu'à
/// une bibliothèque vide : sinon l'exemple parle d'un vrai titre du serveur.
class SamplePoster extends StatelessWidget {
  const SamplePoster({super.key, required this.series});

  final bool series;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: series ? const _MountainPainter() : const _SeaPainter(),
        child: const SizedBox.expand(),
      );
}

class _SeaPainter extends CustomPainter {
  const _SeaPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = math.min(w, h);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF123138));
    canvas.drawCircle(Offset(w * 0.66, h * 0.32), r * 0.2,
        Paint()..color = const Color(0xFFF0A35B));
    void wave(double y, double height, Color color) {
      final path = Path()..moveTo(0, h * y);
      for (var i = 0; i < 4; i++) {
        final x = w * i / 4;
        path.quadraticBezierTo(x + w / 8,
            h * (y + (i.isEven ? -height : height)), x + w / 4, h * y);
      }
      path
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    wave(0.6, 0.07, const Color(0xFF1F5560));
    final boat = Paint()..color = const Color(0xFF0B1A20);
    final x = w * 0.5, y = h * 0.62;
    canvas
      ..drawPath(
          Path()
            ..moveTo(x - r * 0.13, y)
            ..lineTo(x + r * 0.13, y)
            ..lineTo(x + r * 0.09, y + r * 0.09)
            ..lineTo(x - r * 0.09, y + r * 0.09)
            ..close(),
          boat)
      ..drawPath(
          Path()
            ..moveTo(x, y - r * 0.22)
            ..lineTo(x, y - r * 0.02)
            ..lineTo(x - r * 0.12, y - r * 0.02)
            ..close(),
          boat);
    wave(0.74, 0.05, const Color(0xFF18424C));
    wave(0.86, 0.04, const Color(0xFF102E36));
  }

  @override
  bool shouldRepaint(_SeaPainter oldDelegate) => false;
}

class _MountainPainter extends CustomPainter {
  const _MountainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1C2A4A));
    canvas.drawPath(
        Path()
          ..moveTo(0, h * 0.2)
          ..cubicTo(w * 0.35, 0, w * 0.6, h * 0.34, w, h * 0.08)
          ..lineTo(w, h * 0.24)
          ..cubicTo(w * 0.6, h * 0.5, w * 0.35, h * 0.16, 0, h * 0.34)
          ..close(),
        Paint()..color = const Color(0xFF4FB3A1));
    canvas.drawPath(
        Path()
          ..moveTo(0, h * 0.76)
          ..lineTo(w * 0.24, h * 0.5)
          ..lineTo(w * 0.4, h * 0.66)
          ..lineTo(w * 0.62, h * 0.38)
          ..lineTo(w, h * 0.76)
          ..close(),
        Paint()..color = const Color(0xFF5E7FA8));
    canvas.drawRect(Rect.fromLTRB(0, h * 0.74, w, h),
        Paint()..color = const Color(0xFFD9E3EE));
    final hut = Paint()..color = const Color(0xFF16213A);
    canvas
      ..drawArc(
          Rect.fromCircle(
              center: Offset(w * 0.44, h * 0.75),
              radius: math.min(w, h) * 0.13),
          math.pi,
          math.pi,
          true,
          hut)
      ..drawRect(
          Rect.fromLTRB(w * 0.66, h * 0.68, w * 0.76, h * 0.75), hut);
  }

  @override
  bool shouldRepaint(_MountainPainter oldDelegate) => false;
}
