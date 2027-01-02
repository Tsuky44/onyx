import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../services/api_client.dart';
import '../../../../theme/app_colors.dart';
import '../settings_ui.dart';
import 'history_actions.dart';
import 'history_days.dart';
import 'history_feed.dart';
import 'history_filter_bar.dart';
import 'history_play_card.dart';

/// L'Historique sur un écran de bureau : les filtres en haut, la fiche de la
/// lecture choisie à gauche, la liste à droite. Seuls les deux volets
/// défilent, chacun pour soi : les filtres, le jour et la fiche restent à
/// l'écran aussi loin qu'on descende.
///
/// Voir l'ADR 2027-01-02-fytroz-l-historique-en-fiche-et-liste.
class HistoryDesk extends StatefulWidget {
  const HistoryDesk({super.key, this.openTitle = openHistoryTitle});

  /// Ouvre la série ou le film d'une lecture, par-dessus la page.
  final void Function(BuildContext context, PlaybackHistoryEntry entry)
      openTitle;

  /// Sous ces mesures, deux volets ne se lisent plus : la page garde sa liste
  /// en une colonne.
  static const Size minSize = Size(960, 480);

  @override
  State<HistoryDesk> createState() => _HistoryDeskState();
}

class _HistoryDeskState extends State<HistoryDesk> {
  /// Assez pour qu'une journée chargée, une fois ses suites repliées,
  /// remplisse la hauteur d'un écran.
  static const _pageSize = 100;

  /// La liste va chercher la suite avant que le bas n'arrive.
  static const _loadAhead = 800.0;

  static const _searchPause = Duration(milliseconds: 300);

  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _searchTimer;

  List<User> _users = const [];
  HistoryFilter _filter = const HistoryFilter();
  HistoryFacets _facets = const HistoryFacets();

  /// Ce que le serveur sait faire ; null tant qu'on ne le lui a pas demandé.
  bool? _detailed;

  List<PlaybackHistoryEntry> _entries = const [];
  int? _selectedId;

  /// Les épisodes d'affilée tiennent sur une ligne. Faux sous « À problème » :
  /// chercher ce qui ne va pas, c'est vouloir voir chaque lecture.
  bool _grouped = true;
  final Set<int> _openRuns = {};
  final Set<int> _fullRuns = {};
  bool _logOpen = true;

  bool _loading = true;
  bool _loadingMore = false;
  bool _moreFailed = false;
  bool _hasMore = false;
  String? _error;

