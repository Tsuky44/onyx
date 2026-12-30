import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../models/server_notice.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/glass_chrome.dart';

/// L'image d'une notification Android dépliée, telle que le téléphone la
/// dessine (`NoticeCard.kt`) : l'affiche entière sur un fond flou, le parcours
/// et les informations à sa droite. Android rognerait une affiche en largeur.
class NoticeAndroidCard extends StatelessWidget {
  const NoticeAndroidCard({
    super.key,
    required this.notice,
    required this.poster,
  });

  final ServerNotice notice;
  final Widget poster;

  static const double _height = 188;
  static const double _margin = 14;

  @override
  Widget build(BuildContext context) {
    final facts = notice.facts.take(2).toList();
    final alone = notice.steps.isEmpty && facts.isEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: _height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Sans flou, le fond uni : l'affiche nette derrière elle-même gênerait.
            if (glassBlurs(context))
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: poster,
              ),
            const ColoredBox(color: Color(0xB3101214)),
            Padding(
              padding: const EdgeInsets.all(_margin),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: poster,
                    ),
                  ),
                  if (!alone) ...[
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final step in notice.steps)
                            _step(step, notice.progress),
                          if (notice.steps.isNotEmpty && facts.isNotEmpty)
                            const SizedBox(height: 8),
                          for (final fact in facts)
                            _Row(
                              height: 21,
                              name: fact.label,
                              value: fact.value,
                              strongValue: true,
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _step(NoticeStep step, int? progress) {
    final running = progress != null && step.state == NoticeStepState.current;
    return _Row(
      height: 22,
      dot: switch (step.state) {
        NoticeStepState.done => AppColors.success,
        NoticeStepState.current => AppColors.accent,
        NoticeStepState.failed => AppColors.error,
        NoticeStepState.todo => Colors.white.withValues(alpha: 0.18),
      },
      name: step.label,
      strongName: step.state != NoticeStepState.todo,
      value: running ? '$progress %' : step.at,
      strongValue: running,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.height,
    required this.name,
    required this.value,
    this.dot,
    this.strongName = false,
    this.strongValue = false,
  });

  final double height;
  final String name;
  final String value;
  final Color? dot;
  final bool strongName;
  final bool strongValue;

  static TextStyle _style(bool strong) => TextStyle(
        color: strong ? AppColors.textPrimary : AppColors.textSecondary,
        fontSize: AppType.caption,
        fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Row(
          children: [
            if (dot != null) ...[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(strongName)),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(strongValue)),
            ),
          ],
        ),
      );
}
