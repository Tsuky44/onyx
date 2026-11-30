import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import 'calendar_shared.dart';

/// En-tête commun aux vues bureau « Programme » et « Mois » (Proposition A) :
/// titre + compteur à gauche, capsule de navigation optionnelle, bascule de vue,
/// filtres rapides et gestion des séries suivies à droite.
class CalendarDesktopHeader extends StatelessWidget {
  const CalendarDesktopHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.mode,
    required this.onModeChanged,
    required this.filter,
    required this.onFilterChanged,
    required this.onManageFollowed,
    this.showMonthNav = false,
    this.onPrevMonth,
    this.onNextMonth,
    this.onToday,
  });

  final String title;
  final String subtitle;
  final CalendarViewMode mode;
  final ValueChanged<CalendarViewMode> onModeChanged;
  final CalendarDesktopFilter filter;
  final ValueChanged<CalendarDesktopFilter> onFilterChanged;
  final VoidCallback onManageFollowed;
  final bool showMonthNav;
  final VoidCallback? onPrevMonth;
  final VoidCallback? onNextMonth;
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: AppType.display,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            height: 1.05,
            color: AppColors.textPrimary,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );

    final tools = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showMonthNav)
          _MonthNavCapsule(
            onPrev: onPrevMonth,
            onToday: onToday,
            onNext: onNextMonth,
          ),
        _ViewModeSegment(mode: mode, onChanged: onModeChanged),
        const _HeaderDivider(),
        for (final (value, label) in [
          (CalendarDesktopFilter.all, tr('Tout')),
          (CalendarDesktopFilter.shows, tr('Séries')),
          (CalendarDesktopFilter.movies, tr('Films')),
          (CalendarDesktopFilter.requested, tr('Demandés')),
        ])
          CalendarChip(
            label: label,
            selected: filter == value,
            onTap: () => onFilterChanged(value),
          ),
        const _HeaderDivider(),
        CalendarRoundIconButton(
          icon: AppIcons.filters,
          tooltip: tr('Gérer les séries suivies'),
          onPressed: onManageFollowed,
          size: 32,
          iconSize: 16,
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final singleRowMin = showMonthNav ? 1040.0 : 880.0;
        if (constraints.maxWidth >= singleRowMin) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: heading),
              const SizedBox(width: 16),
              tools,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading,
            const SizedBox(height: 14),
            tools,
          ],
        );
      },
    );
  }
}

class _HeaderDivider extends StatelessWidget {
  const _HeaderDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: AppColors.border,
    );
  }
}

class _ViewModeSegment extends StatelessWidget {
  const _ViewModeSegment({required this.mode, required this.onChanged});

  final CalendarViewMode mode;
  final ValueChanged<CalendarViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegmentPillTab(
            label: tr('Programme'),
            selected: mode == CalendarViewMode.program,
            onTap: () => onChanged(CalendarViewMode.program),
          ),
          _SegmentPillTab(
            label: tr('Mois'),
            selected: mode == CalendarViewMode.month,
            onTap: () => onChanged(CalendarViewMode.month),
          ),
        ],
      ),
    );
  }
}

class _SegmentPillTab extends StatelessWidget {
  const _SegmentPillTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppMotion.fade(context, AppMotion.micro),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? AppColors.textPrimary : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w700,
                color:
                    selected ? AppColors.background : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthNavCapsule extends StatelessWidget {
  const _MonthNavCapsule({
    this.onPrev,
    this.onToday,
    this.onNext,
  });

  final VoidCallback? onPrev;
  final VoidCallback? onToday;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CapsuleIconButton(
            icon: AppIcons.back,
            tooltip: tr('Mois précédent'),
            onPressed: onPrev,
          ),
          Semantics(
            button: true,
            label: tr('Aujourd’hui'),
            child: InkWell(
              onTap: onToday,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text(
                  tr('Aujourd’hui'),
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          _CapsuleIconButton(
            icon: AppIcons.chevronRight,
            tooltip: tr('Mois suivant'),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

class _CapsuleIconButton extends StatelessWidget {
  const _CapsuleIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 14, color: AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}
