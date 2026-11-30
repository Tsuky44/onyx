import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'calendar_shared.dart';

/// Case d'une journée de la vue Mois : numéro du jour, une ligne par œuvre
/// (regroupée par `showId`) et le reste replié sur « + N autres ». Le survol
/// et le toucher sont remontés à [CalendarMonthView], qui ouvre la bulle.
class MonthDayCell extends StatefulWidget {
  const MonthDayCell({
    super.key,
    required this.day,
    required this.isOutsideMonth,
    required this.isToday,
    required this.isSelected,
    required this.isPopoverOpen,
    required this.entries,
    required this.onMouseEnter,
    required this.onMouseExit,
    required this.onTap,
  });

  final DateTime day;
  final bool isOutsideMonth;
  final bool isToday;
  final bool isSelected;
  final bool isPopoverOpen;
  final List<CalendarEntry> entries;
  final VoidCallback onMouseEnter;
  final VoidCallback onMouseExit;
  final VoidCallback onTap;

  @override
  State<MonthDayCell> createState() => _MonthDayCellState();
}

class _MonthDayCellState extends State<MonthDayCell> {
  bool _hovered = false;

  void _setHover(bool hovered) {
    if (_hovered != hovered) {
      setState(() => _hovered = hovered);
    }
    if (hovered) {
      widget.onMouseEnter();
    } else {
      widget.onMouseExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final hasReleases = entries.isNotEmpty;
    final groups = groupCalendarEntriesByShow(entries);
    final outside = widget.isOutsideMonth;
    final active = _hovered || widget.isPopoverOpen;

    // Une journée sans sortie s'efface pour que l'œil aille aux jours qui
    // en ont : sur un mois plein, des cases pleines à l'identique faisaient
    // une grille de boîtes vides.
    final Color backgroundColor;
    if (active && hasReleases) {
      backgroundColor = outside
          ? AppColors.surface.withValues(alpha: 0.7)
          : AppColors.surfaceHover;
    } else if (outside) {
      backgroundColor =
          AppColors.surface.withValues(alpha: hasReleases ? 0.4 : 0.12);
    } else if (hasReleases || widget.isToday) {
      backgroundColor = AppColors.surface;
    } else {
      backgroundColor = AppColors.surface.withValues(alpha: 0.45);
    }

    // Le contour clair ne marque plus que la journée ouverte : posé aussi
    // sur aujourd'hui et sur la sélection, il en restait deux à l'écran et
    // on ne savait plus laquelle était ouverte.
    final Color borderColor;
    final double borderWidth;
    if (widget.isPopoverOpen) {
      borderColor = AppColors.focus.withValues(alpha: 0.85);
      borderWidth = 1.4;
    } else if (_hovered && hasReleases) {
      borderColor = AppColors.focus.withValues(alpha: 0.32);
      borderWidth = 1;
    } else {
      borderColor = Colors.white.withValues(alpha: outside ? 0.03 : 0.06);
      borderWidth = 1;
    }

    final semantic = !hasReleases
        ? CalendarFormat.dayHeader(widget.day, widget.day)
        : '${CalendarFormat.dayHeader(widget.day, widget.day)}, '
            '${trPlural(entries.length, '{0} sortie', '{0} sorties')}';

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label: semantic,
      child: MouseRegion(
        cursor: hasReleases ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (event) {
          if (event.kind != PointerDeviceKind.touch) {
            _setHover(true);
          }
        },
        onExit: (event) {
          if (event.kind != PointerDeviceKind.touch) {
            _setHover(false);
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: AppMotion.fade(context, AppMotion.micro),
                curve: AppMotion.curve,
                padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor, width: borderWidth),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const headerHeight = 22.0;
                    const topGap = 4.0;
                    const rowPitch = 21.0;
                    final available = math.max(
                      0.0,
                      constraints.maxHeight - headerHeight - topGap,
                    );
                    final maxRows =
                        math.max(1, ((available + 3.0) / rowPitch).floor());
                    final hasOverflow = groups.length > maxRows;
                    final shownCount =
                        hasOverflow ? math.max(1, maxRows - 1) : groups.length;
                    final remaining = groups.length - shownCount;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: headerHeight,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _MonthDayNumber(
                              day: widget.day,
                              isToday: widget.isToday,
                              isOutsideMonth: outside,
                              hasReleases: hasReleases,
                            ),
                          ),
                        ),
                        if (hasReleases) ...[
                          const SizedBox(height: topGap),
                          for (var i = 0; i < shownCount; i++) ...[
                            if (i > 0) const SizedBox(height: 3),
                            _MonthEntryLine(
                              entries: groups[i],
                              dimmed: outside,
                            ),
                          ],
                          if (hasOverflow) ...[
                            const SizedBox(height: 3),
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                trPlural(
                                  remaining,
                                  '+ {0} autre',
                                  '+ {0} autres',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: AppType.micro,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Numéro du jour : pastille d'accent pour aujourd'hui, et mois abrégé sur
/// le 1er (« 1 déc. ») pour que les jours du mois voisin se lisent comme tels.
class _MonthDayNumber extends StatelessWidget {
  const _MonthDayNumber({
    required this.day,
    required this.isToday,
    required this.isOutsideMonth,
    required this.hasReleases,
  });

  final DateTime day;
  final bool isToday;
  final bool isOutsideMonth;
  final bool hasReleases;

  @override
  Widget build(BuildContext context) {
    final label = day.day == 1
        ? tr('{0} {1}', [day.day, CalendarFormat.monthShort(day.month)])
        : '${day.day}';
    if (isToday) {
      // Sans `alignment` : un Container aligné prend toute la largeur offerte
      // et la pastille barrait la case entière.
      return DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 10),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: AppColors.onAccent,
              ),
            ),
          ),
        ),
      );
    }
    final Color color;
    if (isOutsideMonth) {
      color = AppColors.textMuted.withValues(alpha: hasReleases ? 0.8 : 0.45);
    } else {
      color = hasReleases ? AppColors.textPrimary : AppColors.textMuted;
    }
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppType.subhead,
          fontWeight: FontWeight.w800,
          height: 1.1,
          color: color,
        ),
      ),
    );
  }
}

/// Une œuvre dans une case : pastille de provenance, titre, et le nombre
/// d'épisodes quand la série en sort plusieurs ce jour-là.
class _MonthEntryLine extends StatelessWidget {
  const _MonthEntryLine({
    required this.entries,
    required this.dimmed,
  });

  final List<CalendarEntry> entries;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final entry = entries.first;
    final ready = entries.every((e) => e.ready);
    final count = entries.length;
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color:
            dimmed ? Colors.white.withValues(alpha: 0.03) : AppColors.glassFill,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        children: [
          CalendarSourceDot(
            source: entry.source,
            ready: ready,
            size: 6,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: dimmed
                    ? AppColors.textSecondary.withValues(alpha: 0.65)
                    : AppColors.textPrimary,
              ),
            ),
          ),
          if (count > 1) ...[
            const SizedBox(width: 4),
            Text(
              tr('{0} ép.', [count]),
              maxLines: 1,
              style: TextStyle(
                fontSize: AppType.micro,
                fontWeight: FontWeight.w700,
                height: 1.1,
                color: dimmed
                    ? AppColors.textMuted.withValues(alpha: 0.7)
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
