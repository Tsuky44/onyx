import 'package:material_ui/material_ui.dart';

import '../../tv/nav/tv_region.dart';
import '../../utils/responsive.dart';
import 'detail_metadata.dart';
import 'poster_card.dart';
import 'poster_rail_clip.dart';

/// Une rangée d'affiches seules au pied d'une fiche (« Titres similaires »,
/// « Recommandations »), la même dans la bibliothèque et les demandes.
class PosterRail extends StatelessWidget {
  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const PosterRail({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    if (itemCount == 0) return const SizedBox.shrink();
    final pad = AppLayout.pagePadding(context);
    final cardWidth = AppLayout.isCompact(context) ? 112.0 : 142.0;
    final room = PosterCard.railRoom(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding:
              EdgeInsets.fromLTRB(pad, 8, pad, (16 - room.top).clamp(0, 16)),
          child: Text(title, style: detailSectionTitleStyle(context)),
        ),
        // Comme les rangées de l'accueil, on y entre par la première carte
        // (ADR-0113). Sans clé : sa mémoire ne passe pas d'une fiche à
        // l'autre — voir [TvRegion.id].
        TvRegion.rail(
          child: SizedBox(
            height: cardWidth / AppLayout.posterOnlyAspectRatio + room.vertical,
            child: PosterRailClip(
              child: ListView.separated(
                scrollCacheExtent: AppLayout.imageCacheExtent(context),
                scrollDirection: Axis.horizontal,
                // Le bord est celui de [PosterRailClip] : l'affiche soulevée
                // et son ombre débordent en hauteur.
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(pad, room.top, pad, room.bottom),
                itemCount: itemCount,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) => SizedBox(
                    width: cardWidth, child: itemBuilder(context, index)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
