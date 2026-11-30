import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/glass_chrome.dart';
import 'calendar_shared.dart';

/// Hauteur visée par la bulle d'une journée, pour que `OnyxMenuPlacement`
/// choisisse au-dessus ou au-dessous de la case avant la mise en page.
double monthDayPopoverHeight(List<CalendarEntry> entries) {
  final groups = groupCalendarEntriesByShow(entries);
  var height = 56.0;
  for (final group in groups) {
    height += 72.0 + (group.length > 1 ? group.length * 30.0 : 0);
  }
  return math.min(440.0, height);
}

/// Panneau de détail d'une journée du calendrier (survol ou clic dans la
/// vue Mois), encapsulé dans un [GlassSurface] borné à 340 px de large.
///
/// Les sorties y sont regroupées par œuvre : une vignette par série, puis
/// une ligne par épisode, chacune avec sa propre lecture quand il est déjà
/// sur le serveur. Sept épisodes d'une même série répétaient sinon sept fois
/// la même vignette et le même titre.
class MonthDayPopoverPanel extends StatelessWidget {
  const MonthDayPopoverPanel({
    super.key,
    required this.day,
    required this.today,
    required this.entries,
    required this.onClose,
    required this.onTapEntry,
    required this.onPlayEntry,
  });

  final DateTime day;
  final DateTime today;
  final List<CalendarEntry> entries;
  final VoidCallback onClose;
  final ValueChanged<CalendarEntry> onTapEntry;
  final ValueChanged<CalendarEntry> onPlayEntry;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 340,
      child: GlassSurface(
        dense: true,
        borderRadius: BorderRadius.circular(16),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
        child: _MonthDayPopoverContent(
          day: day,
          today: today,
          entries: entries,
          onClose: onClose,
          onTapEntry: onTapEntry,
          onPlayEntry: onPlayEntry,
        ),
      ),
    );
  }
}

class _MonthDayPopoverContent extends StatelessWidget {
  const _MonthDayPopoverContent({
    required this.day,
    required this.today,
    required this.entries,
    required this.onClose,
    required this.onTapEntry,
    required this.onPlayEntry,
  });

  final DateTime day;
  final DateTime today;
  final List<CalendarEntry> entries;
  final VoidCallback onClose;
  final ValueChanged<CalendarEntry> onTapEntry;
  final ValueChanged<CalendarEntry> onPlayEntry;

  @override
  Widget build(BuildContext context) {
    final rel = CalendarFormat.relativeInDays(day, today);
    final isPast = day.isBefore(today);
    final delta = day.difference(today).inDays;
    final showsRelativeInTitle = delta == 0 || delta == 1;
    final groups = groupCalendarEntriesByShow(entries);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                CalendarFormat.dayHeader(day, today),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // « Aujourd'hui » et « Demain » sont déjà le titre : on ne
            // répète la distance que pour les autres jours.
            if (!showsRelativeInTitle)
              Text(
                rel.toUpperCase(),
                style: TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: isPast ? AppColors.textMuted : AppColors.accentMuted,
                ),
              ),
            const Spacer(),
            Tooltip(
              message: tr('Fermer'),
              child: Semantics(
                button: true,
                label: tr('Fermer'),
                child: InkWell(
                  onTap: onClose,
                  borderRadius: BorderRadius.circular(14),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      AppIcons.close,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, group) in groups.indexed) ...[
                  if (index > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                  _PopoverShowGroup(
                    entries: group,
                    onTapEntry: onTapEntry,
                    onPlayEntry: onPlayEntry,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Une œuvre de la journée : vignette, titre et provenance, puis ses
/// épisodes. Une seule sortie garde la ligne compacte d'avant.
class _PopoverShowGroup extends StatelessWidget {
  const _PopoverShowGroup({
    required this.entries,
    required this.onTapEntry,
    required this.onPlayEntry,
  });

  final List<CalendarEntry> entries;
  final ValueChanged<CalendarEntry> onTapEntry;
  final ValueChanged<CalendarEntry> onPlayEntry;

  @override
  Widget build(BuildContext context) {
    final first = entries.first;
    final single = entries.length == 1;
    final ready = entries.every((e) => e.ready);

    final header = Row(
      children: [
        SizedBox(
          width: 88,
          child: CalendarPoster(
            title: first.title,
            hue: first.hue,
            posterUrl: first.landscapeImageUrl,
            fallbackPosterUrl: first.posterUrl,
            tmdbTargetSize: 'w780',
            aspectRatio: 16 / 9,
            borderRadius: 8,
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
                single
                    ? first.programSubtitle
                    : trPlural(entries.length, '{0} épisode', '{0} épisodes'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.caption,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 5),
              CalendarSourcePill(source: first.source, ready: ready),
            ],
          ),
        ),
        if (single && first.ready)
          _PopoverPlayButton(
            title: first.title,
            onTap: () => onPlayEntry(first),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PopoverTapRow(
          label: '${first.title}, ${first.programSubtitle}',
          onTap: () => onTapEntry(first),
          child: header,
        ),
        if (!single)
          for (final entry in entries)
            _PopoverTapRow(
              label: '${entry.title}, ${entry.programSubtitle}',
              onTap: () => onTapEntry(entry),
              dense: true,
              child: Row(
                children: [
                  // Aligne les épisodes sur le titre, sous la vignette.
                  const SizedBox(width: 100),
                  Expanded(
                    child: Text(
                      entry.programSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (entry.ready)
                    _PopoverPlayButton(
                      title: tr('{0} {1}', [
                        entry.title,
                        entry.shortEpisodeLabel,
                      ]),
                      onTap: () => onPlayEntry(entry),
                      compact: true,
                    ),
                ],
              ),
            ),
      ],
    );
  }
}

class _PopoverTapRow extends StatelessWidget {
  const _PopoverTapRow({
    required this.label,
    required this.onTap,
    required this.child,
    this.dense = false,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// Ligne d'épisode sous l'en-tête d'une œuvre : moins de marge verticale.
  final bool dense;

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
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: dense ? 1 : 6),
          child: child,
        ),
      ),
    );
  }
}

/// Lecture d'une sortie déjà sur le serveur, posée à droite de sa ligne
/// plutôt que sur la vignette : à 88 px de large, la pastille couvrait
/// l'affiche entière.
class _PopoverPlayButton extends StatelessWidget {
  const _PopoverPlayButton({
    required this.title,
    required this.onTap,
    this.compact = false,
  });

  final String title;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 22.0 : 30.0;
    return Tooltip(
      message: tr('Lire {0}', [title]),
      child: Semantics(
        button: true,
        label: tr('Lire {0}', [title]),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: EdgeInsets.all(compact ? 3 : 4),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.textPrimary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                AppIcons.play,
                size: compact ? 11 : 13,
                color: AppColors.background,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
