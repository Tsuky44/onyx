import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../providers/calendar_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/empty_state.dart';
import '../../../widgets/global/onyx_panel_surface.dart';
import '../calendar_entry_launch.dart';
import 'calendar_desktop_header.dart';
import 'calendar_month_cell.dart';
import 'calendar_month_popover.dart';
import 'calendar_shared.dart';
import 'followed_shows_sheet.dart';

/// Vue Mois (Proposition A / C) : grille mensuelle pleine largeur où chaque
/// journée affiche directement les titres prévus sous forme de lignes épurées,
/// et où le survol à la souris (ou un toucher) ouvre la bulle de détail.
class CalendarMonthView extends StatefulWidget {
  const CalendarMonthView({
    super.key,
    required this.topInset,
  });

  final double topInset;

  @override
  State<CalendarMonthView> createState() => _CalendarMonthViewState();
}

class _CalendarMonthViewState extends State<CalendarMonthView>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _portal = OverlayPortalController();
  final Object _popoverTapGroup = Object();
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: AppMotion.standard,
  );

  DateTime? _hoveredDay;
  DateTime? _activeDay;
  BuildContext? _activeCellContext;
  bool _hoveringPopover = false;
  bool _pinnedByTap = false;
  Timer? _openTimer;
  Timer? _closeTimer;

  @override
  void dispose() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _reveal.dispose();
    super.dispose();
  }

  List<DateTime> _monthDays(DateTime month) {
    final first = DateTime(month.year, month.month, 1);
    final leading = first.weekday - 1;
    final start = first.subtract(Duration(days: leading));
    final last = DateTime(month.year, month.month + 1, 0);
    final total = leading + last.day;
    final rows = total <= 35 ? 35 : 42;
    return [
      for (var i = 0; i < rows; i++) start.add(Duration(days: i)),
    ];
  }

  void _showPopoverForDay({
    required DateTime day,
    required BuildContext anchorContext,
    required bool pinnedByTap,
  }) {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    final wasShowing = _portal.isShowing;
    if (!mounted) return;
    setState(() {
      _activeDay = day;
      _activeCellContext = anchorContext;
      _pinnedByTap = pinnedByTap;
    });
    if (!wasShowing) {
      _portal.show();
      _reveal.duration = AppMotion.fade(context, AppMotion.standard);
      _reveal.forward(from: 0);
    } else {
      _reveal.value = 1;
    }
  }

  void _hidePopover() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    if (_portal.isShowing) {
      _portal.hide();
    }
    if (!mounted) return;
    if (_activeDay != null ||
        _activeCellContext != null ||
        _pinnedByTap ||
        _hoveringPopover) {
      setState(() {
        _activeDay = null;
        _activeCellContext = null;
        _pinnedByTap = false;
        _hoveringPopover = false;
      });
    }
  }

  void _scheduleClose() {
    _closeTimer?.cancel();
    _closeTimer = Timer(AppMotion.micro, () {
      if (!mounted) return;
      if (!_pinnedByTap && !_hoveringPopover && _hoveredDay != _activeDay) {
        _hidePopover();
      }
    });
  }

  void _onCellEnter(
    DateTime day,
    BuildContext anchorContext,
    List<CalendarEntry> entries,
  ) {
    _hoveredDay = day;
    _closeTimer?.cancel();
    if (entries.isEmpty) {
      _openTimer?.cancel();
      if (_portal.isShowing && !_pinnedByTap) {
        _scheduleClose();
      }
      return;
    }
    if (_activeDay == day && _portal.isShowing) {
      _activeCellContext = anchorContext;
      return;
    }
    _openTimer?.cancel();
    _openTimer = Timer(AppMotion.track, () {
      if (!mounted || _hoveredDay != day) return;
      _showPopoverForDay(
        day: day,
        anchorContext: anchorContext,
        pinnedByTap: false,
      );
    });
  }

  void _onCellExit(DateTime day) {
    if (_hoveredDay == day) {
      _hoveredDay = null;
    }
    _openTimer?.cancel();
    if (_portal.isShowing && !_pinnedByTap && !_hoveringPopover) {
      _scheduleClose();
    }
  }

  void _onTapCell(
    DateTime day,
    BuildContext anchorContext,
    List<CalendarEntry> entries,
    CalendarProvider calendar,
  ) {
    calendar.selectDate(day);
    if (entries.isEmpty) {
      _hidePopover();
      return;
    }
    final alreadyHoveredOpen =
        _portal.isShowing && _activeDay == day && !_pinnedByTap;
    _showPopoverForDay(
      day: day,
      anchorContext: anchorContext,
      pinnedByTap: !alreadyHoveredOpen,
    );
  }

  Widget _buildPopoverOverlay(
    BuildContext overlayContext,
    CalendarProvider calendar,
  ) {
    final day = _activeDay;
    final cellContext = _activeCellContext;
    final entries =
        day != null ? calendar.filteredEntriesOn(day) : const <CalendarEntry>[];
    if (day == null ||
        entries.isEmpty ||
        cellContext == null ||
        !cellContext.mounted) {
      return const SizedBox.shrink();
    }
    final cellBox = cellContext.findRenderObject() as RenderBox?;
    final overlayBox =
        Overlay.of(overlayContext).context.findRenderObject() as RenderBox?;
    if (cellBox == null ||
        !cellBox.attached ||
        !cellBox.hasSize ||
        overlayBox == null ||
        !overlayBox.hasSize) {
      return const SizedBox.shrink();
    }
    final anchor = Rect.fromPoints(
      cellBox.localToGlobal(Offset.zero, ancestor: overlayBox),
      cellBox.localToGlobal(
        cellBox.size.bottomRight(Offset.zero),
        ancestor: overlayBox,
      ),
    );
    final desiredHeight = monthDayPopoverHeight(entries);
    final placement = OnyxMenuPlacement.resolve(
      anchor: anchor,
      screen: overlayBox.size,
      padding: MediaQuery.paddingOf(overlayContext),
      panelHeight: desiredHeight,
    );

    return CustomSingleChildLayout(
      delegate: OnyxPanelPlacementLayout(placement),
      child: TapRegion(
        groupId: _popoverTapGroup,
        onTapOutside: _pinnedByTap ? (_) => _hidePopover() : null,
        child: MouseRegion(
          onEnter: (_) {
            _hoveringPopover = true;
            _closeTimer?.cancel();
            _openTimer?.cancel();
          },
          onExit: (_) {
            _hoveringPopover = false;
            if (!_pinnedByTap && _hoveredDay != _activeDay) {
              _scheduleClose();
            }
          },
          child: OnyxPanelReveal(
            animation: _reveal,
            alignment: placement.growFrom,
            child: MonthDayPopoverPanel(
              day: day,
              today: calendar.today,
              entries: entries,
              onClose: _hidePopover,
              onTapEntry: (entry) {
                _hidePopover();
                if (mounted) {
                  notifyCalendarEntryTap(context, entry);
                }
              },
              onPlayEntry: (entry) {
                _hidePopover();
                if (mounted) {
                  playCalendarEntry(context, entry);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<CalendarProvider>();
    final month = calendar.focusedMonth;
    final today = calendar.today;
    final selected = calendar.selectedDate;
    final days = _monthDays(month);
    final pad = AppLayout.pagePadding(context);

    final monthEntries = calendar.filteredDesktopEntries
        .where((e) => e.date.year == month.year && e.date.month == month.month)
        .length;

    final header = CalendarDesktopHeader(
      title: tr('{0} {1}', [
        CalendarFormat.monthFull(month.month),
        month.year,
      ]),
      subtitle: trPlural(
        monthEntries,
        '{0} sortie ce mois-ci',
        '{0} sorties ce mois-ci',
      ),
      mode: calendar.desktopMode,
      onModeChanged: (mode) {
        _hidePopover();
        calendar.setDesktopMode(mode);
      },
      filter: calendar.desktopFilter,
      onFilterChanged: (filter) {
        _hidePopover();
        calendar.setDesktopFilter(filter);
      },
      onManageFollowed: () {
        _hidePopover();
        showFollowedShowsManager(context);
      },
      showMonthNav: true,
      onPrevMonth: () {
        _hidePopover();
        calendar.shiftMonth(-1);
      },
      onToday: () {
        _hidePopover();
        calendar.goToToday();
      },
      onNextMonth: () {
        _hidePopover();
        calendar.shiftMonth(1);
      },
    );

    if (!calendar.hasLoaded && calendar.isLoading && calendar.entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, widget.topInset + 16, pad, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const Expanded(child: LoadingView()),
          ],
        ),
      );
    }

    if (calendar.errorMessage != null && calendar.entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, widget.topInset + 16, pad, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              child: ErrorStateView(
                message: calendar.errorMessage!,
                onRetry: calendar.load,
              ),
            ),
          ],
        ),
      );
    }

    final rows = days.length ~/ 7;
    const gridGap = 6.0;

    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (overlayContext) =>
          _buildPopoverOverlay(overlayContext, calendar),
      child: Padding(
        padding: EdgeInsets.fromLTRB(pad, widget.topInset + 16, pad, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 16),
            Row(
              children: [
                for (final label in [
                  tr('Lun'),
                  tr('Mar'),
                  tr('Mer'),
                  tr('Jeu'),
                  tr('Ven'),
                  tr('Sam'),
                  tr('Dim'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 9, bottom: 6),
                      child: Text(
                        label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: AppType.caption,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: TapRegion(
                groupId: _popoverTapGroup,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final avail = constraints.maxHeight - gridGap * (rows - 1);
                    final fitHeight = avail / rows;
                    const minCellHeight = 92.0;
                    final cellHeight = math.max(minCellHeight, fitHeight);
                    final needsScroll = fitHeight < minCellHeight;

                    return GridView.builder(
                      scrollCacheExtent: AppLayout.imageCacheExtent(context),
                      physics: needsScroll
                          ? null
                          : const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      itemCount: days.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: gridGap,
                        crossAxisSpacing: gridGap,
                        mainAxisExtent: cellHeight,
                      ),
                      itemBuilder: (cellContext, index) {
                        final day = days[index];
                        final entries = calendar.filteredEntriesOn(day);
                        return Builder(
                          builder: (anchorContext) => MonthDayCell(
                            day: day,
                            isOutsideMonth:
                                day.month != month.month && day != today,
                            isToday: day == today,
                            isSelected: day == selected,
                            isPopoverOpen:
                                _portal.isShowing && _activeDay == day,
                            entries: entries,
                            onMouseEnter: () =>
                                _onCellEnter(day, anchorContext, entries),
                            onMouseExit: () => _onCellExit(day),
                            onTap: () => _onTapCell(
                              day,
                              anchorContext,
                              entries,
                              calendar,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
