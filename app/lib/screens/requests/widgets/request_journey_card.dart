import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../request_stage.dart';
import 'request_journey_track.dart';
import 'request_waiting_note.dart';

/// Une release sur son parcours : son nom, où elle en est, ses quatre points
/// et ses chiffres.
class RequestJourneyCard extends StatelessWidget {
  const RequestJourneyCard({
    super.key,
    required this.label,
    required this.steps,
    required this.progress,
    required this.details,
    required this.labels,
    this.unit,
    this.title,
    this.waiting,
    this.note,
    this.origin,
    this.failed = false,
    this.done = false,
    this.action,
  });

  /// Ce qu'on peut faire de la release d'ici : relancer un import échoué.
  final Widget? action;

  /// « S02E05 » ou « Saison 2 » ; null pour un film.
  final String? unit;
  final String? title;

  /// L'étape en quelques mots : « Téléchargement », « Copie », « Bloqué »…
  final String label;
  final List<RequestStep> steps;

  /// De 0 à 1 : l'avancement de l'étape en cours.
  final double progress;
  final List<String> details;

  /// Pourquoi rien ne se télécharge encore, sous le parcours arrêté.
  final String? waiting;

  /// Le fichier en cours de copie, ou la raison d'un blocage ou d'un échec.
  final String? note;

  /// L'indexeur, le client et le protocole.
  final String? origin;
  final bool failed;

  /// Tout est franchi : la release est arrivée et le titre est lisible.
  final bool done;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    final ink = failed
        ? AppColors.error
        : done
            ? AppColors.success
            : AppColors.warning;
    const muted = TextStyle(
      color: AppColors.textMuted,
      fontSize: AppType.micro,
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (unit case final unitName?) ...[
                Text(
                  unitName,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
              const SizedBox(width: 10),
              // Bornée : « Réservation de l’espace disque » sur un téléphone,
              // ou un texte agrandi, pousserait la ligne hors de la carte.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            container: true,
            label: tr('Étape : {0}', [label]),
            child: ExcludeSemantics(
              child: RequestJourneyTrack(
                steps: steps,
                progress: progress,
                labels: labels,
              ),
            ),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              details.join(' • '),
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: AppType.footnote,
              ),
            ),
          ],
          if (waiting case final reason?) ...[
            const SizedBox(height: 10),
            // Sur la fiche, la raison se lit entière : ce qui bloque, la
            // date attendue, puis la prochaine recherche.
            RequestWaitingNote(
              message: reason,
              dotCenter: RequestJourneyTrack.firstDotCenter(labels: labels),
              maxLines: 6,
            ),
          ],
          if (note case final noteText?) ...[
            const SizedBox(height: 4),
            Text(
              noteText,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: failed ? AppColors.error : AppColors.textMuted,
                fontSize: AppType.footnote,
              ),
            ),
          ],
          if (origin case final originText?) ...[
            const SizedBox(height: 4),
            Text(
              originText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ],
          if (action case final button?) ...[
            const SizedBox(height: 6),
            button,
          ],
        ],
      ),
    );
  }
}
