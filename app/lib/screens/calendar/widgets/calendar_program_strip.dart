import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import 'calendar_shared.dart';

/// Nombre de jours que la frise montre à la fois.
const int kProgramStripDays = 14;

/// Premier jour de la page de frise qui contient [day] : les pages font
/// [kProgramStripDays] jours et partent d'aujourd'hui, pour qu'une flèche
/// et le défilement tombent sur les mêmes fenêtres.
DateTime programStripPageStart(DateTime day, DateTime today) {
  final delta = day.difference(today).inDays;
  if (delta <= 0) return today;
  final page = delta ~/ kProgramStripDays;
  return DateTime(
      today.year, today.month, today.day + page * kProgramStripDays);
}

/// Frise collante de 14 jours servant de sommaire et d'accès rapide dans la vue
/// Programme. Les flèches feuillettent la frise de 14 jours en 14 jours,
/// jusqu'à la dernière sortie annoncée, sans faire défiler la liste : le clic
/// sur un jour y emmène. Le défilement de la liste fait suivre la fenêtre.
class ProgramStripHeaderDelegate extends SliverPersistentHeaderDelegate {
  const ProgramStripHeaderDelegate({
    required this.height,
    required this.horizontalPadding,
    required this.today,
    required this.lastDay,
    required this.countsByDay,
    required this.selectedDay,
    required this.windowStart,
    required this.onSelectDay,
    required this.onShiftWindow,
  });

  final double height;
  final double horizontalPadding;
  final DateTime today;

  /// Dernier jour avec une sortie : borne la flèche « suivant ».
  final DateTime lastDay;
  final Map<DateTime, int> countsByDay;
  final ValueNotifier<DateTime> selectedDay;

  /// Premier jour de la fenêtre affichée (aujourd'hui + 14 × n).
  final ValueNotifier<DateTime> windowStart;
  final ValueChanged<DateTime> onSelectDay;

  /// -1 ou +1 : fenêtre précédente ou suivante.
  final ValueChanged<int> onShiftWindow;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.background,
            AppColors.background,
            AppColors.background.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.84, 1.0],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          6,
          horizontalPadding,
          12,
        ),
        child: ListenableBuilder(
          listenable: Listenable.merge([selectedDay, windowStart]),
          builder: (context, _) {
            final start = windowStart.value;
            final active = selectedDay.value;
            final canBack = start.isAfter(today);
            final canForward = !DateTime(
              start.year,
              start.month,
              start.day + kProgramStripDays,
            ).isAfter(lastDay);
            return Row(
              children: [
                _StripArrow(
                  icon: AppIcons.back,
                  tooltip: tr('14 jours précédents'),
                  onPressed: canBack ? () => onShiftWindow(-1) : null,
                ),
                const SizedBox(width: 6),
                for (var i = 0; i < kProgramStripDays; i++) ...[
                  if (i == 7)
                    Container(
                      width: 1,
                      height: 34,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: AppColors.border,
                    )
                  else if (i > 0)
                    const SizedBox(width: 4),
                  Expanded(
                    child: Builder(builder: (context) {
                      final day =
                          DateTime(start.year, start.month, start.day + i);
                      return _StripDayCell(
                        day: day,
                        today: today,
                        isToday: day == today,
                        isSelected: active == day,
                        releaseCount: countsByDay[day] ?? 0,
                        onTap: () => onSelectDay(day),
                      );
                    }),
                  ),
                ],
                const SizedBox(width: 6),
                _StripArrow(
                  icon: AppIcons.chevronRight,
                  tooltip: tr('14 jours suivants'),
                  onPressed: canForward ? () => onShiftWindow(1) : null,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant ProgramStripHeaderDelegate oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.horizontalPadding != horizontalPadding ||
      oldDelegate.today != today ||
      oldDelegate.lastDay != lastDay ||
      oldDelegate.countsByDay != countsByDay;
}

/// Flèche ronde d'un bout de la frise, estompée quand il n'y a plus rien
/// de ce côté.
class _StripArrow extends StatelessWidget {
  const _StripArrow({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Opacity(
          opacity: enabled ? 1 : 0.3,
          child: Material(
            color: AppColors.glassFill,
            shape: CircleBorder(
              side: BorderSide(color: AppColors.glassBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 34,
                height: 34,
                child: Icon(icon, size: 15, color: AppColors.textPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripDayCell extends StatelessWidget {
  const _StripDayCell({
    required this.day,
    required this.today,
    required this.isToday,
    required this.isSelected,
    required this.releaseCount,
    required this.onTap,
  });

  final DateTime day;
  final DateTime today;
  final bool isToday;
  final bool isSelected;
  final int releaseCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasReleases = releaseCount > 0;
    // Le 1er d'un mois porte son mois à la place du jour de la semaine :
    // une fois la frise avancée de quelques semaines, c'est le seul repère.
    final dayLabel = isToday
        ? tr('auj.')
        : (day.day == 1
            ? CalendarFormat.monthShort(day.month)
            : CalendarFormat.weekdayShort(day.weekday));
    final semantic = CalendarFormat.dayHeader(day, today);
    final smallColor = isSelected
        ? AppColors.background
        : (day.day == 1
            ? AppColors.accentMuted
            : (hasReleases || isToday
                ? AppColors.textSecondary
                : AppColors.textMuted));
    final numColor = isSelected
        ? AppColors.background
        : (hasReleases || isToday
            ? AppColors.textPrimary
            : AppColors.textMuted);
    final dotColor =
        isSelected ? AppColors.background : AppColors.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: isToday ? tr('Aujourd’hui {0}', [day.day]) : semantic,
      child: Material(
        color: isSelected
            ? AppColors.textPrimary
            : (isToday ? AppColors.surfaceElevated : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isToday && !isSelected
                ? AppColors.focus.withValues(alpha: 0.22)
                : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: isSelected ? null : AppColors.glassFill,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  dayLabel.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.micro,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: smallColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                    color: numColor,
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 5,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var j = 0; j < math.min(releaseCount, 3); j++) ...[
                        if (j > 0) const SizedBox(width: 3),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
