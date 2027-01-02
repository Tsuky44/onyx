import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../settings_ui.dart';
import '../stats_charts.dart';
import 'my_stats_sections.dart';
import 'my_stats_titles.dart';
import 'my_top_titles.dart';

/// « Mes stats » avec un serveur qui n'envoie pas encore le détail par séance :
/// les cartes d'avant, sans filtres croisés (ADR
/// 2027-01-02-fytroz-mes-stats-en-mosaique).
class MyStatsSummary extends StatelessWidget {
  const MyStatsSummary(this.stats, {super.key, this.retroYear});
  final PlaybackStats stats;
  final int? retroYear;

  @override
  Widget build(BuildContext context) {
    final personal = stats.personal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MyOverviewGrid(stats),
        SettingsCardRow(flex: const [
          2,
          1
        ], children: [
          SettingsGroup(
            title: switch (groupDailyForChart(stats.daily).step) {
              ChartStep.day => tr('Temps regardé par jour'),
              ChartStep.week => tr('Temps regardé par semaine'),
              ChartStep.month => tr('Temps regardé par mois'),
            },
            padded: true,
            children: [DailyWatchChart(stats.daily)],
          ),
          if (personal != null)
            MyHabitsGroup(stats)
          else
            SettingsGroup(
              title: tr('Heures de visionnage'),
              padded: true,
              children: [HourWatchChart(stats.hourOfDay)],
            ),
        ]),
        // Des colonnes plutôt que des rangées : un classement de dix
        // titres ne laisse plus un grand vide sous les genres ou les
        // décennies (ADR
        // 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur).
        if (personal == null)
          MyTopTitlesGroup(stats.topMedia)
        else
          SettingsCardColumns(
            minColumnWidth: SettingsPage.userColumnMinWidth,
            flex: const [2, 1, 1],
            columns: [
              [MyTopTitlesGroup(stats.topMedia), MyShowsGroup(personal)],
              [
                MyDecadesGroup(personal.decades),
                MyDevicesGroup(personal.devices),
                MyLifetimeGroup(personal, retroYear: retroYear),
              ],
              // Repliée en deux colonnes, elle passe sous les titres.
              [
                MyGenresGroup(personal.genres, hasPlays: stats.plays > 0),
                MyMoviesGroup(personal),
              ],
            ],
          ),
      ],
    );
  }
}
