import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/models.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../playback_logs_screen.dart';
import '../widgets/admin/history_table.dart';
import '../widgets/history_tile.dart';
import '../widgets/settings_ui.dart';
import '../../../theme/app_type.dart';
import '../../../l10n/tr.dart';
import '../../../widgets/global/onyx_menu.dart';
import '../../../theme/app_icons.dart';

class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  static const _pageSize = 50;

  final List<PlaybackHistoryEntry> _entries = [];
  List<User> _users = const [];
  int? _userFilter;

  /// La lecture dont le journal est ouvert à côté du tableau ; la plus
  /// récente tant qu'on n'en a pas choisi une autre.
  int? _selectedId;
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

  Future<void> _clear() async {
    final confirmed = await confirmSettingsAction(
      context,
      title: tr('Vider l’historique ?'),
      message:
          tr('Toutes les lectures enregistrées et les statistiques qui en '
              'découlent seront effacées, pour tous les utilisateurs. La '
              'progression de lecture n’est pas touchée.'),
      confirmLabel: tr('Vider'),
    );
    if (!confirmed || !mounted) return;
    try {
      await context.read<ApiClient>().clearPlaybackHistory();
      if (mounted) showSettingsSnack(context, tr('Historique vidé.'));
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, settingsErrorText(e, tr('Échec.')), error: true);
      }
    }
    _reload();
  }

  /// Les journaux de toutes les lectures (ou du compte filtré) en un ZIP.
  ///
  /// `saveFile` couvre les trois cas : téléchargement du navigateur sur le web,
  /// sélecteur d'enregistrement sur desktop, feuille de partage sur mobile.
  Future<void> _exportLogs() async {
    final api = context.read<ApiClient>();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    try {
      final bytes = await api.downloadPlaybackLogsZip(userId: _userFilter);
      final saved = await FilePicker.saveFile(
        fileName:
            'onyx-journaux-${now.year}-${two(now.month)}-${two(now.day)}.zip',
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: tr('Télécharger tous les journaux'),
      );
      // Un sélecteur fermé sans choix renvoie null : rien à dire.
      if (mounted && (saved != null || kIsWeb)) {
        showSettingsSnack(context, tr('Journaux enregistrés.'));
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(
            context, settingsErrorText(e, tr('Impossible d’exporter les journaux.')),
            error: true);
      }
    }
  }

  String _dayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return tr('Aujourd’hui');
    if (diff == 1) return tr('Hier');
    return formatDay(day, capitalize: true);
  }

  void _openLog(PlaybackHistoryEntry entry) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PlaybackLogsScreen(entry)),
      );

  @override
  Widget build(BuildContext context) {
    // Groupées par jour local, du plus récent au plus ancien : la liste arrive
    // déjà triée.
    final groups = <DateTime, List<PlaybackHistoryEntry>>{};
    for (final entry in _entries) {
      final day = DateTime(
          entry.startedAt.year, entry.startedAt.month, entry.startedAt.day);
      groups.putIfAbsent(day, () => []).add(entry);
    }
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
        OnyxMenuButton<VoidCallback>(
          tooltip: tr('Plus'),
          icon: AppIcons.more,
          onSelected: (action) => action(),
          items: [
            OnyxMenuItem(
              value: _exportLogs,
              icon: AppIcons.download,
              label: tr('Télécharger tous les journaux'),
            ),
            OnyxMenuItem(
              value: _clear,
              icon: AppIcons.delete,
              label: tr('Vider l’historique'),
              destructive: true,
            ),
          ],
        ),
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
          LayoutBuilder(builder: (context, constraints) {
            // Le tableau et son journal à côté sur un écran de bureau ; à la
            // télécommande et sur un téléphone, les lignes de toujours, qui
            // ouvrent le journal en grand.
            final table = !TvScope.of(context) &&
                (SettingsLayout.maybeOf(context)?.isWide ?? false) &&
                constraints.maxWidth >= HistoryTable.minWidth;
            if (table) return _tableWithLog(groups, more);
            return _list(groups, more);
          }),
      ],
    );
  }

  Widget _tableWithLog(
      Map<DateTime, List<PlaybackHistoryEntry>> groups, Widget? more) {
    final selected = _entries.where((e) => e.id == _selectedId).firstOrNull ??
        _entries.first;
    return SettingsCardColumns(
      flex: const [2, 1],
      columns: [
        [
          HistoryTable(
            days: [
              for (final day in groups.keys) (_dayLabel(day), groups[day]!),
            ],
            selectedId: selected.id,
            showUser: _userFilter == null,
            onSelect: (entry) => setState(() => _selectedId = entry.id),
            footer: more,
          ),
        ],
        [
          PlaybackLogsScreen.panel(selected, key: ValueKey(selected.id)),
        ],
      ],
    );
  }

  Widget _list(Map<DateTime, List<PlaybackHistoryEntry>> groups, Widget? more) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final day in groups.keys)
          SettingsGroup(
            title: _dayLabel(day),
            trailing: Text(
              formatWatchTime(groups[day]!
                  .fold<int>(0, (sum, e) => sum + e.watchedSeconds)),
              style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600),
            ),
            children: [
              for (final entry in groups[day]!)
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

