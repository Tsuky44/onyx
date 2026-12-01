import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../providers/calendar_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/empty_state.dart';
import 'calendar_desktop_header.dart';
import 'calendar_month_cell.dart';
import 'calendar_month_day_panel.dart';
import 'calendar_month_navigation.dart';
import 'calendar_shared.dart';
import 'followed_shows_sheet.dart';

/// Vue Mois (piste D des maquettes) : la grille du mois à gauche et, à
/// droite, le panneau du jour sélectionné. La souris qui s'arrête sur une
/// case du mois le remplit, comme un clic ; il n'y a plus de bulle.
///
/// Sous [_sidePanelMinWidth], le panneau passe sous la grille et la page
/// entière défile.
class CalendarMonthView extends StatelessWidget {
  const CalendarMonthView({
    super.key,
    required this.topInset,
  });

  final double topInset;

  /// Largeur utile à partir de laquelle grille et panneau tiennent côte à
  /// côte : en dessous, la grille tombait à des cases de 60 px.
  static const double _sidePanelMinWidth = 980;
  static const double _panelWidth = 380;
  static const double _gridGap = 6;
  /// Plancher des cases à côté du panneau : assez bas pour qu'un mois de six
  /// semaines tienne sans défiler en 1280 × 800 (les affiches s'y effacent,
  /// le titre reste). Une dernière rangée coupée sous le bord faisait croire
  /// à un mois de cinq semaines.
  static const double _minCellHeight = 80;

  /// Hauteur des cases quand le panneau passe dessous : la page défile de
  /// toute façon, autant laisser de la place aux affiches.
  static const double _narrowCellHeight = 110;

  static List<DateTime> _monthDays(DateTime month) {
    final first = DateTime(month.year, month.month, 1);
    final leading = first.weekday - 1;
    final start = first.subtract(Duration(days: leading));
    final last = DateTime(month.year, month.month + 1, 0);
    final total = leading + last.day;
    final rows = total <= 35 ? 35 : 42;
    return [
      for (var i = 0; i < rows; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<CalendarProvider>();
    final month = calendar.focusedMonth;
    final today = calendar.today;
    final pad = AppLayout.pagePadding(context);

    final monthEntries = calendar.filteredDesktopEntries
        .where((e) => e.date.year == month.year && e.date.month == month.month)
        .toList(growable: false);
    final readyCount = monthEntries.where((e) => e.ready).length;
    final count = trPlural(
      monthEntries.length,
      '{0} sortie ce mois-ci',
      '{0} sorties ce mois-ci',
    );

    final header = CalendarDesktopHeader(
      title: tr('{0} {1}', [
        CalendarFormat.monthFull(month.month),
        month.year,
      ]),
      subtitle: readyCount == 0
          ? count
          : tr('{0} · {1}', [
              count,
              trPlural(readyCount, '{0} déjà disponible', '{0} déjà disponibles'),
            ]),
      mode: calendar.desktopMode,
      onModeChanged: calendar.setDesktopMode,
      filter: calendar.desktopFilter,
      onFilterChanged: calendar.setDesktopFilter,
      onManageFollowed: () => showFollowedShowsManager(context),
      showMonthNav: true,
      onPrevMonth: () =>
          calendar.selectDate(monthJumpTarget(month, -1, today)),
      onToday: calendar.goToToday,
      onNextMonth: () =>
          calendar.selectDate(monthJumpTarget(month, 1, today)),
    );

    final Widget body;
    if (!calendar.hasLoaded && calendar.isLoading && calendar.entries.isEmpty) {
      body = const LoadingView();
    } else if (calendar.errorMessage != null && calendar.entries.isEmpty) {
      body = ErrorStateView(
        message: calendar.errorMessage!,
        onRetry: calendar.load,
      );
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) => _buildMonth(
          context,
          calendar,
          wide: constraints.maxWidth >= _sidePanelMinWidth,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(pad, topInset + 16, pad, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 16),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildMonth(
    BuildContext context,
    CalendarProvider calendar, {
    required bool wide,
  }) {
    final month = calendar.focusedMonth;
    final today = calendar.today;
    final selected = calendar.selectedDate;
    final all = calendar.filteredDesktopEntries;
    final days = _monthDays(month);
    final rows = days.length ~/ 7;

    final panel = MonthDayPanel(
      key: ValueKey(selected),
      day: selected,
      today: today,
      entries: calendar.filteredEntriesOn(selected),
      upcoming: upcomingGroupsAfter(all, selected),
      previousDay: adjacentReleaseDay(all, selected, forward: false),
      nextDay: adjacentReleaseDay(all, selected, forward: true),
      onSelectDay: calendar.selectDate,
      expand: wide,
    );

    Widget cellFor(DateTime day) => MonthDayCell(
          day: day,
          isOutsideMonth: day.month != month.month && day != today,
          isToday: day == today,
          isSelected: day == selected,
          entries: calendar.filteredEntriesOn(day),
          onTap: () => calendar.selectDate(day),
          // Un jour du mois voisin change de mois : au survol, la grille se
          // redessinait sous la souris, qui sélectionnait alors un autre jour.
          // Il se choisit au clic.
          onHoverSelect: day.month == month.month
              ? () => calendar.selectDate(day)
              : null,
        );

    Widget grid({required bool scrollable, required double cellHeight}) {
      return GridView.builder(
        scrollCacheExtent: AppLayout.imageCacheExtent(context),
        physics: scrollable ? null : const NeverScrollableScrollPhysics(),
        shrinkWrap: !scrollable,
        padding: EdgeInsets.zero,
        itemCount: days.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisSpacing: _gridGap,
          crossAxisSpacing: _gridGap,
          mainAxisExtent: cellHeight,
        ),
        itemBuilder: (context, index) => cellFor(days[index]),
      );
    }

    if (!wide) {
      // Fenêtre étroite : la grille garde des cases lisibles et le panneau
      // se pose dessous, dans une page qui défile.
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _weekdayRow(today, month),
            grid(scrollable: false, cellHeight: _narrowCellHeight),
            const SizedBox(height: 16),
            // Sur toute la largeur, l'image 16:9 du panneau dépassait 400 px
            // de haut et repoussait le reste hors de l'écran.
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: panel,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _weekdayRow(today, month),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final avail =
                        constraints.maxHeight - _gridGap * (rows - 1);
                    final fit = avail / rows;
                    return grid(
                      scrollable: fit < _minCellHeight,
                      cellHeight: math.max(_minCellHeight, fit),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),
        SizedBox(width: _panelWidth, child: panel),
      ],
    );
  }

  /// En-tête des jours de la semaine ; la colonne d'aujourd'hui passe en
  /// accent pour se repérer dans la grille.
  Widget _weekdayRow(DateTime today, DateTime month) {
    final showsToday =
        today.year == month.year && today.month == month.month;
    final labels = [
      tr('Lun'),
      tr('Mar'),
      tr('Mer'),
      tr('Jeu'),
      tr('Ven'),
      tr('Sam'),
      tr('Dim'),
    ];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: 9,
                bottom: 8,
                right: i < labels.length - 1 ? _gridGap : 0,
              ),
              child: Text(
                labels[i].toUpperCase(),
                style: TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: showsToday && i == today.weekday - 1
                      ? AppColors.accentMuted
                      : AppColors.textMuted,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
