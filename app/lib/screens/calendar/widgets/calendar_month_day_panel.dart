import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import 'calendar_month_day_hero.dart';
import 'calendar_shared.dart';

/// Panneau du jour sélectionné dans la vue Mois (piste D des maquettes du
/// calendrier) : il remplace la bulle au survol, qui n'existait pas au
/// toucher et disparaissait dès que la souris quittait la case.
///
/// De haut en bas : la date et les flèches vers le jour précédent ou suivant
/// qui a une sortie, la première œuvre du jour mise en avant, les autres en
/// lignes, puis « Ensuite ». Un jour vide montre la prochaine sortie.
class MonthDayPanel extends StatelessWidget {
  const MonthDayPanel({
    super.key,
    required this.day,
    required this.today,
    required this.entries,
    required this.upcoming,
    required this.previousDay,
    required this.nextDay,
    required this.onSelectDay,
    this.expand = true,
  });

  final DateTime day;
  final DateTime today;

  /// Sorties du jour, déjà filtrées par le filtre de l'en-tête.
  final List<CalendarEntry> entries;

  /// Prochaines œuvres après [day] (`upcomingGroupsAfter`).
  final List<List<CalendarEntry>> upcoming;
  final DateTime? previousDay;
  final DateTime? nextDay;
  final ValueChanged<DateTime> onSelectDay;

  /// Occupe toute la hauteur offerte et fait défiler son contenu (à côté de
  /// la grille). Faux sous la grille d'une fenêtre étroite, où la page
  /// entière défile.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final groups = groupCalendarEntriesByShow(entries);
    final later = groups.isEmpty ? upcoming.skip(1).toList() : upcoming;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (groups.isNotEmpty) ...[
          MonthDayHero(key: ValueKey(groups.first.first.id), group: groups.first),
          if (groups.length > 1) const SizedBox(height: 10),
          for (final group in groups.skip(1)) MonthDayEntryRow(group: group),
        ] else
          _EmptyDay(
            next: upcoming.isEmpty ? null : upcoming.first,
            onSelectDay: onSelectDay,
          ),
        if (later.isNotEmpty) ...[
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: AppColors.glassBorder),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 4),
            child: Text(
              tr('Ensuite').toUpperCase(),
              style: const TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: AppColors.textMuted,
              ),
            ),
          ),
          for (final group in later)
            MonthUpcomingRow(
              group: group,
              onTap: () => onSelectDay(group.first.date),
            ),
        ],
      ],
    );

    final header = _PanelHeader(
      day: day,
      today: today,
      entries: entries,
      previousDay: previousDay,
      nextDay: nextDay,
      onSelectDay: onSelectDay,
    );

    return Semantics(
      container: true,
      label: tr('Détail du jour'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: expand
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 14),
                    Expanded(child: SingleChildScrollView(child: body)),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header, const SizedBox(height: 14), body],
                ),
        ),
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.day,
    required this.today,
    required this.entries,
    required this.previousDay,
    required this.nextDay,
    required this.onSelectDay,
  });

  final DateTime day;
  final DateTime today;
  final List<CalendarEntry> entries;
  final DateTime? previousDay;
  final DateTime? nextDay;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final isPast = day.isBefore(today);
    final readyCount = entries.where((e) => e.ready).length;
    final count = entries.isEmpty
        ? tr('Aucune sortie')
        : trPlural(entries.length, '{0} sortie', '{0} sorties');
    final summary = readyCount == 0
        ? count
        : tr('{0} · {1}', [
            count,
            trPlural(readyCount, '{0} disponible', '{0} disponibles'),
          ]);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                CalendarFormat.relativeInDays(day, today).toUpperCase(),
                style: TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: isPast ? AppColors.textMuted : AppColors.accentMuted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tr('{0} {1} {2}', [
                  CalendarFormat.weekdayFull(day.weekday),
                  day.day,
                  CalendarFormat.monthShort(day.month),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.title2,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                summary,
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _JumpButton(
          icon: AppIcons.back,
          tooltip: tr('Jour précédent avec une sortie'),
          target: previousDay,
          onSelectDay: onSelectDay,
        ),
        const SizedBox(width: 4),
        _JumpButton(
          icon: AppIcons.chevronRight,
          tooltip: tr('Jour suivant avec une sortie'),
          target: nextDay,
          onSelectDay: onSelectDay,
        ),
      ],
    );
  }
}

/// Flèche vers le jour précédent ou suivant qui a une sortie, estompée et
/// inerte quand il n'y en a plus.
class _JumpButton extends StatelessWidget {
  const _JumpButton({
    required this.icon,
    required this.tooltip,
    required this.target,
    required this.onSelectDay,
  });

  final IconData icon;
  final String tooltip;
  final DateTime? target;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final day = target;
    return Opacity(
      opacity: day == null ? 0.35 : 1,
      child: IgnorePointer(
        ignoring: day == null,
        child: CalendarRoundIconButton(
          icon: icon,
          tooltip: tooltip,
          onPressed: () {
            if (day != null) onSelectDay(day);
          },
          size: 32,
          iconSize: 14,
        ),
      ),
    );
  }
}

/// Jour sans sortie : le dire, puis proposer la prochaine sortie.
class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.next, required this.onSelectDay});

  final List<CalendarEntry>? next;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final group = next;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Rien de prévu ce jour-là'),
            style: const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Aucune sortie parmi les séries suivies, en cours ou demandées.'),
            style: const TextStyle(
              fontSize: AppType.footnote,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
          if (group != null) ...[
            const SizedBox(height: 10),
            _NextReleaseCard(group: group, onSelectDay: onSelectDay),
          ],
        ],
      ),
    );
  }
}

class _NextReleaseCard extends StatelessWidget {
  const _NextReleaseCard({required this.group, required this.onSelectDay});

  final List<CalendarEntry> group;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final first = group.first;
    final day = first.date;
    final when = tr('{0} {1} {2}', [
      CalendarFormat.weekdayShort(day.weekday),
      day.day,
      CalendarFormat.monthShort(day.month),
    ]);
    return Material(
      color: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: MonthPanelTapRow(
        label: tr('Prochaine sortie · {0}', [when]),
        onTap: () => onSelectDay(day),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: CalendarPoster(
                title: first.title,
                hue: first.hue,
                posterUrl: first.posterUrl,
                borderRadius: 6,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Prochaine sortie · {0}', [when]).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.micro,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                      color: AppColors.accentMuted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    first.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    monthGroupSubtitle(group),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.caption,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              AppIcons.chevronRight,
              size: 15,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
