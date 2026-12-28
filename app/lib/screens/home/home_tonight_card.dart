import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/media.dart';
import '../../models/tonight_idea.dart';
import '../../providers/tonight_provider.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_region.dart';
import '../../tv/tv_mode.dart';
import '../../utils/responsive.dart';
import 'tonight/tonight_accordion.dart';
import 'tonight/tonight_carousel.dart';

/// « Des idées pour ce soir », sous « Reprendre la lecture » : deux ou trois
/// titres que le compte n'a pas vus, et pourquoi ceux-là (ADR
/// 2026-12-25-fytroz-une-idee-pour-ce-soir). Rien sans idée.
///
/// Une idée ouverte en grand et les autres repliées à côté sur un grand écran, de
/// grandes cartes à faire glisser sur un téléphone (ADR
/// 2026-12-28-fytroz-les-idees-du-soir-en-panorama).
class HomeTonightCard extends StatelessWidget {
  const HomeTonightCard({
    super.key,
    required this.onPlay,
    required this.onOpen,
  });

  final void Function(Media title) onPlay;
  final void Function(Media title) onOpen;

  @override
  Widget build(BuildContext context) {
    final tonight = Provider.of<TonightProvider?>(context);
    final ideas = tonight?.ideas ?? const <TonightIdea>[];
    if (tonight == null || ideas.isEmpty) return const SizedBox.shrink();

    final isTv = TvScope.of(context);
    final compact = AppLayout.isCompact(context) && !isTv;
    final pad = AppLayout.pagePadding(context);
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Text(
              ideas.length == 1
                  ? tr('Une idée pour ce soir')
                  : tr('Des idées pour ce soir'),
              // Le titre d'une rangée de l'accueil (`MediaRow`).
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                    fontSize: isTv
                        ? AppType.title1
                        : (compact ? AppType.headline : AppType.title3),
                    letterSpacing: -0.3,
                  ),
            ),
          ),
          const SizedBox(height: 14),
          // Pas d'entrée par le début : on retrouve l'idée qu'on avait ouverte.
          TvRegion.rail(
            id: 'home/tonight',
            entersAtStart: false,
            child: compact
                ? TonightCarousel(
                    ideas: ideas,
                    tonight: tonight,
                    margin: pad,
                    onPlay: onPlay,
                    onOpen: onOpen,
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: TonightAccordion(
                      ideas: ideas,
                      tonight: tonight,
                      isTv: isTv,
                      onPlay: onPlay,
                      onOpen: onOpen,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
