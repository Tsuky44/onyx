import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../pause_info_content.dart';
import 'onyx/onyx_chrome_theme.dart';
import 'pause_info_layout.dart';

/// Le pied de l'écran de pause : la barre du temps coupée à chaque chapitre,
/// puis ce qui reste et la touche qui relance.
class PauseInfoFooter extends StatelessWidget {
  const PauseInfoFooter({
    super.key,
    required this.content,
    required this.isTv,
    required this.scale,
    required this.showHint,
  });

  final PauseInfoContent content;
  final bool isTv;
  final double scale;
  final bool showHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: PauseInfoMetrics.barHeight * scale,
          child: CustomPaint(
            key: const ValueKey('pause-info-bar'),
            painter: _ChapterBarPainter(
              progress: content.progress,
              marks: content.chapterMarks,
            ),
          ),
        ),
        SizedBox(height: PauseInfoMetrics.barGap * scale),
        SizedBox(
          height: (PauseInfoMetrics.footerRow * scale).ceilToDouble(),
          child: Row(
            children: [
              // Le temps restant cède la place plutôt que de pousser la touche
              // hors d'une fenêtre étroite.
              Expanded(
                child: Text(
                  content.remaining ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PauseInfoText.line.style(
                    scale,
                    color: OnyxChromeTheme.icon,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              if (showHint) ...[
                SizedBox(width: 16 * scale),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: PauseInfoMetrics.hintWidth * scale,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _ResumeHint(
                      keyLabel: isTv ? tr('OK') : tr('Espace'),
                      scale: scale,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// La barre du temps de l'écran de pause : un trait par chapitre, séparés
/// d'un jour, la part déjà vue en blanc. Sans chapitre, un seul trait.
class _ChapterBarPainter extends CustomPainter {
  const _ChapterBarPainter({required this.progress, required this.marks});

  final double progress;
  final List<double> marks;

  static const double _gap = 4;
  static const Radius _radius = Radius.circular(2);

  /// Les bornes des traits, de 0 à 1. Un repère collé à un bord ou à son
  /// voisin ne coupe rien : il donnerait un trait plus court que le jour.
  List<double> _bounds(double width) {
    final min = width <= 0 ? 1.0 : (_gap * 3) / width;
    final bounds = <double>[0];
    for (final mark in [...marks]..sort()) {
      if (mark - bounds.last >= min && 1 - mark >= min) bounds.add(mark);
    }
    return bounds..add(1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final track = Paint()..color = OnyxChromeTheme.progressTrack;
    final played = Paint()..color = OnyxChromeTheme.progressPlayed;
    final bounds = _bounds(size.width);
    final playedTo = size.width * progress.clamp(0.0, 1.0);
    for (var i = 0; i < bounds.length - 1; i++) {
      final left = size.width * bounds[i] + (i == 0 ? 0 : _gap / 2);
      final right = size.width * bounds[i + 1] -
          (i == bounds.length - 2 ? 0 : _gap / 2);
      if (right <= left) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(left, 0, right, size.height, _radius),
        track,
      );
      if (playedTo > left) {
        canvas.drawRRect(
          RRect.fromLTRBR(
              left, 0, math.min(right, playedTo), size.height, _radius),
          played,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ChapterBarPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.marks != marks;
}

class _ResumeHint extends StatelessWidget {
  const _ResumeHint({required this.keyLabel, required this.scale});

  final String keyLabel;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: 10 * scale,
            vertical: 3 * scale,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6 * scale),
            border: Border.all(color: OnyxChromeTheme.iconDisabled),
          ),
          child: Text(
            keyLabel,
            style: PauseInfoText.key.style(
              scale,
              color: OnyxChromeTheme.title,
              weight: FontWeight.w700,
            ),
          ),
        ),
        SizedBox(width: 10 * scale),
        Text(
          tr('pour reprendre la lecture'),
          style: PauseInfoText.line.style(
            scale,
            color: OnyxChromeTheme.icon,
          ),
        ),
      ],
    );
  }
}
