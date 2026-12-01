import 'package:material_ui/material_ui.dart';
import '../../../models/media_request.dart';
import '../../../utils/poster_url.dart';
import '../../../widgets/global/poster_card.dart';
import '../../../widgets/global/poster_card_details.dart';
import '../../../l10n/tr.dart';
import '../../../widgets/global/poster_flight.dart';
import '../../../widgets/global/unavailable_badge.dart';
import '../request_detail_launch.dart';
import 'request_status_dot.dart';

/// Une affiche du catalogue Demander, comme les cartes d'OnyxHub
/// (`MediaCard`) : l'affiche seule, la pastille de statut en haut à droite, et
/// le titre, le type et le résumé qui montent du bas quand elle est pointée.
///
/// Sans [onTap], toucher la carte ouvre la fiche par l'envol de l'affiche
/// (`openRequestDetail`), et s'attarder dessus préchauffe les images que
/// l'envol dessinera.
class RequestMediaCard extends StatelessWidget {
  final RequestMediaItem item;
  final VoidCallback? onTap;

  /// Vrai dans une liste qui mêle la bibliothèque et le catalogue (la
  /// recherche, ADR-0129) : l'affiche se voile et porte la pastille
  /// « Indispo », le signe des titres que le serveur n'a pas. Dans le
  /// catalogue Demander, où tout se demande, la pastille de statut suffit.
  final bool marksUnavailable;

  /// Voir [PosterCard.scrollAlignment].
  final double scrollAlignment;

  /// Faux quand l'écran présente déjà le titre pointé ailleurs (l'aperçu de
  /// la recherche du bureau) : le cartouche le dirait deux fois.
  final bool showDetails;

  /// Voir [PosterCard.highlight].
  final PosterHighlight highlight;

  /// Vrai dans le catalogue Demander : la pastille de statut dit son nom
  /// ([RequestStatusDot.labelled]). Ailleurs, le point seul.
  final bool labelledStatus;

  /// L'avancement du téléchargement de ce titre, de 0 à 100, quand le compte
  /// l'a demandé et que le compagnon le donne.
  final double? progress;

  const RequestMediaCard({
    super.key,
    required this.item,
    this.onTap,
    this.marksUnavailable = false,
    this.scrollAlignment = 0.5,
    this.showDetails = true,
    this.highlight = PosterHighlight.none,
    this.labelledStatus = false,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    return PosterCard(
      posterUrl: cardPosterUrl(item.posterUrl),
      title: item.title,
      showMeta: false,
      dimmed: marksUnavailable,
      scrollAlignment: scrollAlignment,
      highlight: highlight,
      onTap: onTap ?? () => openRequestDetail(context, item),
      onPrefetch: onTap != null
          ? null
          : () => PosterFlight.warm(
                context,
                posterUrl: cardPosterUrl(item.posterUrl),
                posterWidth: context.size?.width ?? 0,
                backdropUrl: detailBackdropUrl(item.backdropUrl),
              ),
      hoverDetails: showDetails
          ? PosterCardDetails(
              title: item.title,
              typeLabel: item.mediaType == RequestMediaType.movie
                  ? tr('Film')
                  : tr('Série'),
              facts: [
                if (item.year != null) item.year!,
                if (item.rating > 0) '★ ${item.rating.toStringAsFixed(1)}',
              ].join('  ·  '),
              overview: item.overview,
            )
          : null,
      overlays: [
        if (marksUnavailable)
          Positioned(
            top: PosterCard.overlayInset,
            right: PosterCard.overlayInset,
            child: UnavailableBadge(
              requested: item.status != RequestMediaStatus.unknown,
            ),
          )
        else if (item.status != RequestMediaStatus.unknown)
          Positioned(
            top: PosterCard.overlayInset,
            right: PosterCard.overlayInset,
            child: RequestStatusDot(
              status: item.status,
              awaitingRelease: item.isAwaitingRelease(),
              labelled: labelledStatus,
              progress: progress,
            ),
          ),
      ],
    );
  }
}
