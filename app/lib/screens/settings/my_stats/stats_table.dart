import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_names.dart';
import 'stats_parts.dart';
import 'stats_tally.dart';

/// Les mêmes chiffres, en tableaux : pour lire une valeur exacte, ou pour qui
/// ne lit pas les graphiques. Les filtres posés s'y appliquent.
class StatsTable extends StatelessWidget {
  const StatsTable({super.key, required this.controller, required this.wide});

  final MyStatsController controller;

  /// Trois tableaux côte à côte, qui défilent chacun ; sinon l'un sous l'autre,
  /// en entier.
  final bool wide;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final deck = controller.deck;
    final row = MediaQuery.textScalerOf(context).scale(AppType.subhead) * 2.3;
    final byTitle = <int, _Line>{}, byBin = <int, _Line>{};
    final byHour = <int, _Line>{};
    for (final play in deck.plays) {
      if (play.day < 0 || !controller.pins.accepts(play)) continue;
      for (final (lines, key) in [
        (byTitle, play.title),
        (byBin, deck.binOfDay[play.day]),
        (byHour, play.hour),
      ]) {
        (lines[key] ??= _Line()).add(play.seconds);
      }
    }
    final tables = [
      (
        tr('Par titre'),
        [
          for (final title in deck.ranked)
            if (byTitle[title] case final line?)
              (deck.titles[title].title, line),
        ]
      ),
      (
        switch (deck.step) {
          StatsStep.day => tr('Par jour'),
          StatsStep.week => tr('Par semaine'),
          StatsStep.month => tr('Par mois'),
        },
        [
          for (var bin = deck.bins.length - 1; bin >= 0; bin--)
            if (byBin[bin] case final line?) (binName(deck, bin), line),
        ]
      ),
      (
        tr('Par heure'),
        [
          for (var hour = 0; hour < 24; hour++)
            if (byHour[hour] case final line?) (hoursName({hour}), line),
        ]
      ),
    ];
    Widget card((String, List<(String, _Line)>) table) => StatsCard(
          title: table.$1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TableRow(
                height: row,
                cells: [tr('Nom'), tr('Temps'), tr('Lectures')],
                header: true,
              ),
              Expanded(
                child: ListView.builder(
                  primary: false,
                  physics: wide ? null : const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemExtent: row,
                  itemCount: table.$2.length,
                  itemBuilder: (_, i) {
                    final (name, line) = table.$2[i];
                    return _TableRow(height: row, cells: [
                      name,
                      formatStat(StatsMetric.time, line.seconds),
                      formatStat(StatsMetric.plays, line.plays),
                    ]);
                  },
                ),
              ),
            ],
          ),
        );
    if (!wide) {
      return Column(children: [
        for (final table in tables)
          Padding(
            padding: const EdgeInsets.only(bottom: _gap),
            child: SizedBox(
                height: 66 + row * (table.$2.length + 1), child: card(table)),
          ),
      ]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, table) in tables.indexed) ...[
          if (i > 0) const SizedBox(width: _gap),
          Expanded(child: card(table)),
        ],
      ],
    );
  }
}

class _Line {
  int seconds = 0;
  int plays = 0;
  void add(int seconds) {
    this.seconds += seconds;
    plays++;
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.height,
    required this.cells,
    this.header = false,
  });

  final double height;
  final List<String> cells;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: header ? AppType.footnote : AppType.subhead,
      fontWeight: header ? FontWeight.w600 : FontWeight.w500,
      color: header ? AppColors.textSecondary : AppColors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return MergeSemantics(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
          ),
        ),
        child: Row(children: [
          Expanded(
            flex: 5,
            child: Text(cells[0],
                maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
          for (final cell in cells.skip(1))
            Expanded(
              flex: 2,
              child: Text(cell,
                  maxLines: 1, textAlign: TextAlign.end, style: style),
            ),
        ]),
      ),
    );
  }
}
