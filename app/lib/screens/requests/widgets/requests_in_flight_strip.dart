import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/app_network_image.dart';
import '../request_stage.dart';
import 'request_journey_track.dart';
import 'request_waiting_note.dart';

/// « Vos demandes en cours », en tête du catalogue : ce qu'on a demandé et
/// qui n'est pas encore là, avec son avancement.
///
/// Il fallait ouvrir « Mes demandes » pour savoir qu'un téléchargement en
/// était à la moitié. Le bandeau montre les premières demandes en route
/// ([maxCards]) ; sur téléphone, la plus avancée et le compte des autres.
class RequestsInFlightStrip extends StatelessWidget {
  const RequestsInFlightStrip({
    super.key,
    required this.requests,
    required this.onOpen,
    required this.onSeeAll,
  });

  /// Les demandes ni arrivées ni refusées.
  final List<MyRequest> requests;
  final ValueChanged<MyRequest> onOpen;
  final VoidCallback onSeeAll;

  static const maxCards = 3;

  /// Les plus avancées d'abord : c'est d'elles qu'on attend des nouvelles.
  static List<MyRequest> ordered(List<MyRequest> requests) =>
      [...requests]..sort((a, b) =>
          RequestTimeline.fraction(b).compareTo(RequestTimeline.fraction(a)));

  @override
  Widget build(BuildContext context) {
    if (requests.isEmpty) return const SizedBox.shrink();
    final compact = AppLayout.isCompact(context);
    final sorted = ordered(requests);
    final shown = sorted.take(compact ? 1 : maxCards).toList();
    final others = requests.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Vos demandes en cours'),
                style: const TextStyle(
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: onSeeAll,
              child: Text(tr('Tout voir')),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (compact)
          _InFlightCard(
            request: shown.first,
            others: others,
            onTap: others > 0 ? onSeeAll : () => onOpen(shown.first),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < maxCards; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  // Une place vide garde aux cartes leur largeur : une seule
                  // demande ne s'étire pas sur toute la page.
                  child: i < shown.length
                      ? _InFlightCard(
                          request: shown[i],
                          onTap: () => onOpen(shown[i]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _InFlightCard extends StatelessWidget {
  const _InFlightCard({
    required this.request,
    required this.onTap,
    this.others = 0,
  });

  final MyRequest request;
  final VoidCallback onTap;

  /// Les demandes que la carte résume sans les montrer (téléphone).
  final int others;

  @override
  Widget build(BuildContext context) {
    // Une raison d'attente se lit dans la couleur de l'attente, l'étiquette
    // aussi.
    final waiting = request.status == MyRequestStatus.pending ||
        request.waitingMessage != null;
    final label = RequestTimeline.shortLabel(request);
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 44,
                  height: 66,
                  child: AppNetworkImage(
                    url: request.posterUrl,
                    width: 44,
                    errorWidget: const ColoredBox(
                      color: AppColors.surfaceElevated,
                      child: Center(
                        child: Icon(AppIcons.poster,
                            size: 18, color: AppColors.textMuted),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            request.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppType.body,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            fontWeight: FontWeight.w700,
                            color: waiting
                                ? AppColors.warning
                                : AppColors.accentMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Le même parcours que la carte de « Mes demandes », sans
                    // les noms. Le titre et le statut de la carte se lisent
                    // déjà : il n'ajoute rien à l'oreille.
                    ExcludeSemantics(
                      child: RequestJourneyTrack(
                        steps: RequestTimeline.stepsOf(request),
                        progress: RequestTimeline.stepProgress(request),
                        labels: false,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (others == 0 && request.waitingMessage != null)
                      // Deux lignes : coupée à « Pas encore sorti, le… », la
                      // raison ne disait plus ce qu'on attend.
                      RequestWaitingNote(
                        message: RequestTimeline.sentence(request),
                        dotCenter:
                            RequestJourneyTrack.firstDotCenter(labels: false),
                        maxLines: 2,
                      )
                    else
                      Text(
                        others > 0
                            ? trPlural(
                                others,
                                '+ {0} autre demande en cours',
                                '+ {0} autres demandes en cours',
                              )
                            : RequestTimeline.sentence(request),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.footnote,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (others > 0) ...[
                const SizedBox(width: 6),
                const Icon(AppIcons.chevronRight,
                    size: 18, color: AppColors.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
