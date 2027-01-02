import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/models.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../playback_logs_screen.dart';
import '../widgets/admin/history_actions.dart';
import '../widgets/admin/history_days.dart';
import '../widgets/admin/history_desk.dart';
import '../widgets/history_tile.dart';
import '../widgets/settings_ui.dart';
import '../../../theme/app_type.dart';
import '../../../l10n/tr.dart';

/// L'historique des lectures : une fiche et une liste côte à côte sur un écran
/// de bureau ([HistoryDesk]) ; à la télécommande, sur un téléphone et dans une
/// petite fenêtre, une liste dont chaque ligne ouvre le journal en grand.
class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key});

  @override
  Widget build(BuildContext context) {
    final desk = !TvScope.of(context) &&
        (SettingsLayout.maybeOf(context)?.isWide ?? false);
    if (!desk) return const _HistoryList();
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth >= HistoryDesk.minSize.width &&
                  constraints.maxHeight >= HistoryDesk.minSize.height
              ? const HistoryDesk()
              : const _HistoryList(),
    );
  }
}

class _HistoryList extends StatefulWidget {
  const _HistoryList();

  @override
  State<_HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<_HistoryList> {
  static const _pageSize = 50;

  final List<PlaybackHistoryEntry> _entries = [];
  List<User> _users = const [];
  int? _userFilter;

  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
    context.read<ApiClient>().getUsers().then((users) {
      if (mounted) setState(() => _users = users);
    }).catchError((_) {
      // Sans la liste des comptes, le filtre par utilisateur ne s'affiche pas.
    });
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await context
          .read<ApiClient>()
          .getPlaybackHistory(limit: _pageSize, userId: _userFilter);
      if (!mounted) return;
      setState(() {
        _entries
          ..clear()
          ..addAll(entries);
        _hasMore = entries.length == _pageSize;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = settingsErrorText(e, tr('Impossible de charger l’historique.'));
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _entries.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final entries = await context.read<ApiClient>().getPlaybackHistory(
            limit: _pageSize,
            userId: _userFilter,
            beforeId: _entries.last.id,
          );
      if (!mounted) return;
      setState(() {
        _entries.addAll(entries);
        _hasMore = entries.length == _pageSize;
      });
    } catch (_) {
      // La page suivante n'est pas venue : le bouton reste là pour réessayer.
    }
    if (mounted) setState(() => _loadingMore = false);
  }

  void _openLog(PlaybackHistoryEntry entry) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PlaybackLogsScreen(entry)),
      );

  @override
  Widget build(BuildContext context) {
    final days =
        groupHistoryByDay(_entries, hasMore: _hasMore, runs: false);
    final more = !_hasMore
        ? null
        : Center(
            child: _loadingMore
                ? const SettingsLoading()
                : TextButton.icon(
                    onPressed: _loadMore,
                    icon: const Icon(Icons.expand_more_rounded),
                    label: Text(tr('Charger plus')),
                  ),
          );

    return SettingsPage(
      fill: true,
      title: tr('Historique'),
      description:
          tr('Chaque lecture de plus de 30 secondes : le titre, le compte, '
              'l’appareil et le temps réellement regardé, pauses exclues. '
              'Touchez une ligne pour lire le journal du lecteur — celles '
              'qui ont échoué y figurent aussi, quelle qu’ait été leur durée.'),
      onRefresh: _reload,
      actions: [
        HistoryMenu(userId: _userFilter, onReload: _reload),
      ],
      children: [
        if (_users.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: kSettingsDenseCardGap),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SettingsSegmented<int?>(
                value: _userFilter,
                options: [
                  (null, tr('Tout le monde')),
                  for (final user in _users) (user.id, user.username),
                ],
                onChanged: (id) {
                  setState(() => _userFilter = id);
                  _reload();
                },
              ),
            ),
          ),
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (_loading)
          const SettingsLoading()
        else if (_entries.isEmpty && _error == null)
          SettingsGroup(children: [
            SettingsEmptyNote(
              tr('Aucune lecture enregistrée. L’historique se remplit dès '
                  'qu’un appareil à jour lit un média.'),
              icon: Icons.history_toggle_off_rounded,
            ),
          ])
        else
          _list(days, more),
      ],
    );
  }

  Widget _list(List<HistoryDay> days, Widget? more) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final day in days)
          SettingsGroup(
            title: historyDayLabel(day.day),
            trailing: Text(
              formatWatchTime(day.watchedSeconds),
              style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600),
            ),
            children: [
              for (final entry in day.entries)
                HistoryTile(
                  entry,
                  showUser: _userFilter == null,
                  onTap: () => _openLog(entry),
                ),
            ],
          ),
        if (more != null) more,
      ],
    );
  }
}

