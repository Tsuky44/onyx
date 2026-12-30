import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../saga_journey.dart';

/// La grosse coche verte d'un titre vu, sur la page d'une saga. Plus franche
/// que la pastille des autres grilles (`WatchBadge`), à la demande de
/// l'utilisateur : ici, savoir ce qui est vu est la question même de la page.
class SagaWatchedDisc extends StatelessWidget {
  const SagaWatchedDisc({super.key});

  static const double size = 34;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: AppColors.success,
          shape: BoxShape.circle,
        ),
        child: const Icon(AppIcons.check, size: 20, color: AppColors.onSuccess),
      );
}

/// L'étape d'un film au-dessus de son affiche : son numéro ou sa coche, la
/// ligne qui le relie à ses voisins de rangée, et où il en est.
class SagaStepMarker extends StatelessWidget {
  const SagaStepMarker({
    super.key,
    required this.step,
    required this.number,
    required this.gap,
    this.afterWatched = false,
    this.linkedBefore = true,
    this.linkedAfter = true,
  });

  final SagaStep step;

  /// Le rang du film dans la saga, à partir de 1.
  final int number;

  /// L'écart entre deux affiches, que la ligne traverse.
  final double gap;

  /// Le film d'avant est vu : la ligne qui en vient est verte.
  final bool afterWatched;

  /// Faux au début et à la fin d'une rangée : la ligne s'y arrête.
  final bool linkedBefore;
  final bool linkedAfter;

  static const double _line = 4;
  static const double _labelGap = 6;

  /// Sur un téléviseur, l'affiche focalisée grandit vers le haut : sans cette
  /// place, elle couvrirait le « Vu » de sa propre étape.
  static double _posterGap(BuildContext context) =>
      TvScope.of(context) ? 28 : 10;

  static double _labelHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(AppType.subhead) * 1.3;

  /// La place à réserver au-dessus de l'affiche.
  static double heightOf(BuildContext context) =>
      SagaWatchedDisc.size +
      _labelGap +
      _labelHeight(context) +
      _posterGap(context);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: heightOf(context),
      child: Column(
        children: [
          SizedBox(
            // Toute la largeur de l'affiche : la ligne la traverse.
            width: double.infinity,
            height: SagaWatchedDisc.size,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: -gap / 2,
                  right: -gap / 2,
                  height: _line,
                  child: Row(children: [
                    _half(shown: linkedBefore, watched: afterWatched),
                    _half(shown: linkedAfter, watched: step.isWatched),
                  ]),
                ),
                step.isWatched
                    ? const SagaWatchedDisc()
                    : _NumberDisc(number: number, current: step.isCurrent),
              ],
            ),
          ),
          const SizedBox(height: _labelGap),
          SizedBox(
            height: _labelHeight(context),
            child: Text(
              labelOf(step.state),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: step.isWatched
                    ? AppColors.success
                    : step.isCurrent
                        ? AppColors.accentMuted
                        : AppColors.textMuted,
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Vide pour un film absent : la pastille de son affiche le dit déjà.
  static String labelOf(SagaStepState state) => switch (state) {
        SagaStepState.watched => tr('Vu'),
        SagaStepState.inProgress => tr('En cours'),
        SagaStepState.next => tr('À suivre'),
        SagaStepState.toWatch => tr('À voir'),
        SagaStepState.unknown || SagaStepState.missing => '',
      };

  static Widget _half({required bool shown, required bool watched}) => Expanded(
        child: shown
            ? ColoredBox(
                color: watched ? AppColors.success : AppColors.border,
                child: const SizedBox.expand(),
              )
            : const SizedBox.shrink(),
      );
}

class _NumberDisc extends StatelessWidget {
  const _NumberDisc({required this.number, required this.current});

  final int number;
  final bool current;

  @override
  Widget build(BuildContext context) => Container(
        width: SagaWatchedDisc.size,
        height: SagaWatchedDisc.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: current ? AppColors.accent : AppColors.border,
          shape: BoxShape.circle,
          border: current
              ? Border.all(
                  color: AppColors.accent.withValues(alpha: 0.25),
                  width: 5,
                  strokeAlign: BorderSide.strokeAlignOutside,
                )
              : null,
        ),
        child: Text(
          '$number',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: current ? AppColors.onAccent : AppColors.textSecondary,
            fontSize: AppType.callout,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      );
}
