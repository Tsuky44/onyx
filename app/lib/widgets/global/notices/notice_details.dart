import 'package:material_ui/material_ui.dart';

import '../../../models/server_notice.dart';
import '../../../services/notices/notice_kind_look.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../app_network_image.dart';
import 'notice_style.dart';

/// Le détail d'une notification, le même dans la cloche et dans les aperçus
/// des réglages : le parcours et ses heures, ce qui est téléchargé, les lignes
/// d'information.

/// Le parcours d'une demande : un point par étape, son nom, son heure.
class NoticeTimeline extends StatelessWidget {
  const NoticeTimeline({super.key, required this.steps, this.scale = 1});

  final List<NoticeStep> steps;
  final double scale;

  static Color _colorOf(NoticeStepState state) => switch (state) {
        NoticeStepState.done => AppColors.success,
        NoticeStepState.current => AppColors.accent,
        NoticeStepState.failed => AppColors.error,
        NoticeStepState.todo => Colors.white.withValues(alpha: 0.18),
      };

  @override
  Widget build(BuildContext context) {
    final k = scale;
    Widget line(NoticeStep? towards) => Expanded(
          child: Container(
            height: 3 * k,
            color: towards == null
                ? Colors.transparent
                : _colorOf(towards.state),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, step) in steps.indexed)
          Expanded(
            child: MergeSemantics(
              child: Column(
                children: [
                  Row(
                    children: [
                      line(index == 0 ? null : step),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 3 * k),
                        child: Container(
                          width: 11 * k,
                          height: 11 * k,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _colorOf(step.state),
                          ),
                        ),
                      ),
                      line(index + 1 < steps.length ? steps[index + 1] : null),
                    ],
                  ),
                  SizedBox(height: 6 * k),
                  // Cinq étapes dans la largeur d'un téléphone : le mot le plus
                  // long se resserre plutôt que de se couper.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      step.label,
                      maxLines: 1,
                      style: TextStyle(
                        color: step.state == NoticeStepState.todo
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                        fontSize: AppType.caption * k,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(height: 2 * k),
                  Text(
                    step.at,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.caption * k,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// La barre d'un téléchargement et son pourcentage.
class NoticeProgressBar extends StatelessWidget {
  const NoticeProgressBar({super.key, required this.percent, this.scale = 1});

  final int percent;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3 * k),
            child: LinearProgressIndicator(
              value: percent.clamp(0, 100) / 100,
              minHeight: 6 * k,
              color: AppColors.accent,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
            ),
          ),
        ),
        SizedBox(width: 10 * k),
        Text(
          '$percent %',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: AppType.footnote * k,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// « Qualité … 4K HDR » : le nom à gauche, la valeur à droite, un filet entre
/// deux.
class NoticeFactRows extends StatelessWidget {
  const NoticeFactRows({super.key, required this.facts, this.scale = 1});

  final List<NoticeFact> facts;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final k = scale;
    return Column(
      children: [
        for (final fact in facts)
          Container(
            padding: EdgeInsets.symmetric(vertical: 7 * k),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fact.label,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead * k,
                  ),
                ),
                SizedBox(width: 16 * k),
                Expanded(
                  child: Text(
                    fact.value,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppType.subhead * k,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// L'affiche du titre, avec l'icône de la sorte dans son coin ; sans affiche,
/// l'icône seule dans un disque.
class NoticeArtwork extends StatelessWidget {
  const NoticeArtwork({
    super.key,
    required this.kind,
    required this.posterUrl,
    this.width = 42,
    this.badge = true,
  });

  final String kind;
  final String? posterUrl;
  final double width;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final look = noticeKindLook(kind);
    final color = NoticeStyle.colorOf(look.tone);
    final disc = Container(
      width: width,
      height: width,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.07),
      ),
      child: Icon(look.icon, size: width * 0.46, color: color),
    );
    final url = posterUrl;
    if (url == null) return disc;
    final mark = width * 0.5;
    return SizedBox(
      width: width,
      height: width * 1.4,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(width * 0.16),
              child: AppNetworkImage(
                url: url,
                decodeWidth: width,
                errorWidget: ColoredBox(
                  color: AppColors.surfaceHover,
                  child: Icon(look.icon, size: width * 0.46, color: color),
                ),
              ),
            ),
          ),
          if (badge)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: mark,
                height: mark,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(mark * 0.45),
                    bottomRight: Radius.circular(width * 0.16),
                  ),
                ),
                child: Icon(look.icon, size: mark * 0.66, color: color),
              ),
            ),
        ],
      ),
    );
  }
}
