import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../models/calendar.dart';
import '../../providers/calendar_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../tv/nav/tv_region.dart';
import '../../tv/tv_mode.dart';
import '../../utils/poster_url.dart';
import '../../utils/responsive.dart';
import '../../widgets/global/poster_card.dart';
import '../../widgets/global/poster_card_details.dart';
import '../../widgets/global/poster_rail_clip.dart';
import '../calendar/calendar_entry_launch.dart';
import '../calendar/widgets/calendar_shared.dart';

/// Rangée « Cette semaine » posée sur l'accueil juste sous « Reprendre la
/// lecture » (point d'entrée 1 de la maquette). Masquée s'il n'y a aucune
/// sortie dans les 7 prochains jours. Ses cartes se comportent comme les
/// autres affiches de l'accueil ; « Tout voir » ouvre l'onglet « À venir ».
class HomeCalendarRow extends StatelessWidget {
  const HomeCalendarRow({super.key});

  @override
  Widget build(BuildContext context) {
    final calendar = Provider.of<CalendarProvider?>(context);
    if (calendar == null) return const SizedBox.shrink();

    final items = calendar.thisWeekEntries;
    if (items.isEmpty) return const SizedBox.shrink();

    final pad = AppLayout.pagePadding(context);
    final compact = AppLayout.isCompact(context);
    final isTv = TvScope.of(context);
    final cardWidth = AppLayout.mediaRowCardWidth(context);
    final gap = AppLayout.mediaRowGap(context);
    // Même géométrie que les autres rangées de l'accueil (`MediaRow`) : la
    // marge autour de la rangée laisse l'affiche se soulever sans être
    // découpée.
    final room = PosterCard.railRoom(context);
    final rowHeight =
        cardWidth / AppLayout.posterOnlyAspectRatio + room.vertical;

    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Cette semaine'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: isTv ? FontWeight.w700 : FontWeight.w600,
                          fontSize: isTv
                              ? AppType.title1
                              : (compact ? AppType.headline : AppType.title3),
                          letterSpacing: -0.3,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: () => calendar.openCalendar(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('Tout voir'),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        AppIcons.chevronRight,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // La marge réservée au soulèvement ([PosterCard.railRoom]) est
          // reprise ici, pour que l'écart visible sous le titre ne change pas.
          SizedBox(height: (12 - room.top).clamp(0, 12).toDouble()),
          TvRegion.rail(
            id: 'home/this-week',
            child: SizedBox(
              height: rowHeight,
              child: PosterRailClip(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  scrollCacheExtent: AppLayout.imageCacheExtent(context),
                  // Le bord est celui de [PosterRailClip] : l'affiche soulevée
                  // et son ombre débordent en hauteur.
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.only(
                    left: pad,
                    right: pad,
                    top: room.top,
                    bottom: room.bottom,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final entry = items[index];
                    return Padding(
                      key: TvRegion.itemKey(context, entry.id),
                      padding: EdgeInsets.only(
                        right: index == items.length - 1 ? 0 : gap,
                      ),
                      child: SizedBox(
                        width: cardWidth,
                        child: _HomeCalendarCard(
                          entry: entry,
                          today: calendar.today,
                          serverBaseUrl: calendar.apiClient.baseUrl,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Une sortie de la semaine : l'affiche partagée de l'accueil
/// ([PosterCard] : survol qui la soulève, détail au survol, focus de la
/// télécommande), le jour en pastille, et la fiche au clic. La carte d'avant
/// n'avait ni survol ni retour au clic, et le clic changeait d'onglet au lieu
/// d'ouvrir le titre comme partout ailleurs.
class _HomeCalendarCard extends StatelessWidget {
  const _HomeCalendarCard({
    required this.entry,
    required this.today,
    required this.serverBaseUrl,
  });

  final CalendarEntry entry;
  final DateTime today;
  final String? serverBaseUrl;

  @override
  Widget build(BuildContext context) {
    final isToday = entry.date == today;
    final dayLabel = CalendarFormat.shortDayLabel(entry, today);
    final isShow = entry.kind == CalendarEntryKind.show;
    final badge = entry.badgeLabel;

    return PosterCard(
      posterUrl: cardPosterUrl(entry.posterUrl, serverBaseUrl: serverBaseUrl),
      title: entry.title,
      showMeta: false,
      compact: true,
      placeholderIcon: isShow ? AppIcons.series : AppIcons.movie,
      onTap: () => openCalendarEntry(context, entry),
      hoverDetails: PosterCardDetails(
        title: entry.title,
        typeLabel: isShow ? tr('Série') : tr('Film'),
        // Le jour est déjà dans la pastille : le détail garde la place pour
        // l'épisode.
        facts: badge == null
            ? entry.programSubtitle
            : tr('{0} · {1}', [entry.programSubtitle, badge]),
      ),
      overlays: [
        Positioned(
          top: PosterCard.overlayInset,
          left: PosterCard.overlayInset,
          child: _DayPill(label: dayLabel, highlighted: isToday),
        ),
        if (entry.ready)
          Positioned(
            top: PosterCard.overlayInset,
            right: PosterCard.overlayInset,
            child: Tooltip(
              message: CalendarFormat.sourceLabel(entry.source, ready: true),
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  AppIcons.play,
                  size: 10,
                  color: AppColors.background,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Jour de la sortie posé sur l'affiche ; aujourd'hui ressort en clair.
class _DayPill extends StatelessWidget {
  const _DayPill({required this.label, required this.highlighted});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.textPrimary : AppColors.glassFillStrong,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w800,
          color: highlighted ? AppColors.background : AppColors.textPrimary,
        ),
      ),
    );
  }
}
