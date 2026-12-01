import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/calendar.dart';
import '../../../providers/calendar_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/empty_state.dart';
import '../../../widgets/global/pressable.dart';
import '../../../widgets/global/sliver_scroll_end.dart';
import '../calendar_entry_launch.dart';
import 'calendar_desktop_header.dart';
import 'calendar_program_spotlight.dart';
import 'calendar_program_strip.dart';
import 'calendar_shared.dart';
import 'followed_shows_sheet.dart';

/// Proposition A · Programme : vue bureau par défaut.
///
/// En-tête épuré avec filtres et bascule Programme / Mois, prochaine sortie
/// mise en avant dans un bandeau 16:9 avec compte à rebours géant, frise
/// collante de 14 jours synchronisée au défilement, puis sorties regroupées par
/// jour avec vignettes 16:9 (et plages vides repliées sur une seule ligne).
class CalendarProgramView extends StatefulWidget {
  const CalendarProgramView({
    super.key,
    required this.topInset,
  });

  final double topInset;

  @override
  State<CalendarProgramView> createState() => _CalendarProgramViewState();
}

class _CalendarProgramViewState extends State<CalendarProgramView> {
  static const double _stripExtent = 86;

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<DateTime> _selectedDay = ValueNotifier(DateTime(2000));

  /// Premier jour de la fenêtre de 14 jours que montre la frise.
  final ValueNotifier<DateTime> _windowStart = ValueNotifier(DateTime(2000));
  final Map<DateTime, GlobalKey> _dayKeys = {};
  final Map<DateTime, GlobalKey> _gapKeys = {};

