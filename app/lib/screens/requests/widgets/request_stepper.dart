import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../models/request_transfer.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../request_stage.dart';
import 'request_journey_track.dart';

/// Le parcours d'une demande en quatre étapes : demandé, téléchargement,
/// import, disponible ([RequestTimeline.steps]), dessiné par
/// [RequestJourneyTrack].
///
/// [labels] à faux n'en garde que les points et les traits, avec le nom de
/// l'étape en cours à leur droite : sur une carte étroite, quatre noms ne
/// tiennent pas sous quatre points.
class RequestStepper extends StatelessWidget {
  const RequestStepper({
    super.key,
    required this.status,
    this.transfer,
    this.waiting = false,
    this.progress,
    this.labels = true,
  });

  final MyRequestStatus status;

  /// L'étape en cours selon le compagnon (téléchargement ou import) et son
  /// état ; null, le parcours se lit du statut.
  final RequestTransferSummary? transfer;

  /// Le compagnon dit pourquoi rien ne se télécharge encore : le parcours
  /// s'arrête entre « Demandé » et « Téléchargement ».
  final bool waiting;

  /// De 0 à 1 : l'avancement de l'étape en cours, dessiné sur son trait.
  final double? progress;
  final bool labels;

  /// La largeur que prend au plus le parcours sans les noms : trois traits
  /// assez longs pour qu'on y lise une progression.
  static const double _compactWidth = 148;

  /// L'étape à nommer quand il n'y a qu'un nom : celle qui se fait, qu'on
  /// attend ou qui bloque, sinon la dernière franchie.
  static RequestStep _current(List<RequestStep> steps) {
    for (final step in steps) {
      if (step.state != RequestStepState.done &&
          step.state != RequestStepState.todo) {
        return step;
      }
    }
    return steps.lastWhere((step) => step.state == RequestStepState.done,
        orElse: () => steps.first);
  }

  @override
  Widget build(BuildContext context) {
    final steps =
        RequestTimeline.steps(status, transfer: transfer, waiting: waiting);
    final current = _current(steps);
    // Une étape attendue ne se nomme pas : dire « Téléchargement » quand
    // aucune release n'est encore à télécharger laissait croire qu'il tournait.
    final awaited = current.state == RequestStepState.awaited;
    final name = awaited ? tr('En attente') : current.label;
    final track = RequestJourneyTrack(
      steps: steps,
      progress: progress,
      labels: labels,
    );
    return Semantics(
      container: true,
      label: tr('Étape : {0}', [name]),
      child: ExcludeSemantics(
        child: labels
            ? track
            : Row(
                children: [
                  // Le parcours cède de la place avant de déborder : sur un
                  // téléphone étroit, la carte laisse moins que sa largeur.
                  Flexible(
                    flex: 3,
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: _compactWidth),
                      child: track,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 2,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w700,
                        color: awaited
                            ? AppColors.warning
                            : requestStepInk(current.state),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
