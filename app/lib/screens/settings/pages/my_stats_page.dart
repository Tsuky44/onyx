import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../widgets/my_stats/my_stats_sections.dart';
import '../widgets/my_stats/my_stats_titles.dart';
import '../widgets/my_stats/my_top_titles.dart';
import '../widgets/settings_ui.dart';
import '../widgets/stats_charts.dart';

/// « Mes stats » : ce que le compte a regardé, pour tout le monde, admin ou
/// pas (GET /api/me/stats). Les statistiques du serveur entier restent dans
/// Activité. Voir l'ADR 2026-11-26-tsuky-statistiques-personnelles.
class MyStatsPage extends StatefulWidget {
  const MyStatsPage({super.key});

  @override
  State<MyStatsPage> createState() => _MyStatsPageState();
}

/// Une période : un nombre de jours, ou tout l'historique (null).
typedef _Period = ({int? days});

String _periodLabel(_Period period) => switch (period.days) {
      7 => tr('7 jours'),
      30 => tr('30 jours'),
      365 => tr('12 mois'),
      _ => tr('Depuis le début'),
    };

class _MyStatsPageState extends State<MyStatsPage> {
  static const List<_Period> _periods = [
    (days: 7),
    (days: 30),
    (days: 365),
    (days: null),
  ];

  _Period _period = _periods[1];
  PlaybackStats? _stats;
  String? _error;
  bool _loading = true;

  /// Une réponse lente d'une période qu'on a déjà quittée ne remplace pas
  /// celle de la période choisie ensuite.
  int _request = 0;

  /// L'année d'un Rétro à revoir, lue une fois : elle ne dépend pas de la
  /// période.
  int? _retroYear;

  @override
  void initState() {
    super.initState();
    _load();
    _loadRetro();
  }

  Future<void> _loadRetro() async {
    try {
      final status = await context.read<ApiClient>().getRetroStatus();
      if (!mounted || status == null || !status.available) return;
      setState(() => _retroYear = status.year);
    } catch (e) {
      // Le Rétro n'est qu'un lien de plus : sans réponse, la carte s'en passe.
      debugPrint('MyStatsPage: retro status: $e');
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() => _loading = true);
    try {
      final days = _period.days;
      final stats = await context.read<ApiClient>().getMyPlaybackStats(
            days: days ?? 30,
            allTime: days == null,
          );
      if (!mounted || request != _request) return;
      setState(() {
        _stats = stats;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = settingsErrorText(
            e, tr('Impossible de calculer vos statistiques.'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final personal = stats?.personal;
    return SettingsPage(
      title: tr('Mes stats'),
      description: tr('Ce que vous avez regardé, sur tous vos appareils. '
          'Vous seul les voyez.'),
      // Seule, hors de l'écran des paramètres, la page garde sa colonne.
      maxWidth: SettingsPage.cardsMaxWidth,
      fill: true,
      inlineDescription: true,
      onRefresh: _load,
      headerTrailing: _PeriodPicker(
        periods: _periods,
        selected: _period,
        busy: _loading && stats != null,
        onSelected: (period) {
          if (period == _period) return;
          setState(() => _period = period);
          _load();
        },
      ),
      children: [
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (stats == null && _loading)
          const SettingsLoading()
        else if (stats != null) ...[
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
                  MyLifetimeGroup(personal, retroYear: _retroYear),
                ],
                // Repliée en deux colonnes, elle passe sous les titres.
                [
                  MyGenresGroup(personal.genres, hasPlays: stats.plays > 0),
                  MyMoviesGroup(personal),
                ],
              ],
            ),
        ],
      ],
    );
  }
}

class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({
    required this.periods,
    required this.selected,
    required this.busy,
    required this.onSelected,
  });

  final List<_Period> periods;
  final _Period selected;
  final bool busy;
  final ValueChanged<_Period> onSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Sur un téléphone, les quatre périodes passent sur deux lignes.
        Flexible(
          child: SettingsSegmented<_Period>(
            value: selected,
            options: [
              for (final period in periods) (period, _periodLabel(period)),
            ],
            onChanged: onSelected,
          ),
        ),
        if (busy) ...[
          const SizedBox(width: 12),
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    );
  }
}
