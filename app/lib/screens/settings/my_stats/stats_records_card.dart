import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../widgets/my_stats/my_stats_insights.dart';
import '../widgets/settings_ui.dart'
    show SettingsEmptyNote, formatDay, formatShortDate, formatWatchTime;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_highlights.dart';
import 'stats_names.dart';
import 'stats_parts.dart';

class StatsRecordsCard extends StatelessWidget {
  const StatsRecordsCard({
    super.key,
    required this.controller,
    required this.onShowAll,
    required this.rowHeight,
    required this.scrolls,
  });

  final MyStatsController controller;
  final VoidCallback onShowAll;
  final double rowHeight;
  final bool scrolls;

  @override
  Widget build(BuildContext context) => StatsCard(
        title: tr('Mes records'),
        child: StatsRecords(
          controller: controller,
          onShowAll: onShowAll,
          rowHeight: rowHeight,
          scrolls: scrolls,
        ),
      );
}

typedef _Record = ({
  IconData icon,
  String label,
  String value,
  String detail,
  StatsFilter? element,
  VoidCallback onTap,
});

/// Les records de la sélection. En choisir un filtre la page sur ce dont il est
/// fait.
class StatsRecords extends StatelessWidget {
  const StatsRecords({
    super.key,
    required this.controller,
    required this.onShowAll,
    required this.rowHeight,
    required this.scrolls,
  });

  final MyStatsController controller;

  /// Ouvre la période « Depuis le début ».
  final VoidCallback onShowAll;
  final double rowHeight;
  final bool scrolls;

  /// Sous cette largeur, un record ne se lit plus en entier : on garde moins de
  /// colonnes.
  static const double _columnWidth = 220;

  List<_Record> _records() {
    final deck = controller.deck, best = controller.highlights;
    final life = controller.personal.lifetime;
    _Record pinned(IconData icon, String label, String value, String detail,
            StatsFilter element) =>
        (
          icon: icon,
          label: label,
          value: value,
          detail: detail,
          element: element,
          onTap: () => controller.pin(element),
        );
    return [
      if (best.recordDay case final record?)
        pinned(
          Icons.emoji_events_rounded,
          tr('Jour record'),
          formatWatchTime(record.seconds),
          formatDay(deck.dateOf(record.day)),
          StatsFilter({
            StatsAxis.day: [record.day],
          }),
        ),
      if (best.longest case final play?)
        pinned(
          Icons.timer_rounded,
          tr('Plus longue séance'),
          formatWatchTime(play.seconds),
          deck.titles[play.title].title,
          StatsFilter({
            StatsAxis.title: [play.title],
            StatsAxis.day: [play.day],
          }),
        ),
      if (best.marathon case final run?)
        pinned(
          Icons.local_fire_department_rounded,
          tr('Plus gros marathon'),
          trPlural(run.episodes, '{0} épisode', '{0} épisodes'),
          tr('{0}, {1}', [
            deck.titles[run.title].title,
            formatShortDate(deck.dateOf(run.day)),
          ]),
          StatsFilter({
            StatsAxis.title: [run.title],
            StatsAxis.day: [run.day],
          }),
        ),
      if (best.favorite case final slot?)
        pinned(
          Icons.event_repeat_rounded,
          tr('Créneau préféré'),
          tr('{0}, {1}', [weekdayName(slot.weekday), dayPartName(slot.part)]),
          formatWatchTime(slot.seconds),
          StatsFilter({
            StatsAxis.weekday: [slot.weekday],
            StatsAxis.hour: hoursOf(slot.part),
          }),
        ),
      if (best.seconds > 0)
        pinned(
          Icons.bedtime_rounded,
          tr('Après minuit'),
          formatShare(best.lateSeconds, best.seconds),
          formatWatchTime(best.lateSeconds),
          StatsFilter({StatsAxis.hour: hoursOf(DayPart.night)}),
        ),
      if (life.plays > 0)
        (
          icon: Icons.all_inclusive_rounded,
          label: tr('Depuis mon arrivée'),
          value: formatWatchTime(life.watchedSeconds),
          detail: trPlural(life.plays, '{0} lecture', '{0} lectures'),
          element: null,
          onTap: onShowAll,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final records = _records();
    if (records.isEmpty) {
      return Center(
          child: SettingsEmptyNote(tr('Aucune lecture sur cette période.')));
    }
    return LayoutBuilder(
      builder: (context, constraints) => StatsRows(
        columns: (constraints.maxWidth / _columnWidth).floor().clamp(1, 3),
        columnGap: 12,
        minHeight: math.max(rowHeight, 42),
        scrolls: scrolls,
        children: [for (final record in records) _row(record)],
      ),
    );
  }

  Widget _row(_Record record) {
    final element = record.element;
    final picked = element != null &&
        controller.pins.isNotEmpty &&
        controller.pins.pin(element) == controller.pins.without(element.axes);
    return StatsTarget(
      key: ValueKey(record.icon),
      controller: controller,
      element: element,
      own: [...?element?.axes],
      name: record.label,
      label: tr('{0} : {1}, {2}', [record.label, record.value, record.detail]),
      selected: picked,
      onTap: record.onTap,
      child: StatsRowFrame(
        selected: picked,
        child: Row(children: [
          Icon(record.icon, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.footnote,
                        height: 1.25,
                        fontWeight: FontWeight.w600)),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: record.value,
                        style: const TextStyle(
                            fontSize: AppType.callout,
                            fontWeight: FontWeight.w700)),
                    TextSpan(
                        text: '  ${record.detail}',
                        style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: AppType.footnote)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(height: 1.3),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
