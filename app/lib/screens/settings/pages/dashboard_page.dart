import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/server_activity.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/format.dart';
import '../../../utils/on_screen.dart';
import '../playback_logs_screen.dart';
import '../widgets/history_tile.dart';
import '../widgets/live_activity_section.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

/// Ce qui se passe sur le serveur, maintenant.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with OnScreenState {
  /// Le rythme de ce qui n'est pas en direct : mémoire, base, transcodages.
  /// Un écran de tableau de bord reste ouvert longtemps, et ce relevé compte
  /// toute la bibliothèque ; les lectures en cours ont leur propre suivi
  /// ([_activity]), qui relance aussi ce relevé quand une lecture commence ou
  /// s'arrête.
  static const _refreshEvery = Duration(seconds: 15);

  ServerInfo? _server;
  List<PlaybackHistoryEntry>? _recent;
  String? _error;
  Timer? _timer;

  late final LiveActivityWatch _activity = LiveActivityWatch(
    supportsLive: () => context.read<ApiClient>().supportsLiveActivity(),
    poll: (since, cancelToken) => context
        .read<ApiClient>()
        .pollLiveActivity(since: since, cancelToken: cancelToken),
    list: () => context.read<ApiClient>().getNowPlaying(),
  )..addListener(_followActivity);

  /// Ce qui se lisait à la dernière réponse, et comment.
  String? _playingKey;

  bool get _canSeeActivity =>
      context.read<AuthProvider>().permissions.manageUsers;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Le droit de voir l'activité peut arriver après la page.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (isOnScreen && _canSeeActivity && !_activity.isRunning) {
      _activity.start();
    }
  }

  /// Seulement quand on le regarde : recouvert par l'historique ou fenêtre
  /// réduite, il n'a rien à suivre. Au retour, il se remet à jour aussitôt.
  @override
  void didChangeOnScreen(bool onScreen) {
    final wasPaused = _timer == null;
    _timer?.cancel();
    _timer = null;
    if (!onScreen) {
      _activity.stop();
      return;
    }
    if (_canSeeActivity) _activity.start();
    _timer = Timer.periodic(_refreshEvery, (_) => _load(live: true));
    if (wasPaused && _server != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => mounted ? _load(live: true) : null);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _activity.dispose();
    super.dispose();
  }

  /// « En lecture » et « Transcodages » suivent les lectures en direct au lieu
  /// d'attendre le prochain relevé : deux chiffres qui se contredisent sur le
  /// même écran se lisent comme une panne.
  void _followActivity() {
    final sessions = _activity.sessions;
    if (sessions == null) return;
    final key = [
      for (final session in sessions)
        '${session.sessionId}/${session.mediaId}/${session.playMethod.wire}',
    ].join(' ');
    final previous = _playingKey;
    _playingKey = key;
    if (previous != null && previous != key && mounted) _load(live: true);
  }

  Future<void> _refresh() {
    if (isOnScreen && _canSeeActivity) _activity.start();
    return _load();
  }

  Future<void> _load({bool live = false}) async {
    final api = context.read<ApiClient>();
    final canSeeActivity = _canSeeActivity;
    try {
      final results = await Future.wait<Object?>([
        api.getServerInfo(),
        // L'activité récente bouge moins vite que les lectures en cours.
        canSeeActivity && (!live || _recent == null)
            ? api.getPlaybackHistory(limit: 6)
            : Future.value(_recent),
      ]);
      if (!mounted) return;
      setState(() {
        _server = results[0] as ServerInfo;
        _recent = results[1] as List<PlaybackHistoryEntry>?;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = settingsErrorText(
          e, tr('Impossible de joindre le tableau de bord du serveur.')));
    }
  }

  String _uptime(int seconds) {
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (days > 0) return '$days j $hours h';
    if (hours > 0) return tr('{0} h {1} min', [hours, minutes]);
    return '$minutes min';
  }

  @override
  Widget build(BuildContext context) {
    final perms = context.watch<AuthProvider>().permissions;
    final canReadLogs = perms.manageUsers;
    final server = _server;
    final layout = SettingsLayout.maybeOf(context);

    return SettingsPage(
      title: tr('Tableau de bord'),
      description:
          tr('L’état du serveur en direct : qui regarde quoi en ce moment, '
              'et comment se porte la machine.'),
      onRefresh: _refresh,
      actions: [
        IconButton(
          tooltip: tr('Actualiser'),
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      children: [
        if (_error != null) SettingsBanner(_error!, tone: BannerTone.error),
        if (server == null && _error == null)
          const SettingsLoading()
        else if (server != null) ...[
          StatGrid(children: [
            StatTile(
              icon: Icons.play_circle_rounded,
              label: tr('En lecture'),
              value: '${server.nowPlaying}',
              color: server.nowPlaying > 0
                  ? AppColors.success
                  : AppColors.textMuted,
              hint: server.nowPlaying == 0
                  ? tr('Personne en ce moment')
                  : 'maintenant',
            ),
            StatTile(
              icon: Icons.bolt_rounded,
              label: tr('Transcodages'),
              value: '${server.transcodes}',
              color: server.transcodes > 0
                  ? AppColors.warning
                  : AppColors.textMuted,
              hint: tr('sessions HLS actives'),
            ),
            StatTile(
              icon: Icons.devices_rounded,
              label: tr('Appareils actifs'),
              value: '${server.activeDevices}',
              hint: tr('dernières 24 h'),
            ),
            StatTile(
              icon: Icons.group_rounded,
              label: tr('Utilisateurs'),
              value: '${server.users}',
              color: AppColors.accentMuted,
            ),
          ]),
        ],
        if (perms.manageUsers) LiveActivitySection(_activity),
        if (server != null) ...[
          SettingsGroup(
            title: tr('Bibliothèque'),
            children: [
              SettingsTile(
                icon: Icons.movie_outlined,
                title: tr('{0} films · {1} séries · {2} épisodes',
                    [server.movies, server.shows, server.episodes]),
                subtitle: tr('{0} sur disque · {1} de contenu', [
                  formatBytes(server.libraryBytes),
                  formatWatchTime(server.libraryDurationSeconds)
                ]),
                showChevron: false,
                trailing: server.scanning
                    ? SettingsPill(tr('Analyse en cours'),
                        color: AppColors.primary, icon: Icons.sync_rounded)
                    : null,
              ),
            ],
          ),
          SettingsGroup(
            title: tr('Serveur'),
            children: [
              SettingsTile(
                icon: Icons.timer_outlined,
                title:
                    tr('En ligne depuis {0}', [_uptime(server.uptimeSeconds)]),
                subtitle: tr('Démarré {0}', [relativeTime(server.startedAt)]),
                showChevron: false,
              ),
              SettingsTile(
                icon: Icons.developer_board_rounded,
                title: tr('{0} · {1} · {2} cœurs',
                    [server.os, server.arch, server.cpus]),
                subtitle:
                    tr('Go {0}', [server.goVersion.replaceFirst('go', '')]),
                showChevron: false,
              ),
              SettingsTile(
                icon: Icons.storage_rounded,
                title: tr('Mémoire {0}', [formatBytes(server.memoryBytes)]),
                subtitle: tr(
                    'Base de données {0}', [formatBytes(server.databaseBytes)]),
                showChevron: false,
              ),
            ],
          ),
        ],
        if (perms.manageUsers)
          SettingsGroup(
            title: tr('Activité récente'),
            trailing: layout == null
                ? null
                : TextButton(
                    onPressed: () => layout.openSection('activity'),
                    style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    child: Text(tr('Tout l’historique')),
                  ),
            children: [
              if (_recent == null)
                const SettingsLoading()
              else if (_recent!.isEmpty)
                SettingsEmptyNote(
                    tr('Rien pour l’instant : l’historique se remplit à '
                        'chaque lecture.'))
              else
                // Cliquables ici comme dans l'Historique, et pour la même
                // raison : ces lignes sont celles qu'on regarde en premier
                // quand quelque chose vient de mal se passer, et les laisser
                // inertes obligeait à retrouver la même lecture une page plus
                // loin. Sans le droit de lire les journaux, la ligne reste
                // inerte plutôt que d'ouvrir un 403.
                for (final entry in _recent!)
                  HistoryTile(
                    entry,
                    onTap: canReadLogs
                        ? () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => PlaybackLogsScreen(entry),
                              ),
                            )
                        : null,
                  ),
            ],
          ),
      ],
    );
  }
}
