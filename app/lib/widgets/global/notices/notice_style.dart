import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_ui_scale.dart';

/// La matière commune des messages : celle de la pilule de mise à jour
/// (ADR 2026-12-07-fytroz-la-mise-a-jour-est-une-pilule), pour que les
/// objets posés sur l'app soient d'une seule famille.
abstract final class NoticeStyle {
  static IconData iconOf(NoticeTone tone) => switch (tone) {
        NoticeTone.success => AppIcons.check,
        NoticeTone.info => AppIcons.info,
        NoticeTone.warning => AppIcons.warning,
        NoticeTone.error => AppIcons.error,
      };

  static Color colorOf(NoticeTone tone) => switch (tone) {
        NoticeTone.success => AppColors.success,
        NoticeTone.info => AppColors.accentMuted,
        NoticeTone.warning => AppColors.warning,
        NoticeTone.error => AppColors.error,
      };

  /// Le facteur des messages : la page d'un téléviseur est mise en page sur
  /// 1280 points puis mise à l'échelle (voir [TvUiScale]) ; la couche des
  /// messages, posée au-dessus des pages, fait le même calcul pour elle.
  static double scaleOf(BuildContext context) => TvScope.of(context)
      ? TvUiScale.factorFor(MediaQuery.sizeOf(context).width)
      : 1;

  static List<BoxShadow> shadow(double k) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.6),
          blurRadius: 48 * k,
          offset: Offset(0, 18 * k),
        ),
      ];

  // La police et l'approche sont dites ici : la bulle mesure son texte avec ces
  // styles, hors du thème. Sans elles, elle le mesurait dans une autre police
  // que celle affichée, et le dernier mot était coupé.
  static TextStyle message(double k) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        letterSpacing: 0,
        color: AppColors.textPrimary,
        fontSize: AppType.body * k,
        fontWeight: FontWeight.w700,
        height: 1.3,
      );

  static TextStyle detail(double k) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        letterSpacing: 0,
        color: AppColors.textSecondary,
        fontSize: AppType.subhead * k,
        fontWeight: FontWeight.w500,
        height: 1.3,
      );

  static TextStyle action(double k) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        letterSpacing: 0,
        color: AppColors.textPrimary,
        fontSize: AppType.subhead * k,
        fontWeight: FontWeight.w700,
      );
}

/// Le disque teinté de l'icône d'un message.
class NoticeToneBadge extends StatelessWidget {
  const NoticeToneBadge({super.key, required this.tone, required this.size});

  final NoticeTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = NoticeStyle.colorOf(tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.16),
      ),
      alignment: Alignment.center,
      child: Icon(NoticeStyle.iconOf(tone), size: size * 0.53, color: color),
    );
  }
}

/// Le bouton d'action d'un message (« Annuler », « Voir »).
class NoticeActionButton extends StatelessWidget {
  const NoticeActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.scale,
  });

  final String label;
  final VoidCallback onPressed;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.textPrimary,
        backgroundColor: Colors.white.withValues(alpha: 0.1),
        shape: const StadiumBorder(),
        minimumSize: Size(0, 36 * k),
        padding: EdgeInsets.symmetric(horizontal: 14 * k),
        textStyle: NoticeStyle.action(k),
      ),
      child: Text(label),
    );
  }
}

/// Le temps qui reste, en marée : l'accent en dégradé de la pilule de mise à
/// jour (« Comète »), qui se retire de droite à gauche. [level] va de 1
/// (tout le temps devant soi) à 0.
class NoticeTidePainter extends CustomPainter {
  const NoticeTidePainter({required this.level, required this.radius});

  final double level;
  final double radius;

  // Les mêmes bornes que la marée de la pilule : le texte clair posé sur le
  // front garde plus de 6:1 de contraste.
  static const double _tail = 0.08;
  static const double _head = 0.6;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = (level.clamp(0.0, 1.0)) * size.width;
    if (edge <= 0) return;
    final tide = Rect.fromLTWH(0, 0, edge, size.height);
    final round = Radius.circular(math.min(radius, edge));
    canvas.drawRRect(
      RRect.fromRectAndCorners(tide,
          topLeft: Radius.circular(radius),
          bottomLeft: Radius.circular(radius),
          topRight: round,
          bottomRight: round),
      Paint()
        ..shader = LinearGradient(colors: [
          AppColors.accent.withValues(alpha: _tail),
          AppColors.accent.withValues(alpha: _head),
        ]).createShader(tide),
    );
  }

  @override
  bool shouldRepaint(NoticeTidePainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.radius != radius;
}