  /// Chaque changement de filtre en ouvre une : la réponse d'une demande
  /// dépassée arrive parfois après la bonne.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_fill);
    _reload();
    _loadUsers();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    try {
      final users = await context.read<ApiClient>().getUsers();
      if (mounted) setState(() => _users = users);
    } catch (_) {
      // Sans la liste des comptes, le filtre par compte ne s'affiche pas.
    }
  }

  Future<List<PlaybackHistoryEntry>> _fetch({int? beforeId}) =>
      context.read<ApiClient>().getPlaybackHistory(
            limit: _pageSize,
            beforeId: beforeId,
            userId: _filter.userId,
            filter: _detailed! ? _filter : null,
          );

  Future<void> _reload() async {
    final request = ++_request;
    final api = context.read<ApiClient>();
    setState(() {
      _loading = true;
      _loadingMore = false;
      _moreFailed = false;
      _error = null;
    });
    try {
      final detailed = _detailed ?? await api.supportsHistoryDetails();
      if (!mounted || request != _request) return;
      _detailed = detailed;
      if (detailed) unawaited(_loadFacets(api, request));
      final entries = await _fetch();
      if (!mounted || request != _request) return;
      setState(() {
        _entries = entries;
        _grouped = !_filter.issues;
        _hasMore = entries.length == _pageSize;
        _loading = false;
        // La lecture choisie le reste tant que le filtre la garde.
        if (!entries.any((e) => e.id == _selectedId)) {
          _selectedId = entries.firstOrNull?.id;
        }
        _openRuns.clear();
        _fullRuns.clear();
        _revealSelected();
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _fillAfterLayout();
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _entries = const [];
        _hasMore = false;
        _error = settingsErrorText(e, tr('Impossible de charger l’historique.'));
      });
    }
  }

  Future<void> _loadFacets(ApiClient api, int request) async {
    try {
      final facets = await api.getHistoryFacets(_filter);
      if (mounted && request == _request) setState(() => _facets = facets);
    } catch (_) {
      // Les menus gardent ce qu'ils proposaient : la liste, elle, est à jour.
    }
  }

  Future<void> _loadMore() async {
    final request = _request;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final entries = await _fetch(beforeId: _entries.last.id);
      if (!mounted || request != _request) return;
      setState(() {
        _entries = [..._entries, ...entries];
        _hasMore = entries.length == _pageSize;
        _loadingMore = false;
      });
      _fillAfterLayout();
    } catch (_) {
      if (!mounted || request != _request) return;
      // Le bas de la liste le dit et propose de réessayer : reprendre tout
      // seul frapperait en boucle un serveur arrêté.
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  /// Va chercher la suite quand le bas approche.
  void _fill() {
    if (_loading || _loadingMore || _moreFailed || !_hasMore) return;
    if (!_scroll.hasClients || _scroll.position.extentAfter > _loadAhead) {
      return;
    }
    _loadMore();
  }

  /// Une page de cent lectures repliées peut tenir en trois lignes : il n'y
  /// aurait rien à faire défiler pour demander la suivante.
  void _fillAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fill();
    });
  }

  List<HistoryDay> _days() => groupHistoryByDay(
        _entries,
        hasMore: _hasMore,
        runs: _grouped,
      );

  /// Déplie la suite qui contient la lecture choisie : la fiche ne parle pas
  /// d'une ligne cachée.
  void _revealSelected() {
    for (final day in _days()) {
      for (final run in day.items.whereType<HistoryRun>()) {
        final index = run.entries.indexWhere((e) => e.id == _selectedId);
        if (index < 0) continue;
        _openRuns.add(run.id);
        if (index >= HistoryFeed.runPreview) _fullRuns.add(run.id);
        return;
      }
    }
  }

  void _setFilter(HistoryFilter filter) {
    _searchTimer?.cancel();
    // Ce qui est tapé compte, même si la pause n'est pas finie.
    setState(() => _filter = filter.copyWith(query: _search.text));
    _reload();
  }

  void _onSearch(String text) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchPause, () {
      if (!mounted || _search.text.trim() == _filter.query.trim()) return;
      _setFilter(_filter);
    });
  }

  void _clearFilters() {
    _search.clear();
    _setFilter(HistoryFilter(period: _filter.period));
  }

  void _toggleRun(HistoryRun run) {
    setState(() {
      if (!_openRuns.remove(run.id)) _openRuns.add(run.id);
    });
    _fillAfterLayout();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      fill: true,
      title: tr('Historique'),
      description: '',
      actions: [
        HistoryMenu(
          userId: _filter.userId,
          onReload: _reload,
          refresh: true,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HistoryFilterBar(
            users: _users,
            filter: _filter,
            facets: _facets,
            detailed: _detailed ?? false,
            search: _search,
            onChanged: _setFilter,
            onSearch: _onSearch,
          ),
          const SizedBox(height: kSettingsDenseCardGap),
          Expanded(child: _panes()),
        ],
      ),
    );
  }

  Widget _panes() {
    final error = _error;
    if (error != null) {
      return _Message(
        error,
        icon: Icons.error_outline_rounded,
        action: (tr('Réessayer'), _reload),
      );
    }
    if (_entries.isEmpty) {
      return _loading ? const Center(child: SettingsLoading()) : _empty();
    }
    final selected = _entries.firstWhere((e) => e.id == _selectedId,
        orElse: () => _entries.first);
    return LayoutBuilder(builder: (context, constraints) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (constraints.maxWidth * 0.32).clamp(320.0, 500.0),
            child: HistoryPlayCard(
              key: ValueKey(selected.id),
              entry: selected,
              titleStats: _detailed ?? false,
              logOpen: _logOpen,
              onToggleLog: () => setState(() => _logOpen = !_logOpen),
              onOpenTitle: (entry) => widget.openTitle(context, entry),
            ),
          ),
          const SizedBox(width: kSettingsDenseCardGap),
          Expanded(child: _list(selected)),
        ],
      );
    });
  }

  Widget _list(PlaybackHistoryEntry selected) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: HistoryFeed(
              controller: _scroll,
              days: _days(),
              showUsers: _filter.userId == null,
              selectedId: selected.id,
              openRuns: _openRuns,
              fullRuns: _fullRuns,
              onSelect: (entry) => setState(() => _selectedId = entry.id),
              onOpenTitle: (entry) {
                setState(() => _selectedId = entry.id);
                widget.openTitle(context, entry);
              },
              onToggleRun: _toggleRun,
              onShowWholeRun: (run) => setState(() => _fullRuns.add(run.id)),
              footer: _footer(),
            ),
          ),
          // Un nouveau filtre garde la liste d'avant jusqu'à la réponse, plutôt
          // que de vider l'écran à chaque clic.
          if (_loading)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: LinearProgressIndicator(
                minHeight: 2,
                color: AppColors.textPrimary,
                backgroundColor: Colors.transparent,
              ),
            ),
        ],
      ),
    );
  }

  Widget? _footer() {
    if (_moreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: TextButton(
            onPressed: _loadMore,
            child: Text(tr('La suite n’a pas pu se charger. Réessayer')),
          ),
        ),
      );
    }
    return _loadingMore ? const SettingsLoading() : null;
  }

  Widget _empty() {
    if (_filter.narrows) {
      return _Message(
        tr('Aucune lecture ne correspond à ces filtres.'),
        icon: Icons.filter_alt_off_rounded,
        action: (tr('Effacer les filtres'), _clearFilters),
      );
    }
    if (_detailed == true && _filter.period != HistoryPeriod.all) {
      return _Message(
        tr('Aucune lecture sur cette période.'),
        icon: Icons.history_toggle_off_rounded,
        action: (
          tr('Voir tout l’historique'),
          () => _setFilter(_filter.copyWith(period: HistoryPeriod.all)),
        ),
      );
    }
    return _Message(
      tr('Aucune lecture enregistrée. L’historique se remplit dès '
          'qu’un appareil à jour lit un média.'),
      icon: Icons.history_toggle_off_rounded,
    );
  }
}

/// Un mot au milieu de la page quand il n'y a pas de liste à montrer, et ce
/// qu'on peut y faire.
class _Message extends StatelessWidget {
  const _Message(this.text, {required this.icon, this.action});

  final String text;
  final IconData icon;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsEmptyNote(text, icon: icon),
            if (action != null)
              TextButton(onPressed: action.$2, child: Text(action.$1)),
          ],
        ),
      ),
    );
  }
}
