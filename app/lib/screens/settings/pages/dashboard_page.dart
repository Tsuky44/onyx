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
import '../settings_sections.dart';
import '../widgets/admin/admin_pending.dart';
import '../widgets/admin/dashboard_widgets.dart';
import '../widgets/admin/server_meter_row.dart';
import '../widgets/history_tile.dart';
import '../widgets/live_activity_section.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

/// Ce qui se passe sur le serveur, maintenant : les chiffres clés, les
/// lectures en cours à côté de l'état de la machine, puis l'activité récente
/// à côté de ce qui attend une décision. Une page d'administration, sur toute
/// la largeur (ADR 2026-12-02-tsuky-administration-pleine-largeur).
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
  AdminPending? _todo;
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
    _loadTodo();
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

  Future<void> _refresh() async {
    if (isOnScreen && _canSeeActivity) _activity.start();
    await Future.wait([_load(), _loadTodo()]);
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

  /// Ce qui attend une décision ne bouge pas toutes les cinq secondes : lu à
  /// l'ouverture et quand on tire pour actualiser.
  Future<void> _loadTodo() async {
    final pending = await AdminPending.load(
      context.read<ApiClient>(),
      context.read<AuthProvider>().permissions,
    );
    if (mounted) setState(() => _todo = pending);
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
    final server = _server;

    return SettingsPage(
      fill: true,
      title: tr('Tableau de bord'),
      description:
          tr('L’état du serveur en direct : qui regarde quoi en ce moment, '
              'et comment se porte la machine.'),
      onRefresh: _refresh,
      actions: [
        const AdminLiveDot(),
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
          _figures(server),
          SettingsCardRow(
            flex: perms.manageUsers ? const [2, 1] : null,
            children: [
              if (perms.manageUsers) _nowPlayingGroup(),
              _serverGroup(server),
            ],
          ),
        ],
        if (perms.manageUsers || _hasTodo)
          SettingsCardRow(
            flex: perms.manageUsers && _hasTodo ? const [2, 1] : null,
            children: [
              if (perms.manageUsers) _recentGroup(context),
              if (_hasTodo) _todoGroup(context),
            ],
          ),
      ],
    );
  }

  bool get _hasTodo => _todo?.isKnown ?? false;

  Widget _figures(ServerInfo server) => StatGrid(
        wideColumns: 5,
        children: [
          StatTile(
            icon: Icons.play_circle_rounded,
            label: tr('En lecture'),
            value: '${server.nowPlaying}',
            color: server.nowPlaying > 0
                ? AppColors.success
                : AppColors.textSecondary,
            hint: server.nowPlaying == 0
                ? tr('Personne en ce moment')
                : tr('maintenant'),
          ),
          StatTile(
            icon: Icons.bolt_rounded,
            label: tr('Transcodages'),
            value: '${server.transcodes}',
            color: server.transcodes > 0
                ? AppColors.warning
                : AppColors.textSecondary,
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
          ),
          StatTile(
            icon: Icons.storage_rounded,
            label: tr('Sur disque'),
            value: formatBytes(server.libraryBytes),
            hint: tr('{0} de contenu',
                [formatWatchTime(server.libraryDurationSeconds)]),
          ),
        ],
      );

  /// Les lectures en cours suivent le serveur en direct ([_activity]).
  Widget _nowPlayingGroup() => LiveActivitySection(_activity);

  Widget _serverGroup(ServerInfo server) {
    return SettingsGroup(
      icon: Icons.dns_rounded,
      title: tr('Serveur'),
      subtitle: tr('En ligne depuis {0}', [_uptime(server.uptimeSeconds)]),
      children: [
        AdminInfoRow(tr('Démarré'), relativeTime(server.startedAt)),
        AdminInfoRow(tr('Système'),
            tr('{0} · {1} · {2} cœurs', [server.os, server.arch, server.cpus])),
        if (server.cpuUsage case final cpu?) ServerMeterRow.cpu(cpu),
        AdminInfoRow(tr('Mémoire'), formatBytes(server.memoryBytes)),
        for (final disk in server.disks) ServerMeterRow.disk(disk),
        AdminInfoRow(tr('Base de données'), formatBytes(server.databaseBytes)),
        AdminInfoRow(
          tr('Bibliothèque'),
          tr('{0} films · {1} séries · {2} épisodes',
              [server.movies, server.shows, server.episodes]),
          trailing: server.scanning
              ? SettingsPill(tr('Analyse en cours'),
                  color: AppColors.textPrimary, icon: Icons.sync_rounded)
              : null,
        ),
        AdminInfoRow(
            tr('Version de Go'), server.goVersion.replaceFirst('go', '')),
      ],
    );
  }

  Widget _recentGroup(BuildContext context) {
    final layout = SettingsLayout.maybeOf(context);
    final recent = _recent;
    return SettingsGroup(
      icon: Icons.history_rounded,
      title: tr('Activité récente'),
      subtitle: tr('Chaque lecture de plus de 30 secondes'),
      trailing: layout == null
          ? null
          : TextButton(
              onPressed: () => layout.openSection(SettingsSections.activity),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(tr('Tout l’historique')),
            ),
      children: [
        if (recent == null)
          const SettingsLoading()
        else if (recent.isEmpty)
          SettingsEmptyNote(
              tr('Rien pour l’instant : l’historique se remplit à '
                  'chaque lecture.'))
        else
          // Cliquables ici comme dans l'Historique : ces lignes sont celles
          // qu'on regarde en premier quand quelque chose vient de mal se
          // passer.
          for (final entry in recent)
            HistoryTile(
              entry,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => PlaybackLogsScreen(entry)),
              ),
            ),
      ],
    );
  }

  Widget _todoGroup(BuildContext context) {
    final todo = _todo!;
    final layout = SettingsLayout.maybeOf(context);
    void open(String id) => layout?.openSection(id);
    return SettingsGroup(
      icon: Icons.checklist_rounded,
      title: tr('À traiter'),
      subtitle: tr('Ce qui attend une décision'),
      children: [
        if (todo.isEmpty)
          SettingsEmptyNote(tr('Rien en attente.'),
              icon: Icons.check_circle_outline_rounded),
        if ((todo.accessRequests ?? 0) > 0)
          AdminTodoTile(
            count: todo.accessRequests!,
            title: tr('Demandes d’accès'),
            subtitle: tr('Des appareils attendent un compte'),
            onTap: () => open(SettingsSections.access),
          ),
        if ((todo.toReview ?? 0) > 0)
          AdminTodoTile(
            count: todo.toReview!,
            warning: true,
            title: tr('Médias à vérifier'),
            subtitle: tr('Identifiés sans certitude'),
            onTap: () => open(SettingsSections.library),
          ),
        if ((todo.expiringInvites ?? 0) > 0)
          AdminTodoTile(
            count: todo.expiringInvites!,
            title: tr('Invitations'),
            subtitle: tr('Expirent dans moins d’un jour'),
            onTap: () => open(SettingsSections.access),
          ),
      ],
    );
  }
}
