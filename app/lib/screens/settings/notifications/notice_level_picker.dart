import 'package:material_ui/material_ui.dart';

import '../../../models/notification_settings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../tv/nav/tv_focusable.dart';
import '../widgets/settings_card.dart';
import 'notice_settings_model.dart';

/// Essentiel, Équilibré ou Tout : trois cartes à côté l'une de l'autre. Quand la
/// place manque, seule la phrase du niveau choisi reste, en dessous.
class NoticeLevelPicker extends StatelessWidget {
  const NoticeLevelPicker({super.key, required this.model});

  final NoticeKindsModel model;

  @override
  Widget build(BuildContext context) {
    final gap = SettingsDensity.gapOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: LayoutBuilder(builder: (context, constraints) {
        final hints = constraints.maxWidth >= 560;
        final cards = IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final level in NoticeLevel.values) ...[
                if (level != NoticeLevel.essential)
                  SizedBox(width: hints ? 12 : 6),
                Expanded(
                  child: _LevelCard(
                    level: level,
                    hint: hints,
                    selected: model.level == level,
                    onTap: model.canEdit ? () => model.setLevel(level) : null,
                  ),
                ),
              ],
            ],
          ),
        );
        if (hints) return cards;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cards,
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                model.level.hint,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.subhead,
                  height: 1.35,
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({
    required this.level,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final NoticeLevel level;
  final bool hint;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      selected: selected,
      child: TvFocusable(
        focusScale: 1,
        enabled: onTap != null,
        borderRadius: radius,
        onSelect: onTap,
        child: AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          // Sans elle, chaque carte prendrait la largeur de son mot.
          width: double.infinity,
          decoration: BoxDecoration(
            color: selected ? AppColors.surfaceElevated : AppColors.surface,
            borderRadius: radius,
            border: Border.all(
              color: selected ? AppColors.textPrimary : AppColors.border,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: hint ? 16 : 8, vertical: 14),
                child: Column(
                  mainAxisAlignment: hint
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  crossAxisAlignment: hint
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Text(
                      level.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (hint) ...[
                      const SizedBox(height: 4),
                      Text(
                        level.hint,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.subhead,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