  List<_ProgramRow> _rows = const [];
  DateTime _lastToday = DateTime(2000);
  int _lastOpenTabVersion = -1;
  bool _programmaticScroll = false;
  bool _stripSyncScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _selectedDay.dispose();
    _windowStart.dispose();
    super.dispose();
  }

  void _syncInitialDay(
    DateTime today,
    DateTime providerSelected,
    int openTabVersion,
  ) {
    final tabRequested = _lastOpenTabVersion != openTabVersion;
    if (_lastToday != today || tabRequested) {
      final wasMountedBefore = _lastOpenTabVersion >= 0;
      _lastToday = today;
      _lastOpenTabVersion = openTabVersion;
      final delta = providerSelected.difference(today).inDays;
      final next = delta >= 0 ? providerSelected : today;
      _selectedDay.value = next;
      _windowStart.value = programStripPageStart(next, today);
      if (tabRequested &&
          wasMountedBefore &&
          !providerSelected.isBefore(today)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_jumpToStripDay(providerSelected));
        });
      }
    }
  }

  void _onScroll() {
    if (_programmaticScroll || _stripSyncScheduled) return;
    // L'écouteur part dès que l'offset change, avant la mise en page : les
    // lignes y sont encore à leur place d'avant le pas de défilement, et la
    // frise surlignait le jour précédent. On lit donc après la frame.
    _stripSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _stripSyncScheduled = false;
      if (mounted) _syncStripToScroll();
    });
  }

  void _syncStripToScroll() {
    if (_programmaticScroll || !_scrollController.hasClients || _rows.isEmpty) {
      return;
    }
    if (_scrollController.offset <= 24) {
      _selectedDay.value = _lastToday;
      _windowStart.value = _lastToday;
      return;
    }
    final scrollBox = context.findRenderObject() as RenderBox?;
    if (scrollBox == null || !scrollBox.attached) return;
    // La boîte de l'état englobe la marge de la barre de la coquille
    // (`topInset`) : sans elle, la ligne tombait au-dessus de la frise et la
    // frise surlignait le dernier jour construit au lieu du jour en tête.
    final stickyLine = scrollBox.localToGlobal(Offset.zero).dy +
        widget.topInset +
        _stripExtent;

    DateTime? topVisibleDay;
    for (final row in _rows) {
      if (row is! _ProgramDayRow) continue;
      if (row.day.isBefore(_lastToday)) continue;
      final rowCtx = _dayKeys[row.day]?.currentContext;
      if (rowCtx == null) continue;
      final box = rowCtx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (bottom > stickyLine + 12) {
        // Premier jour encore visible sous la frise : c'est lui qu'elle
        // surligne, même si une ligne « rien de prévu » le précède.
        topVisibleDay = row.day;
        break;
      }
    }
    if (topVisibleDay != null) {
      _selectedDay.value = topVisibleDay;
      // Au-delà des 14 premiers jours, la frise suit : elle passe à la page
      // qui contient le jour en tête de liste.
      _windowStart.value = programStripPageStart(topVisibleDay, _lastToday);
    }
  }

  /// Flèches de la frise : elles feuillettent seulement la frise, 14 jours
  /// plus loin ou plus tôt. La liste ne bouge pas et le jour surligné reste
  /// celui en tête de liste : c'est le clic sur un jour qui y emmène. Le
  /// défilement, lui, ramène la frise sur la page du jour en tête.
  void _shiftWindow(int direction) {
    final start = _windowStart.value;
    var next = DateTime(
      start.year,
      start.month,
      start.day + direction * kProgramStripDays,
    );
    if (next.isBefore(_lastToday)) next = _lastToday;
    _windowStart.value = next;
  }

  Future<void> _jumpToStripDay(DateTime day) async {
    _selectedDay.value = day;
    _windowStart.value = programStripPageStart(day, _lastToday);
    if (_rows.isEmpty || !_scrollController.hasClients) return;

    // On cherche la journée si elle a des sorties, sinon le bloc vide qui la
    // contient, sinon la prochaine journée annoncée.
    GlobalKey? targetKey;
    var targetIndex = -1;
    for (var i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      if (row is _ProgramDayRow && row.day == day) {
        targetKey = _dayKeys.putIfAbsent(row.day, () => GlobalKey());
        targetIndex = i;
        break;
      }
      if (row is _ProgramGapRow &&
          !day.isBefore(row.start) &&
          !day.isAfter(row.end)) {
        targetKey = _gapKeys.putIfAbsent(row.start, () => GlobalKey());
        targetIndex = i;
        break;
      }
    }
    if (targetKey == null) {
      for (var i = 0; i < _rows.length; i++) {
        final row = _rows[i];
        if (row is _ProgramDayRow && !row.day.isBefore(day)) {
          targetKey = _dayKeys.putIfAbsent(row.day, () => GlobalKey());
          targetIndex = i;
          break;
        }
      }
    }
    if (targetKey == null || targetIndex < 0) return;

    final ctx = targetKey.currentContext;
    if (ctx != null) {
      await _animateReveal(ctx);
      return;
    }

    // Hors du cache de construction : on avance par bonds d'un écran vers la
    // ligne jusqu'à ce qu'elle soit construite, puis on recale exactement.
    // Une estimation par hauteur moyenne tombait court dès que les jours
    // portaient plusieurs cartes, et la liste restait des semaines avant le
    // jour demandé. Ces sauts sont les nôtres : sans le drapeau, la frise se
    // recalait sur le jour traversé et revenait à la fenêtre d'avant.
    _programmaticScroll = true;
    try {
      for (var step = 0;
          step < 40 && targetKey.currentContext == null;
          step++) {
        final position = _scrollController.position;
        final direction = _builtIndexDirection(targetIndex);
        if (direction == 0) break;
        final next =
            (position.pixels + direction * position.viewportDimension * 0.9)
                .clamp(0.0, position.maxScrollExtent);
        if (next == position.pixels) break;
        _scrollController.jumpTo(next);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }
    } finally {
      _programmaticScroll = false;
    }
    final resolvedCtx = targetKey.currentContext;
    if (resolvedCtx != null && resolvedCtx.mounted) {
      await _animateReveal(resolvedCtx);
    }
  }

  /// +1 si la ligne [targetIndex] est plus bas que les lignes construites,
  /// -1 si elle est plus haut, 0 si on ne sait pas.
  int _builtIndexDirection(int targetIndex) {
    for (var i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      final key = switch (row) {
        _ProgramDayRow() => _dayKeys[row.day],
        _ProgramGapRow() => _gapKeys[row.start],
      };
      if (key?.currentContext != null) {
        return targetIndex > i ? 1 : -1;
      }
    }
    return 0;
  }

  Future<void> _animateReveal(BuildContext targetContext) async {
    final ro = targetContext.findRenderObject();
    if (ro == null || !ro.attached) return;
    final viewport = RenderAbstractViewport.of(ro);
    final reveal = viewport.getOffsetToReveal(ro, 0.0).offset - _stripExtent;
    final clamped = reveal.clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _programmaticScroll = true;
    try {
      await _scrollController.animateTo(
        clamped,
        duration: AppMotion.move(context, AppMotion.emphasis),
        curve: AppMotion.curve,
      );
    } finally {
      _programmaticScroll = false;
    }
  }

  static CalendarEntry? _pickSpotlight(List<CalendarEntry> upcoming) {
    if (upcoming.isEmpty) return null;
    for (final entry in upcoming) {
      if (!entry.ready) return entry;
    }
    return upcoming.first;
  }

  static List<_ProgramRow> _buildRows(
    List<CalendarEntry> upcoming,
    DateTime today,
  ) {
    if (upcoming.isEmpty) return const [];
    final byDay = <DateTime, List<CalendarEntry>>{};
    for (final entry in upcoming) {
      byDay.putIfAbsent(entry.date, () => []).add(entry);
    }
    final releaseDays = byDay.keys.toList()..sort();
    final rows = <_ProgramRow>[];
    var cursor = today;
    for (final day in releaseDays) {
      if (day.isAfter(cursor)) {
        rows.add(_ProgramGapRow(
          start: cursor,
          end: day.subtract(const Duration(days: 1)),
        ));
      }
      rows.add(_ProgramDayRow(day: day, entries: byDay[day]!));
      cursor = day.add(const Duration(days: 1));
    }
    return rows;
  }

  static String _headerSubtitle(
    List<CalendarEntry> upcoming,
    int followedCount,
  ) {
    final parts = <String>[];
    if (upcoming.isNotEmpty) {
      final last = upcoming.last.date;
      final lastLabel = tr('{0} {1}', [
        last.day,
        CalendarFormat.monthShort(last.month),
      ]);
      parts.add(trPlural(
        upcoming.length,
        '{0} sortie d’ici le {1}',
        '{0} sorties d’ici le {1}',
        [lastLabel],
      ));
    }
    if (followedCount > 0) {
      parts.add(trPlural(
        followedCount,
        '{0} série suivie',
        '{0} séries suivies',
      ));
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final calendar = context.watch<CalendarProvider>();
    final today = calendar.today;
    _syncInitialDay(today, calendar.selectedDate, calendar.openTabVersion);

    final filtered = calendar.filteredDesktopEntries;
    final upcoming =
        filtered.where((e) => !e.date.isBefore(today)).toList(growable: false);
    final hero = _pickSpotlight(upcoming);
    final rows = _buildRows(upcoming, today);
    _rows = rows;

    final pad = AppLayout.pagePadding(context);
    final header = Padding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: CalendarDesktopHeader(
        title: tr('À venir'),
        subtitle: _headerSubtitle(upcoming, calendar.followedShows.length),
        mode: calendar.desktopMode,
        onModeChanged: calendar.setDesktopMode,
        filter: calendar.desktopFilter,
        onFilterChanged: calendar.setDesktopFilter,
        onManageFollowed: () => showFollowedShowsManager(context),
      ),
    );

    if (!calendar.hasLoaded && calendar.isLoading && calendar.entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset + 16),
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
        padding: EdgeInsets.only(top: widget.topInset + 16),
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

    final countsByDay = <DateTime, int>{};
    for (final entry in upcoming) {
      countsByDay[entry.date] = (countsByDay[entry.date] ?? 0) + 1;
    }

    return Padding(
      padding: EdgeInsets.only(top: widget.topInset),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: CustomScrollView(
          controller: _scrollController,
          scrollCacheExtent: AppLayout.imageCacheExtent(context),
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
            SliverToBoxAdapter(child: header),
            const SliverToBoxAdapter(child: SizedBox(height: 18)),
            if (hero != null) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: ProgramSpotlight(entry: hero, today: today),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 14)),
            ],
            SliverPersistentHeader(
              pinned: true,
              delegate: ProgramStripHeaderDelegate(
                height: _stripExtent,
                horizontalPadding: pad,
                today: today,
                lastDay: upcoming.isEmpty ? today : upcoming.last.date,
                countsByDay: countsByDay,
                selectedDay: _selectedDay,
                windowStart: _windowStart,
                onSelectDay: (d) => unawaited(_jumpToStripDay(d)),
                onShiftWindow: _shiftWindow,
              ),
            ),
            if (rows.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: EmptyStateView(
                    icon: AppIcons.calendar,
                    title: calendar.entries.isEmpty
                        ? tr('Rien de prévu pour l’instant')
                        : tr('Rien de prévu avec ce filtre.'),
                    message: calendar.entries.isEmpty
                        ? tr(
                            'Suivez une série depuis sa fiche pour voir ses prochains épisodes ici.',
                          )
                        : '',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    return switch (row) {
                      _ProgramGapRow() => _ProgramGapTile(
                          key: _gapKeys.putIfAbsent(
                            row.start,
                            () => GlobalKey(),
                          ),
                          start: row.start,
                          end: row.end,
                          today: today,
                        ),
                      _ProgramDayRow() => _ProgramDaySection(
                          key: _dayKeys.putIfAbsent(
                            row.day,
                            () => GlobalKey(),
                          ),
                          day: row.day,
                          today: today,
                          entries: row.entries,
                        ),
                    };
                  },
                ),
              ),
            const SliverScrollEnd(),
          ],
        ),
      ),
    );
  }
}

