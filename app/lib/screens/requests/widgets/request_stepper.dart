import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../request_stage.dart';

/// Le parcours d'une demande en quatre étapes : demandée, approuvée,
/// téléchargée, disponible ([RequestTimeline.steps]).
///
/// [labels] à faux n'en garde que les points et les traits, avec le nom de
/// l'étape en cours à leur droite : sur une carte étroite, quatre noms ne
/// tiennent pas sous quatre points.
class RequestStepper extends StatelessWidget {
  const RequestStepper({super.key, required this.status, this.labels = true});

  final MyRequestStatus status;
  final bool labels;

  static const double _dot = 18;

  /// L'étape à nommer quand il n'y a qu'un nom : celle qui se fait ou qu'on
  /// attend, sinon la dernière franchie.
  static RequestStep _current(List<RequestStep> steps) {
    for (final step in steps) {
      if (step.state == RequestStepState.active ||
          step.state == RequestStepState.waiting) {
        return step;
      }
    }
    return steps.lastWhere((step) => step.state == RequestStepState.done,
        orElse: () => steps.first);
  }

  @override
  Widget build(BuildContext context) {
    final steps = RequestTimeline.steps(status);
    final current = _current(steps);
    final track = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(top: _dot / 2 - 1),
                // Le trait est franchi quand l'étape où il mène l'est.
                color: steps[i].state == RequestStepState.todo
                    ? AppColors.border
                    : AppColors.textPrimary,
              ),
            ),
          labels
              ? _LabelledStep(step: steps[i])
              : _StepDot(state: steps[i].state),
        ],
      ],
    );
    return Semantics(
      container: true,
      label: tr('Étape : {0}', [current.label]),
      child: ExcludeSemantics(
        child: labels
            ? track
            : Row(
                children: [
                  SizedBox(width: 104, child: track),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      current.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w700,
                        color: _ink(current.state),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

Color _ink(RequestStepState state) => switch (state) {
      RequestStepState.todo => AppColors.textMuted,
      RequestStepState.waiting => AppColors.warning,
      _ => AppColors.textPrimary,
    };

class _LabelledStep extends StatelessWidget {
  const _LabelledStep({required this.step});

  final RequestStep step;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // « Téléchargement », le plus long des noms, y tient en entier.
      width: 104,
      child: Column(
        children: [
          _StepDot(state: step.state),
          const SizedBox(height: 6),
          Text(
            step.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              color: _ink(step.state),
            ),
          ),
        ],
      ),
    );
  }
}

/// Le point d'une étape : plein et coché quand elle est franchie, bleu quand
/// elle se fait, cerclé d'orange quand on attend une décision, creux sinon.
/// La forme change avec la couleur : l'état se lit sans elle.
class _StepDot extends StatelessWidget {
  const _StepDot({required this.state});

  final RequestStepState state;

  @override
  Widget build(BuildContext context) {
    final (fill, ring, icon) = switch (state) {
      RequestStepState.done => (
          AppColors.textPrimary,
          AppColors.textPrimary,
          AppIcons.check
        ),
      RequestStepState.active => (
          AppColors.progress,
          AppColors.progress,
          AppIcons.download
        ),
      RequestStepState.waiting => (
          AppColors.background,
          AppColors.warning,
          null
        ),
      RequestStepState.todo => (AppColors.background, AppColors.border, null),
    };
    return Container(
      width: RequestStepper._dot,
      height: RequestStepper._dot,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 2),
      ),
      child: icon == null
          ? null
          : Icon(
              icon,
              size: 10,
              color: state == RequestStepState.done
                  ? AppColors.background
                  : AppColors.onAccent,
            ),
    );
  }
}
