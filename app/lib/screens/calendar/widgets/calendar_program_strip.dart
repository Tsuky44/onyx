import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'calendar_shared.dart';

/// Frise collante de 14 jours servant de sommaire et d'accès rapide dans la vue
/// Programme.
class ProgramStripHeaderDelegate extends SliverPersistentHeaderDelegate {
  const ProgramStripHeaderDelegate({
    required this.height,
    required this.horizontalPadding,
    required this.today,
    required this.countsByDay,
    required this.selectedDay,
    required this.onSelectDay,
  });

  final double height;
  final double horizontalPadding;
  final DateTime today;
  final Map<DateTime, int> countsByDay;
  final ValueNotifier<DateTime> selectedDay;
  final ValueChanged<DateTime> onSelectDay;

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
        child: ValueListenableBuilder<DateTime>(
          valueListenable: selectedDay,
          builder: (context, active, _) => Row(
            children: [
              for (var i = 0; i < 14; i++) ...[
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
                  child: _StripDayCell(
                    day: today.add(Duration(days: i)),
                    today: today,
                    isToday: i == 0,
                    isSelected: active == today.add(Duration(days: i)),
                    releaseCount:
                        countsByDay[today.add(Duration(days: i))] ?? 0,
                    onTap: () => onSelectDay(today.add(Duration(days: i))),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant ProgramStripHeaderDelegate oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.horizontalPadding != horizontalPadding ||
      oldDelegate.today != today ||
      oldDelegate.countsByDay != countsByDay;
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
    final dayLabel =
        isToday ? tr('auj.') : CalendarFormat.weekdayShort(day.weekday);
    final semantic = CalendarFormat.dayHeader(day, today);
    final smallColor = isSelected
        ? AppColors.background
        : (hasReleases || isToday
            ? AppColors.textSecondary
            : AppColors.textMuted);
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
