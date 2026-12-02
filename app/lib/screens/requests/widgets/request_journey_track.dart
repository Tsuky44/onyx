import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../request_stage.dart';

/// Le parcours en quatre points : demandé, téléchargement, import,
/// disponible. Le trait qui part de l'étape en cours est sa barre de
/// progression ; ceux d'avant sont pleins, ceux d'après vides.
///
/// Le même dessin sert la carte d'une demande, le bandeau de l'onglet et
/// chaque release de la fiche, comme dans MediaHub et sorraa : on lit où ça
/// en est sans changer de repère d'un écran à l'autre.
///
/// [labels] à faux ne garde que les points et les traits : sur une carte
/// étroite, quatre noms ne tiennent pas sous quatre points.
class RequestJourneyTrack extends StatelessWidget {
  const RequestJourneyTrack({
    super.key,
    required this.steps,
    this.progress,
    this.labels = true,
  });

  final List<RequestStep> steps;

  /// De 0 à 1 : l'avancement de l'étape en cours. Null : inconnu, son trait
  /// reste vide.
  final double? progress;
  final bool labels;

  static const double dot = 18;

  /// La largeur d'une étape nommée : « Téléchargement », le plus long des
  /// noms, y tient en entier.
  static const double labelWidth = 104;

  /// La largeur sous laquelle quatre noms ne tiennent plus côte à côte.
  static const double labelsFrom = 4 * labelWidth + 24;

  /// L'abscisse du centre du premier point depuis le bord du parcours : ce qui
  /// s'écrit dessous s'aligne sur lui. Une étape nommée centre son point sur
  /// son nom ; sans les noms, le parcours commence par le point.
  static double firstDotCenter({required bool labels}) =>
      (labels ? labelWidth : dot) / 2;

  /// L'étape qui suit [index] est celle qu'on attend sans que rien n'y mène
  /// encore : le trait s'arrête entre les deux.
  bool _stopsShort(int index) =>
      steps[index + 1].state == RequestStepState.awaited;

  /// Ce que le trait qui part de l'étape [index] a de plein, de 0 à 1.
  double _fill(int index) {
    if (_stopsShort(index)) return 0.5;
    return switch (steps[index].state) {
      RequestStepState.done => 1.0,
      RequestStepState.todo || RequestStepState.awaited => 0.0,
      _ => (progress ?? 0.0).clamp(0.0, 1.0),
    };
  }

  @override
  Widget build(BuildContext context) {
    final segments = [
      for (var i = 0; i < steps.length - 1; i++)
        Expanded(
          child: _Segment(
            fill: _fill(i),
            color: _stopsShort(i)
                ? AppColors.warning
                : _tint(steps[i].state),
            // Avec les noms, le trait part du centre d'une étape et s'arrête
            // au bord des points ; sans eux, il tient entre deux points.
            inset: labels ? dot / 2 + 3 : 3,
          ),
        ),
    ];
    if (!labels) {
      return Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) segments[i - 1],
            _StepDot(state: steps[i].state),
          ],
        ],
      );
    }
    return Stack(
      children: [
        // Les traits vont du centre de la première étape au centre de la
        // dernière : trois parts égales, une par intervalle.
        Positioned(
          top: (dot - _Segment.height) / 2,
          left: labelWidth / 2,
          right: labelWidth / 2,
          child: Row(children: segments),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) const Spacer(),
              _LabelledStep(step: steps[i]),
            ],
          ],
        ),
      ],
    );
  }
}

/// La couleur d'une étape qui n'est ni franchie ni à venir.
Color _tint(RequestStepState state) => switch (state) {
      RequestStepState.done => AppColors.success,
      RequestStepState.failed => AppColors.error,
      RequestStepState.todo || RequestStepState.awaited => AppColors.border,
      _ => AppColors.warning,
    };

/// La couleur du nom d'une étape. Une étape attendue garde la couleur d'une
/// étape à venir : rien ne s'y passe encore.
Color requestStepInk(RequestStepState state) => switch (state) {
      RequestStepState.todo || RequestStepState.awaited => AppColors.textMuted,
      RequestStepState.done => AppColors.textPrimary,
      RequestStepState.failed => AppColors.error,
      _ => AppColors.warning,
    };

class _Segment extends StatelessWidget {
  const _Segment({
    required this.fill,
    required this.color,
    required this.inset,
  });

  final double fill;
  final Color color;
  final double inset;

  static const double height = 4;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: AppColors.border),
              ),
              FractionallySizedBox(
                widthFactor: fill,
                heightFactor: 1,
                child: ColoredBox(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelledStep extends StatelessWidget {
  const _LabelledStep({required this.step});

  final RequestStep step;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: RequestJourneyTrack.labelWidth,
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
              color: requestStepInk(step.state),
            ),
          ),
        ],
      ),
    );
  }
}

/// Le point d'une étape. La forme change avec la couleur, pour que l'état se
/// lise sans elle : vert et coché quand elle est franchie, orange et plein
/// quand elle avance, cerclé avec un cœur quand elle attend, cerclé avec une
/// pause quand elle est bloquée, rouge avec une croix quand elle a échoué,
/// creux quand elle est à venir.
class _StepDot extends StatelessWidget {
  const _StepDot({required this.state});

  final RequestStepState state;

  @override
  Widget build(BuildContext context) {
    final (fill, ring, icon, ink) = switch (state) {
      RequestStepState.done => (
          AppColors.success,
          AppColors.success,
          AppIcons.check,
          AppColors.background
        ),
      RequestStepState.active => (
          AppColors.warning,
          AppColors.warning,
          null,
          AppColors.background
        ),
      RequestStepState.waiting => (
          AppColors.background,
          AppColors.warning,
          null,
          AppColors.warning
        ),
      RequestStepState.stuck => (
          AppColors.background,
          AppColors.warning,
          AppIcons.pause,
          AppColors.warning
        ),
      RequestStepState.failed => (
          AppColors.error,
          AppColors.error,
          AppIcons.close,
          AppColors.onAccent
        ),
      RequestStepState.todo || RequestStepState.awaited => (
          AppColors.background,
          AppColors.border,
          null,
          AppColors.border
        ),
    };
    return Container(
      width: RequestJourneyTrack.dot,
      height: RequestJourneyTrack.dot,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 2),
      ),
      child: icon != null
          ? Icon(icon, size: 10, color: ink)
          : state == RequestStepState.waiting
              ? Container(
                  width: 6,
                  height: 6,
                  decoration:
                      BoxDecoration(color: ink, shape: BoxShape.circle),
                )
              : null,
    );
  }
}
