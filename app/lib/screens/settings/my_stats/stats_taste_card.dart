import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../widgets/settings_segmented.dart';
import '../widgets/settings_ui.dart' show SettingsEmptyNote, deviceIconFor;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_names.dart';
import 'stats_parts.dart';
import 'stats_records_card.dart';
import 'stats_tally.dart';

/// Les genres, les décennies et les appareils ; les records aussi quand ils
/// n'ont pas leur carte.
class StatsTasteCard extends StatelessWidget {
  const StatsTasteCard({
    super.key,
    required this.controller,
    required this.dense,
    required this.rowHeight,
    required this.scrolls,
    required this.onShowAll,
    this.withRecords = false,
  });

  final MyStatsController controller;
  final bool dense;
  final double rowHeight;
  final bool scrolls;
  final VoidCallback onShowAll;
  final bool withRecords;

  @override
  Widget build(BuildContext context) {
    final taste = controller.taste == StatsTaste.records && !withRecords
        ? StatsTaste.genres
        : controller.taste;
    return StatsCard(
      trailing: SettingsSegmented<StatsTaste>(
        dense: dense,
        value: taste,
        options: [
          (StatsTaste.genres, tr('Genres')),
          (StatsTaste.decades, tr('Décennies')),
          (StatsTaste.devices, tr('Appareils')),
          if (withRecords) (StatsTaste.records, tr('Records')),
        ],
        onChanged: controller.showTaste,
      ),
      child: switch (taste) {
        StatsTaste.genres => _list(StatsAxis.genre, controller.tally.genres),
        StatsTaste.decades => _list(StatsAxis.decade, controller.tally.decades),
        StatsTaste.devices => _list(StatsAxis.device, controller.tally.devices),
        StatsTaste.records => StatsRecords(
            controller: controller,
            onShowAll: onShowAll,
            rowHeight: rowHeight,
            scrolls: scrolls,
          ),
      },
    );
  }

  Widget _list(StatsAxis axis, Map<int, StatsEntry> entries) {
    final ranked = [
      for (final entry in StatsTally.ranked(entries))
        if (valueName(controller.deck, axis, entry.key).isNotEmpty) entry,
    ];
    if (ranked.isEmpty) {
      return Center(
          child: SettingsEmptyNote(tr('Aucune lecture sur cette période.')));
    }
    final top = math.max(1, ranked.first.base);
    return StatsRows(
      key: ValueKey(axis),
      minHeight: rowHeight,
      scrolls: scrolls,
      children: [for (final entry in ranked) _row(axis, entry, top)],
    );
  }

  Widget _row(StatsAxis axis, StatsEntry entry, int top) {
    final deck = controller.deck;
    final name = valueName(deck, axis, entry.key);
    final value = formatStat(controller.metric, entry.base);
    final picked = controller.pins.picks(axis, entry.key);
    final device = axis == StatsAxis.device ? deck.devices[entry.key] : null;
    return StatsTarget(
      key: ValueKey(entry.key),
      controller: controller,
      element: StatsFilter({
        axis: [entry.key],
      }),
      own: [axis],
      name: name,
      label: tr('{0} · {1}', [name, value]),
      selected: picked,
      onTap: () => controller.toggle(axis, {entry.key}),
      child: StatsRowFrame(
        selected: picked,
        dimmed: controller.pins.drops(axis, entry.key) ||
            (entry.base > 0 && entry.lit == 0),
        child: Row(children: [
          if (device != null) ...[
            Icon(deviceIconFor(device.client),
                size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: StatsLine(
              name: name,
              detail: device == null
                  ? trPlural(entry.titles.length, '{0} titre', '{0} titres')
                  : device.name.isEmpty
                      ? null
                      : device.client,
              value: value,
              share: entry.lit / top,
              ghost: entry.base / top,
            ),
          ),
        ]),
      ),
    );
  }
}