sealed class _ProgramRow {
  const _ProgramRow();
}

final class _ProgramDayRow extends _ProgramRow {
  const _ProgramDayRow({required this.day, required this.entries});

  final DateTime day;
  final List<CalendarEntry> entries;
}

final class _ProgramGapRow extends _ProgramRow {
  const _ProgramGapRow({required this.start, required this.end});

  final DateTime start;
  final DateTime end;
}

class _ProgramGapTile extends StatelessWidget {
  const _ProgramGapTile({
    super.key,
    required this.start,
    required this.end,
    required this.today,
  });

  final DateTime start;
  final DateTime end;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    final leftWidth = compact ? 124.0 : 150.0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
        ),
      ),
      child: Row(
        children: [
          SizedBox(width: leftWidth),
          const SizedBox(width: 20),
          Expanded(
            child: Text(
              CalendarFormat.gapLabel(start, end, today),
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgramDaySection extends StatelessWidget {
  const _ProgramDaySection({
    super.key,
    required this.day,
    required this.today,
    required this.entries,
  });

  final DateTime day;
  final DateTime today;
  final List<CalendarEntry> entries;

  @override
  Widget build(BuildContext context) {
    final delta = day.difference(today).inDays;
    final isToday = delta == 0;
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    final leftWidth = compact ? 124.0 : 150.0;
    final smallLabel = delta <= 1
        ? CalendarFormat.relativeInDays(day, today)
        : CalendarFormat.weekdayFull(day.weekday);
    final countText = trPlural(
      entries.length,
      '{0} sortie',
      '{0} sorties',
    );
    final countMeta = delta > 1
        ? '$countText · ${CalendarFormat.relativeInDays(day, today)}'
        : countText;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: leftWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  smallLabel.toUpperCase(),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color:
                        isToday ? AppColors.accentMuted : AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('{0} {1}', [
                    day.day,
                    CalendarFormat.monthShort(day.month),
                  ]),
                  style: const TextStyle(
                    fontSize: AppType.title3,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  countMeta,
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = 18.0;
                final cols = ((constraints.maxWidth + gap) / (240.0 + gap))
                    .floor()
                    .clamp(2, 4);
                final cardWidth =
                    (constraints.maxWidth - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: 20,
                  children: [
                    for (final entry in entries)
                      SizedBox(
                        width: cardWidth,
                        child: _ProgramEntryCard(entry: entry),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgramEntryCard extends StatefulWidget {
  const _ProgramEntryCard({required this.entry});

  final CalendarEntry entry;

  @override
  State<_ProgramEntryCard> createState() => _ProgramEntryCardState();
}

class _ProgramEntryCardState extends State<_ProgramEntryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return Semantics(
      button: true,
      label: '${entry.title}, ${entry.programSubtitle}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Pressable(
          onTap: () => notifyCalendarEntryTap(context, entry),
          builder: (context, pressed) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PressScale(
                pressed: pressed,
                child: AnimatedContainer(
                  duration: AppMotion.fade(context, AppMotion.micro),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _hovered
                          ? AppColors.focus.withValues(alpha: 0.24)
                          : Colors.transparent,
                    ),
                  ),
                  child: CalendarPoster(
                    title: entry.title,
                    hue: entry.hue,
                    posterUrl: entry.landscapeImageUrl,
                    fallbackPosterUrl: entry.posterUrl,
                    tmdbTargetSize: 'w780',
                    aspectRatio: 16 / 9,
                    borderRadius: 11,
                    badgeLabel: entry.badgeLabel,
                    showPlayBadge: entry.ready,
                    onPlayTap: entry.ready
                        ? () => playCalendarEntry(context, entry)
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (entry.timeLabel != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      entry.timeLabel!,
                      style: const TextStyle(
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                entry.programSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
              CalendarSourcePill(
                source: entry.source,
                ready: entry.ready,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
