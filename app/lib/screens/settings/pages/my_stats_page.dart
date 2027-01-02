import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../../../tv/tv_mode.dart';
import '../my_stats/my_stats_controller.dart';
import '../my_stats/stats_board.dart';
import '../my_stats/stats_toolbar.dart';
import '../widgets/my_stats/my_stats_summary.dart';
import '../widgets/settings_ui.dart';

/// « Mes stats » : ce que le compte a regardé, pour tout le monde, admin ou
/// pas (GET /api/me/stats). Les statistiques du serveur entier restent dans
/// Activité. Voir les ADR 2026-11-26-tsuky-statistiques-personnelles et
/// 2027-01-02-fytroz-mes-stats-en-mosaique.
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
  MyStatsController? _controller;
  String? _error;
  bool _loading = true;

  /// Une réponse lente d'une période qu'on a déjà quittée ne remplace pas
  /// celle de la période choisie ensuite.
  int _request = 0;

  /// L'année d'un Rétro à revoir, lue une fois : elle ne dépend pas de la
  /// période.
  int? _retroYear;

  /// La place du titre et de sa phrase, à gauche des commandes.
  static const double _titleRoom = 290;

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
        _follow(stats);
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

  /// Les filtres posés suivent d'une période à l'autre.
  void _follow(PlaybackStats stats) {
    final sessions = stats.personal?.sessions;
    final controller = _controller;
    if (sessions == null) {
      _controller = null;
      controller?.dispose();
    } else if (controller == null) {
      _controller = MyStatsController(stats, sessions);
    } else {
      controller.show(stats, sessions);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _show(_Period period) {
    if (period == _period) return;
    setState(() => _period = period);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final controller = _controller;
    final busy = _loading && stats != null;
    final banner =
        _error == null ? null : SettingsBanner(_error!, tone: BannerTone.error);
    if (controller == null || stats == null) {
      return _page(
        headerTrailing: _PeriodPicker(
          periods: _periods,
          selected: _period,
          busy: busy,
          onSelected: _show,
        ),
        children: [
          if (banner != null) banner,
          if (stats == null && _loading)
            const SettingsLoading()
          else if (stats != null)
            MyStatsSummary(stats, retroYear: _retroYear),
        ],
      );
    }

    final wide = SettingsLayout.maybeOf(context)?.isWide ?? false;
    final tv = TvScope.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final room = constraints.maxWidth - _titleRoom;
      final board = ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final cards = StatsBoard(
            controller: controller,
            device: tv
                ? StatsDevice.tv
                : wide
                    ? StatsDevice.desktop
                    : StatsDevice.touch,
            onShowAll: () => _show(_periods.last),
            onRefresh: _load,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (banner != null) banner,
              StatsHeadline(controller: controller, busy: busy),
              if (wide) Expanded(child: cards) else cards,
            ],
          );
        },
      );
      return _page(
        headerTrailingMaxWidth: math.max(320, math.min(860, room)),
        headerTrailing: StatsToolbar(
          controller: controller,
          retroYear: _retroYear,
          periods: _PeriodPicker(
            periods: _periods,
            selected: _period,
            short: !wide || room < 860,
            onSelected: _show,
          ),
        ),
        body: wide ? board : null,
        children: [if (!wide) board],
      );
    });
  }

  Widget _page({
    required Widget headerTrailing,
    double headerTrailingMaxWidth = 560,
    Widget? body,
    required List<Widget> children,
  }) =>
      SettingsPage(
        title: tr('Mes stats'),
        description: tr('Vous seul les voyez.'),
        // Seule, hors de l'écran des paramètres, la page garde sa colonne.
        maxWidth: SettingsPage.cardsMaxWidth,
        fill: true,
        inlineDescription: true,
        onRefresh: _load,
        headerTrailing: headerTrailing,
        headerTrailingMaxWidth: headerTrailingMaxWidth,
        body: body,
        children: children,
      );
}

class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({
    required this.periods,
    required this.selected,
    this.busy = false,
    this.short = false,
    required this.onSelected,
  });

  final List<_Period> periods;
  final _Period selected;
  final bool busy;

  /// « Tout » au lieu de « Depuis le début », faute de place.
  final bool short;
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
              for (final period in periods)
                (
                  period,
                  short && period.days == null
                      ? tr('Tout')
                      : _periodLabel(period)
                ),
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
