import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/play_sessions.dart';
import '../../../theme/app_colors.dart';
import '../widgets/media_thumb.dart';
import '../widgets/settings_ui.dart' show SettingsEmptyNote;
import 'my_stats_controller.dart';
import 'stats_deck.dart';
import 'stats_highlights.dart';
import 'stats_parts.dart';

/// « Où j'en suis » : les séries et les films de la période, le plus près de la
/// fin d'abord.
class StatsProgressCard extends StatelessWidget {
  const StatsProgressCard({
    super.key,
    required this.controller,
    required this.rowHeight,
    required this.scrolls,
  });

  final MyStatsController controller;
  final double rowHeight;
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    final titles = titlesInProgress(controller.deck);
    return StatsCard(
      title: tr('Où j’en suis'),
      child: titles.isEmpty
          ? Center(child: SettingsEmptyNote(tr('Rien en cours.')))
          : StatsRows(
              minHeight: rowHeight,
              scrolls: scrolls,
              children: [for (final title in titles) _row(title)],
            ),
    );
  }

  Widget _row(int index) {
    final title = controller.deck.titles[index];
    final (detail, value) = _describe(title);
    final light = controller.light?[StatsAxis.title];
    final picked = controller.pins.picks(StatsAxis.title, index);
    return StatsTarget(
      key: ValueKey(index),
      controller: controller,
      element: StatsFilter({
        StatsAxis.title: [index],
      }),
      own: const [StatsAxis.title],
      name: title.title,
      label: tr('{0} · {1}', [title.title, detail]),
      selected: picked,
      onTap: () => controller.toggle(StatsAxis.title, {index}),
      child: StatsRowFrame(
        selected: picked,
        dimmed: controller.pins.drops(StatsAxis.title, index) ||
            (light != null && !light.contains(index)),
        child: Row(children: [
          MediaThumb(
              posterUrl: title.posterUrl, width: 22, isShow: !title.isMovie),
          const SizedBox(width: 10),
          Expanded(
            child: StatsLine(
              name: title.title,
              detail: detail,
              value: value,
              valueColor: title.finished ? AppColors.success : null,
              share: progressOf(title),
              color: title.finished ? AppColors.success : AppColors.progress,
            ),
          ),
        ]),
      ),
    );
  }

  static (String, String) _describe(SessionTitle title) {
    if (title.episodesTotal == 0) {
      return (
        tr('Film commencé'),
        tr('{0} %', [title.percent]),
      );
    }
    final left = title.episodesTotal - title.episodesSeen;
    final detail = title.finished
        ? trPlural(title.episodesTotal, '{0} épisode', '{0} épisodes')
        : title.episodesSeen == 0
            ? tr('Pas encore commencée')
            : left == 1
                ? tr('Plus qu’un épisode')
                : tr('Encore {0} épisodes', [left]);
    return (
      detail,
      title.finished
          ? tr('Terminée')
          : tr('{0} / {1}', [title.episodesSeen, title.episodesTotal]),
    );
  }
}
