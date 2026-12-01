import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../calendar_entry_launch.dart';
import 'calendar_shared.dart';
import 'calendar_spotlight_actions.dart';

/// Briques du panneau du jour de la vue Mois : la sortie mise en avant, les
/// autres sorties du jour en lignes compactes, et les lignes « Ensuite ».
///
/// Chaque brique reçoit une œuvre déjà regroupée
/// (`groupCalendarEntriesByShow`) : une saison sortie d'un coup reste une
/// seule carte, avec ses épisodes en pastilles.

/// Sous-titre d'une œuvre du jour : l'épisode (« S2 · É9 · Le signal ») ou,
/// pour plusieurs épisodes le même jour, leur nombre.
String monthGroupSubtitle(List<CalendarEntry> group) {
  if (group.length > 1) {
    return trPlural(group.length, '{0} épisode', '{0} épisodes');
  }
  return group.first.programSubtitle;
}

/// Première œuvre du jour : image 16:9 avec titre, épisode, provenance, heure
/// et badge, puis les actions du bandeau Programme (lecture, reprise ou
/// fiche, voir `ProgramSpotlightActions`).
class MonthDayHero extends StatelessWidget {
  const MonthDayHero({super.key, required this.group});

  final List<CalendarEntry> group;

  @override
  Widget build(BuildContext context) {
    final first = group.first;
    final ready = group.every((e) => e.ready);
    final time = first.timeLabel;
    final badge = first.badgeLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: tr('Fiche de {0}', [first.title]),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openCalendarEntry(context, first),
              child: Stack(
                children: [
                  CalendarPoster(
                    title: first.title,
                    hue: first.hue,
                    posterUrl: first.landscapeImageUrl,
                    fallbackPosterUrl: first.posterUrl,
                    tmdbTargetSize: 'w780',
                    aspectRatio: 16 / 9,
                    borderRadius: 14,
                  ),
                  // Voile du bas pour lire le titre sur n'importe quelle
                  // image, et léger voile du haut pour les badges.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.background.withValues(alpha: 0.25),
                            AppColors.background.withValues(alpha: 0),
                            AppColors.background.withValues(alpha: 0.92),
                          ],
                          stops: const [0, 0.32, 1],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    top: 10,
                    child: Row(
                      children: [
                        if (badge != null) _HeroChip(label: badge, light: true),
                        if (badge != null && group.length > 1)
                          const SizedBox(width: 6),
                        if (group.length > 1)
                          _HeroChip(
                            label: trPlural(
                              group.length,
                              '{0} épisode',
                              '{0} épisodes',
                            ),
                          ),
                        const Spacer(),
                        if (time != null) _HeroChip(label: tr('à {0}', [time])),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CalendarSourcePill(source: first.source, ready: ready),
                        const SizedBox(height: 6),
                        Text(
                          first.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppType.title3,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          monthGroupSubtitle(group),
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
                ],
              ),
            ),
          ),
        ),
        if (group.length > 1) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final entry in group) _EpisodeChip(entry: entry),
            ],
          ),
        ],
        const SizedBox(height: 12),
        ProgramSpotlightActions(entry: first),
      ],
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.label, this.light = false});

  final String label;

  /// Fond clair pour le badge d'épisode (« Finale »), qui doit ressortir des
  /// autres mentions posées sur l'image.
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: light ? AppColors.textPrimary : AppColors.glassFillStrong,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: AppType.micro,
          fontWeight: FontWeight.w800,
          color: light ? AppColors.background : AppColors.textPrimary,
        ),
      ),
    );
  }
}

/// Un épisode d'une saison sortie d'un coup : lecture s'il est déjà sur le
/// serveur, sinon sa fiche.
class _EpisodeChip extends StatelessWidget {
  const _EpisodeChip({required this.entry});

  final CalendarEntry entry;

  @override
  Widget build(BuildContext context) {
    final number = entry.episodeNumber;
    final label =
        number != null ? tr('É{0}', [number]) : entry.shortEpisodeLabel;
    final hint = entry.ready
        ? tr('Lire {0}', [entry.programSubtitle])
        : entry.programSubtitle;
    return Tooltip(
      message: hint,
      child: Semantics(
        button: true,
        label: hint,
        child: Material(
          color: AppColors.glassFill,
          borderRadius: BorderRadius.circular(7),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => entry.ready
                ? playCalendarEntry(context, entry)
                : openCalendarEntry(context, entry),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 36, minHeight: 26),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (entry.ready) ...[
                      const Icon(
                        AppIcons.play,
                        size: 9,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Une autre œuvre du jour, sous la carte mise en avant : vignette 16:9,
/// titre, épisode, et lecture directe quand elle est déjà là.
class MonthDayEntryRow extends StatelessWidget {
  const MonthDayEntryRow({super.key, required this.group});

  final List<CalendarEntry> group;

  @override
  Widget build(BuildContext context) {
    final first = group.first;
    final ready = group.every((e) => e.ready);
    final time = first.timeLabel;
    final subtitle = monthGroupSubtitle(group);
    return MonthPanelTapRow(
      label: tr('{0}, {1}', [first.title, subtitle]),
      onTap: () => openCalendarEntry(context, first),
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: CalendarPoster(
              title: first.title,
              hue: first.hue,
              posterUrl: first.landscapeImageUrl,
              fallbackPosterUrl: first.posterUrl,
              tmdbTargetSize: 'w300',
              aspectRatio: 16 / 9,
              borderRadius: 7,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  first.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  time == null ? subtitle : tr('{0} · {1}', [subtitle, time]),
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
          const SizedBox(width: 8),
          if (ready && group.length == 1)
            CalendarRoundIconButton(
              icon: AppIcons.play,
              tooltip: tr('Lire {0}', [first.title]),
              onPressed: () => playCalendarEntry(context, first),
              size: 30,
              iconSize: 12,
            )
          else
            Tooltip(
              message: CalendarFormat.sourceHint(first.source, ready: ready),
              child: CalendarSourceDot(source: first.source, ready: ready),
            ),
        ],
      ),
    );
  }
}

/// Ligne « Ensuite » : date, affiche, titre et épisode d'une sortie à venir.
/// Un clic sélectionne son jour dans la grille.
class MonthUpcomingRow extends StatelessWidget {
  const MonthUpcomingRow({
    super.key,
    required this.group,
    required this.onTap,
  });

  final List<CalendarEntry> group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final first = group.first;
    final day = first.date;
    final ready = group.every((e) => e.ready);
    final weekday = CalendarFormat.weekdayShort(day.weekday);
    return MonthPanelTapRow(
      label: tr('{0}, {1} {2} {3}', [
        first.title,
        weekday,
        day.day,
        CalendarFormat.monthShort(day.month),
      ]),
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(
            width: 50,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  weekday,
                  style: const TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                Text(
                  tr('{0} {1}', [
                    day.day,
                    CalendarFormat.monthShort(day.month),
                  ]),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 22,
            child: CalendarPoster(
              title: first.title,
              hue: first.hue,
              posterUrl: first.posterUrl,
              borderRadius: 4,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  first.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w700,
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
          const SizedBox(width: 8),
          CalendarSourceDot(source: first.source, ready: ready),
        ],
      ),
    );
  }
}

/// Ligne cliquable du panneau, avec le survol discret de la bulle d'avant.
class MonthPanelTapRow extends StatelessWidget {
  const MonthPanelTapRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: AppColors.glassFill,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: child,
        ),
      ),
    );
  }
}
