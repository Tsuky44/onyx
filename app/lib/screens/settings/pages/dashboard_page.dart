import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../models/server_activity.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/live_activity_watch.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/format.dart';
import '../../../utils/on_screen.dart';
import '../../../widgets/global/staggered_entrance.dart';
import '../playback_logs_screen.dart';
import '../settings_sections.dart';
import '../widgets/admin/admin_pending.dart';
import '../widgets/admin/dashboard_widgets.dart';
import '../widgets/admin/online_now_section.dart';
import '../widgets/admin/overview_tiles.dart';
import '../widgets/admin/server_meter_row.dart';
import '../widgets/admin/visits_section.dart';
import '../widgets/admin/week_section.dart';
import '../widgets/history_tile.dart';
import '../widgets/live_activity_section.dart';
import '../widgets/settings_ui.dart';
import '../../../l10n/tr.dart';

/// Ce qui se passe sur le serveur, maintenant. À gauche ce qui se regarde (en
/// ce moment, cette semaine, récemment) ; à droite qui est là, ce qui attend
/// une décision et l'état de la machine. Une page d'administration, sur toute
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

  /// L'activité récente et la semaine ne changent qu'avec les lectures : on
  /// les relit quand l'une commence ou s'arrête, et à ce rythme pendant une
  /// longue lecture, dont le temps compte déjà.
  static const _activityEvery = Duration(minutes: 5);

  /// La largeur à partir de laquelle la colonne de droite a la place d'une
  /// personne, de son appareil et de sa durée.
  static const double _twoColumnsFrom = 940;

  /// Les relevés du processeur gardés pour sa courbe : cinq minutes.
  static const _cpuSamples = 20;

  ServerInfo? _server;
  List<PlaybackHistoryEntry>? _recent;
  PlaybackStats? _week;
  DateTime? _activityReadAt;
  final List<double> _cpu = [];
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

  /// Le serveur dit qui est en ligne.
  bool _hasPresence = false;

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

  /// Une lecture commence ou s'arrête : la machine, la semaine et l'activité
  /// récente ont changé avec elle.
  void _followActivity() {
    final hasPresence = _activity.online != null;
    if (hasPresence != _hasPresence && mounted) {
      setState(() => _hasPresence = hasPresence);
    }
    final sessions = _activity.sessions;
    if (sessions == null) return;
    final key = [
      for (final session in sessions)
        '${session.sessionId}/${session.mediaId}/${session.playMethod.wire}',
    ].join(' ');
    final previous = _playingKey;
    _playingKey = key;
    if (previous != null && previous != key && mounted) _load();
  }

  Future<void> _refresh() async {
    if (isOnScreen && _canSeeActivity) _activity.start();
    await Future.wait([_load(), _loadTodo()]);
  }

  Future<void> _load({bool live = false}) async {
    final api = context.read<ApiClient>();
    final readAt = _activityReadAt;
    final readActivity = _canSeeActivity &&
        (!live ||
            readAt == null ||
            DateTime.now().difference(readAt) >= _activityEvery);
    try {
      final results = await Future.wait<Object?>([
        api.getServerInfo(),
        readActivity
            ? api.getPlaybackHistory(limit: 6)
            : Future.value(_recent),
        readActivity ? api.getPlaybackStats(days: 7) : Future.value(_week),
      ]);
      if (!mounted) return;
      setState(() {
        final server = results[0] as ServerInfo;
        _server = server;
        _recent = results[1] as List<PlaybackHistoryEntry>?;
        _week = results[2] as PlaybackStats?;
        if (readActivity) _activityReadAt = DateTime.now();
        if (server.cpuUsage case final usage?) {
          _cpu.add(usage);
          if (_cpu.length > _cpuSamples) _cpu.removeAt(0);
        }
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
        else if (server != null)
          // La page arrive en cascade une fois, jamais aux relevés suivants.
          StaggeredEntranceScope(
            playKey: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StaggeredEntrance(
                  index: 0,
                  child: OverviewTiles(
                    server: server,
                    watch: _activity,
                    week: _week,
                    cpu: _cpu,
                  ),
                ),
                _cards(context, server, watching: perms.manageUsers),
              ],
            ),
          ),
      ],
    );
  }

  /// Deux colonnes sur un écran large. Empilées, ce qui bouge passe devant :
  /// les lectures, les personnes, puis ce qui attend une décision.
  Widget _cards(BuildContext context, ServerInfo server,
      {required bool watching}) {
    final layout = SettingsLayout.maybeOf(context);
    VoidCallback? opening(String id) =>
        layout == null ? null : () => layout.openSection(id);
    Widget enter(int index, String name, Widget child) => StaggeredEntrance(
          key: ValueKey(name),
          index: index,
          child: child,
        );

    final machine = enter(4, 'server', _serverGroup(server));
    final todo = _hasTodo ? enter(3, 'todo', _todoGroup(context)) : null;
    if (!watching) {
      return SettingsCardRow(children: [if (todo != null) todo, machine]);
    }
    final live = enter(
      1,
      'live',
      LiveActivitySection(_activity, lastPlay: _recent?.firstOrNull),
    );
    final online = enter(1, 'online', OnlineNowSection(_activity));
    final visits = enter(
      2,
      'visits',
      VisitsSection(
        _activity,
        onOpenDevices: opening(SettingsSections.devices),
      ),
    );
    final week = _week;
    final days = week == null
        ? null
        : enter(
            2,
            'week',
            WeekSection(week, onOpenStats: opening(SettingsSections.stats)),
          );
    final recent = enter(3, 'recent', _recentGroup(context));

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < _twoColumnsFrom ||
          TvScope.of(context)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            live,
            if (_hasPresence) ...[online, visits],
            if (todo != null) todo,
            if (days != null) days,
            machine,
            recent,
          ],
        );
      }
      return SettingsCardColumns(
        flex: const [2, 1],
        columns: [
          [live, if (days != null) days, recent],
          [
            if (_hasPresence) ...[online, visits],
            if (todo != null) todo,
            machine,
          ],
        ],
      );
    });
  }

  bool get _hasTodo => _todo?.isKnown ?? false;

  Widget _serverGroup(ServerInfo server) {
    return SettingsGroup(
      title: tr('Serveur'),
      subtitle: tr('En ligne depuis {0}', [_uptime(server.uptimeSeconds)]),
      children: [
        for (final disk in server.disks) ServerMeterRow.disk(disk),
        AdminInfoRow(tr('Système'),
            tr('{0} · {1} · {2} cœurs', [server.os, server.arch, server.cpus])),
        AdminInfoRow(tr('Mémoire'), formatBytes(server.memoryBytes)),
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
        AdminInfoRow(tr('Durée du contenu'),
            formatWatchTime(server.libraryDurationSeconds)),
        AdminInfoRow(
            tr('Version de Go'), server.goVersion.replaceFirst('go', '')),
      ],
    );
  }

  Widget _recentGroup(BuildContext context) {
    final layout = SettingsLayout.maybeOf(context);
    final recent = _recent;
    return SettingsGroup(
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
