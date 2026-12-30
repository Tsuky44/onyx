import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../saga_journey.dart';

/// L'avancement dans la saga, en haut de sa page : un segment par film, vert
/// une fois vu, et le compte en toutes lettres.
class SagaProgressBar extends StatelessWidget {
  const SagaProgressBar({super.key, required this.journey});

  final SagaJourney journey;

  static const double _height = 6;

  @override
  Widget build(BuildContext context) {
    final steps = journey.steps;
    final watched = journey.watchedCount;
    // Une longue saga (James Bond) garde des segments lisibles sur téléphone.
    final gap = steps.length > 12 ? 2.0 : 5.0;
    return Row(
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (final (index, step) in steps.indexed) ...[
                    if (index > 0) SizedBox(width: gap),
                    Expanded(child: _segment(step)),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Text.rich(
          TextSpan(
            text: trPlural(watched, '{0} film vu', '{0} films vus'),
            style: const TextStyle(
              color: AppColors.success,
              fontWeight: FontWeight.w700,
            ),
            children: [
              TextSpan(
                text: ' ${tr('sur {0}', [steps.length])}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          style: const TextStyle(fontSize: AppType.body),
        ),
      ],
    );
  }

  static Widget _segment(SagaStep step) => ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(_height / 2)),
        child: SizedBox(
          height: _height,
          child: ColoredBox(
            color: step.isWatched ? AppColors.success : AppColors.border,
            child: step.progress == null
                ? null
                : FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: step.progress!.clamp(0.1, 1.0),
                    child: const ColoredBox(color: AppColors.progress),
                  ),
          ),
        ),
      );
}
