import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../models/media_request.dart';
import '../../models/my_request.dart';
import '../../models/request_catalog_filters.dart';
import '../../providers/media_requests_provider.dart';
import '../../desktop_window.dart';
import '../../theme/app_colors.dart';
import '../../tv/tv_mode.dart';
import '../../utils/responsive.dart';
import '../../utils/poster_url.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/drop_entrance.dart';
import '../../widgets/global/empty_state.dart';
import '../../widgets/global/filter_panel/onyx_filter_dock.dart';
import '../../widgets/global/live_refresh.dart';
import '../../widgets/global/poster_grid_zoom_region.dart';
import '../../widgets/global/poster_grid_display_menu.dart';
import '../../widgets/global/staggered_entrance.dart';
import '../../services/api_client.dart';
import 'hooks/filter_bar_watch.dart';
import 'my_requests_screen.dart';
import 'request_detail_screen.dart';
import 'widgets/pinned_header_backdrop.dart';
import 'widgets/request_filter_bar.dart';
import 'widgets/request_filters_bottom_sheet.dart';
import 'widgets/request_filters_fab.dart';
import 'widgets/request_filters_side_panel.dart';
import 'widgets/request_filters_sheet.dart';
import 'widgets/request_media_card.dart';
import 'widgets/request_search_field.dart';
import 'widgets/request_type_switch.dart';
import 'widgets/requests_header.dart';
import 'widgets/requests_in_flight_strip.dart';
import 'widgets/requests_view_switch.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../l10n/tr.dart';
import '../../widgets/global/sliver_scroll_end.dart';

class RequestsScreen extends StatefulWidget {
  final bool embedded;

  const RequestsScreen({super.key, this.embedded = false});

  /// Le délai entre la dernière coche d'une capsule et le rechargement : on
  /// coche trois genres d'affilée sans relancer trois requêtes.
  static const filtersDebounce = Duration(milliseconds: 350);

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  final _searchController = TextEditingController();

  /// La recherche de « Mes demandes » : un titre parmi ce qu'on a demandé,
  /// filtré sur place.
  final _mineSearchController = TextEditingController();

  /// La vue montrée, hors téléviseur : le catalogue ou les demandes du compte.
  RequestsView _view = RequestsView.discover;

  final _scrollController = ScrollController();

  String _draftType = 'all';
  RequestCatalogFilters _draftFilters = RequestCatalogFilters.defaults;
  Timer? _searchDebounce;
  Timer? _filtersDebounce;

  /// Le panneau latéral des filtres, ouvert par le bouton flottant sur
  /// grand écran.
  bool _filtersPanelOpen = false;

  /// La barre des filtres se voit-elle sous l'en-tête épinglé ? Tant que
  /// oui, le bouton flottant n'a rien à apporter et reste dehors.
  final _filterBar = FilterBarWatch();

  /// Le serveur relaie les demandes du compte chez OnyxHub (ADR-0073).
  bool _hasMyRequests = false;

  static const _searchDebounceDuration = Duration(milliseconds: 400);

  /// Largeur d'une cellule de la grille et densité de l'écran, relevées au
  /// dernier rendu : les affiches préchargées doivent être décodées à la
  /// taille où les cartes les dessinent, sinon elles tombent dans une autre
  /// entrée du cache mémoire.
  double? _cellWidth;
  double _devicePixelRatio = 1;

  late final MediaRequestsProvider _provider;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Le bouton flottant suit la barre des filtres.
    _filterBar.addListener(_onFilterBarChanged);
    _provider = context.read<MediaRequestsProvider>();
    _provider.onPagePrefetched = _warmPosters;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncDraftFromProvider(_provider);
      _provider.load();
      _checkMyRequests();
    });
  }

  Future<void> _checkMyRequests() async {
    try {
      final supported = await context.read<ApiClient>().supportsMyRequests();
      if (!mounted || !supported) return;
      setState(() => _hasMyRequests = true);
      // Le bandeau des demandes en cours et le compte du sélecteur.
      unawaited(_provider.refreshMine());
    } catch (_) {
      // Serveur muet : l'entrée « Mes demandes » reste cachée, l'onglet marche.
    }
  }

  void _syncDraftFromProvider(MediaRequestsProvider provider) {
    _draftType = provider.type;
    _draftFilters = provider.filters;
    _searchController.text = provider.query;
  }

  /// Les affiches d'une page préchargée, téléchargées et décodées avant
  /// qu'on l'atteigne : le lot s'affiche complet au lieu de se remplir carte
  /// par carte.
  void _warmPosters(List<RequestMediaItem> items) {
    final width = _cellWidth;
    if (!mounted || width == null) return;
    for (final item in items) {
      unawaited(AppNetworkImage.precache(
        cardPosterUrl(item.posterUrl),
        devicePixelRatio: _devicePixelRatio,
        decodeWidth: width,
      ));
    }
  }

  @override
  void dispose() {
    if (_provider.onPagePrefetched == _warmPosters) {
      _provider.onPagePrefetched = null;
    }
    _searchDebounce?.cancel();
    _filtersDebounce?.cancel();
    _searchController.dispose();
    _mineSearchController.dispose();
    _scrollController.dispose();
    _filterBar.dispose();
    super.dispose();
  }

  void _scheduleSearch() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, _runSearch);
  }

  Future<void> _runSearch() async {
    if (!mounted) return;
    final provider = context.read<MediaRequestsProvider>();
    final nextQuery = _searchController.text.trim();
    if (nextQuery == provider.query) return;
    await provider.load(
      query: _searchController.text,
    );
    if (mounted) setState(() {});
  }

  /// La barre des filtres est revenue sous l'en-tête : le panneau ouvert à
  /// côté fait double emploi avec elle, et se referme (il glisse et s'efface,
  /// `OnyxFilterDock`).
  void _onFilterBarChanged() {
    if (!mounted) return;
    setState(() {
      if (_filterBar.inView) _filtersPanelOpen = false;
    });
  }

  void _onScroll() {
    _filterBar.queueCheck();
    if (_scrollController.position.extentAfter < 900) {
      context.read<MediaRequestsProvider>().loadMore();
    }
  }

  /// Sur un grand écran, une page de résultats peut tenir sans débordement :
  /// aucun événement de défilement n'arrive alors jamais à [_onScroll]. On
  /// enchaîne donc les pages tant que la grille ne remplit pas la vue.
  void _fillViewportIfNeeded() {
    if (!mounted || !_scrollController.hasClients) return;
    final provider = context.read<MediaRequestsProvider>();
    if (provider.isLoading ||
        provider.isLoadingMore ||
        !provider.hasMore ||
        provider.errorMessage != null ||
        provider.items.isEmpty) {
      return;
    }
    if (_scrollController.position.extentAfter < 900) {
      provider.loadMore();
    }
  }

  Future<void> _reloadCatalog() async {
    final provider = context.read<MediaRequestsProvider>();
    await provider.load(
      type: _draftType,
      query: _searchController.text,
      filters: _draftFilters,
    );
    if (mounted) setState(() {});
  }

  /// Une capsule a changé : la rangée suit tout de suite, la grille au
  /// terme de [RequestsScreen.filtersDebounce], par le même chargement que
  /// l'ancien « Voir les résultats ».
  void _onFiltersChanged(RequestCatalogFilters filters) {
    setState(() => _draftFilters = filters);
    _filtersDebounce?.cancel();
    _filtersDebounce = Timer(RequestsScreen.filtersDebounce, () {
      if (mounted) _reloadCatalog();
    });
  }

  void _openAdvancedFilters() {
    RequestFiltersSheet.show(
      context,
      initial: _draftFilters,
      mediaType: _draftType,
      onApply: (filters) {
        setState(() => _draftFilters = filters);
        _reloadCatalog();
      },
    );
  }

  /// Le bouton flottant (hors TV) : la feuille du bas sur téléphone, le
  /// panneau latéral ailleurs. Chaque changement passe par le même
  /// [_onFiltersChanged] que les capsules.
  void _openFilters() {
    if (!AppLayout.isCompact(context)) {
      setState(() => _filtersPanelOpen = true);
      return;
    }
    RequestFiltersBottomSheet.show(
      context,
      initial: _draftFilters,
      mediaType: _draftType,
      onChanged: _onFiltersChanged,
    );
  }

  /// Le titre dit ce que montre la grille, comme sur OnyxHub.
  String _title(MediaRequestsProvider provider) {
    if (provider.query.isNotEmpty) {
      return tr('Résultats pour « {0} »', [provider.query]);
    }
    return switch (provider.type) {
      'movie' => tr('Films populaires'),
      'tv' => tr('Séries populaires'),
      // Hors téléviseur, « Demandes » est déjà le titre de la page : celui
      // de la grille dit ce qu'elle range.
      _ => TvMode.isTv ? tr('Demander') : tr('Populaires'),
    };
  }

  void _showView(RequestsView view) {
    setState(() => _view = view);
    // De retour au catalogue, le bandeau relit ce qui a bougé entre-temps.
    if (view == RequestsView.discover) unawaited(_provider.refreshMine());
  }

  Future<void> _openRequest(MyRequest request) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => RequestDetailScreen(item: request.toRequestItem())));
    if (mounted) unawaited(_provider.refreshMine());
  }

  /// L'en-tête des deux vues, hors téléviseur : la recherche y est celle de
  /// la vue montrée.
  Widget _buildHeader(MediaRequestsProvider provider,
          {bool showTitle = true}) =>
      RequestsHeader(
        showTitle: showTitle,
        view: _view,
        onViewChanged: _showView,
        showViews: _hasMyRequests,
        inFlight: provider.inFlight.length,
        search: _view == RequestsView.mine
            ? RequestSearchField(
                key: const ValueKey('mine-search'),
                controller: _mineSearchController,
                hint: tr('Rechercher dans les demandes…'),
                onChanged: () => setState(() {}),
              )
            : _buildSearchField(),
      );

  /// Tout ce qui restreint la grille sur une barre : le type, les capsules
  /// de filtres, le tri et l'affichage. Sur téléphone, les filtres sont dans
  /// le bouton flottant (ADR-0132) : il reste le type et l'affichage.
  Widget _buildToolbar(bool compact) {
    final typeSwitch = RequestTypeSwitch(
      selected: _draftType,
      onChanged: (type) {
        setState(() => _draftType = type);
        _reloadCatalog();
      },
    );
    final displayMenu = PosterGridDisplayMenu(compact: compact);
    if (compact) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [typeSwitch, displayMenu],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _oneBarFrom) {
          return RequestFilterBar(
            filters: _draftFilters,
            mediaType: _draftType,
            onChanged: _onFiltersChanged,
            leading: typeSwitch,
            trailing: displayMenu,
          );
        }
        // Trop étroit pour une seule barre (tablette, ou panneau des filtres
        // ouvert à côté) : le type et l'affichage, puis les capsules.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [typeSwitch, displayMenu],
            ),
            const SizedBox(height: 12),
            RequestFilterBar(
              filters: _draftFilters,
              mediaType: _draftType,
              onChanged: _onFiltersChanged,
            ),
          ],
        );
      },
    );
  }

  /// La largeur où le type, les cinq capsules, le tri et l'affichage tiennent
  /// sur une ligne sans se replier.
  static const double _oneBarFrom = 1180;

  /// L'en-tête d'un téléviseur : sélecteur de type à gauche, recherche au
  /// milieu, filtres avancés à droite, sur une seule ligne. Les deux flancs
  /// sont de même largeur (`Expanded`) pour que la recherche reste vraiment
  /// centrée. Quand le flanc gauche ne laisse plus la place au sélecteur, la
  /// recherche passe au-dessus.
  Widget _buildSearchAndTypeRow() {
    final typeSwitch = RequestTypeSwitch(
      selected: _draftType,
      onChanged: (type) {
        setState(() => _draftType = type);
        _reloadCatalog();
      },
    );
    // Sur un téléviseur, les filtres avancés prennent la place du menu
    // d'affichage (absent là-bas) : flottant au-dessus de la grille, le bouton
    // n'était sur la ligne d'aucune affiche, et la télécommande ne l'atteignait
    // jamais.
    final displayMenu = _filtersButton();
    return LayoutBuilder(
      builder: (context, constraints) {
        const searchWidth = 360.0;
        final sideWidth = (constraints.maxWidth - searchWidth) / 2;
        if (sideWidth >= RequestTypeSwitch.width + 16) {
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: typeSwitch,
                ),
              ),
              SizedBox(width: searchWidth, child: _buildSearchField()),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: displayMenu,
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _buildSearchField(),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [typeSwitch, displayMenu],
            ),
          ],
        );
      },
    );
  }

  Widget _filtersButton() => TextButton.icon(
        onPressed: _openAdvancedFilters,
        icon: const Icon(AppIcons.filters),
        label: Text(tr('Filtres avancés')),
      );

  Widget _buildSearchField() => RequestSearchField(
        controller: _searchController,
        hint: tr('Rechercher un film ou une série…'),
        onChanged: () {
          setState(() {});
          _scheduleSearch();
        },
        onSubmitted: () {
          _searchDebounce?.cancel();
          _runSearch();
        },
      );

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MediaRequestsProvider>();
    final horizontalPadding = AppLayout.pagePadding(context);
    final compact = AppLayout.isCompact(context);
    final tv = TvMode.isTv;
    final topInset = shellTabTopInset(context, embedded: widget.embedded);

    if (!tv && _view == RequestsView.mine) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 12 sous le sélecteur de vue : les boutons du compte ne se
            // collent plus à lui.
            Padding(
              padding: EdgeInsets.fromLTRB(
                  horizontalPadding, topInset, horizontalPadding, 12),
              child: _buildHeader(provider),
            ),
            Expanded(
              child: MyRequestsScreen(
                embedded: true,
                query: _mineSearchController.text,
                onChanged: _provider.refreshMine,
              ),
            ),
          ],
        ),
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fillViewportIfNeeded();
      _filterBar.check();
    });
    // L'avancement des téléchargements du compte, pour la pastille des
    // affiches qu'il a demandées.
    final progressOf = {
      for (final request in provider.inFlight)
        if (request.progress case final progress?)
          '${request.mediaType.name}:${request.tmdbId}': progress,
    };
    final showsInFlight = !tv &&
        _hasMyRequests &&
        provider.query.isEmpty &&
        provider.inFlight.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      // Le panneau ouvert a sa propre croix : le bouton se retire au lieu de
      // flotter par-dessus.
      // Sur grand écran, la barre des filtres est sous l'en-tête : le bouton
      // flottant n'entre que quand elle a défilé hors de vue, et ressort
      // quand elle revient. Sur téléphone en portrait, il est la seule entrée
      // des filtres (ADR-0132) et reste. Le panneau ouvert a sa propre croix :
      // le bouton se retire au lieu de flotter par-dessus.
      floatingActionButton: tv
          ? null
          : DropEntrance(
              shown: compact || (!_filterBar.inView && !_filtersPanelOpen),
              child: RequestFiltersFab(
                activeCount:
                    RequestFiltersBottomSheet.activeCount(_draftFilters),
                onPressed: _openFilters,
              ),
            ),
      body: _withFiltersPanel(PosterGridZoomRegion(
        // Hors téléviseur, l'en-tête reste en haut pendant le défilement :
        // la page commence sous la barre du shell ([topInset]) au lieu de
        // passer dessous, comme le calendrier, pour que l'en-tête épinglé
        // s'arrête au même endroit qu'au repos.
        child: Padding(
          padding: EdgeInsets.only(top: tv ? 0 : topInset),
          child: LayoutBuilder(
            builder: (context, constraints) => CustomScrollView(
              scrollCacheExtent: AppLayout.imageCacheExtent(context),
              controller: _scrollController,
              slivers: [
                if (tv)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, topInset, horizontalPadding, 20),
                      child: _buildTvHeader(provider, compact),
                    ),
                  )
                else
                  ..._pinnedHeader(
                    provider,
                    horizontalPadding: horizontalPadding,
                    width: constraints.maxWidth - horizontalPadding * 2,
                  ),
                if (!tv)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, 0, horizontalPadding, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showsInFlight) ...[
                            const SizedBox(height: 8),
                            // Le bandeau n'existe que s'il reste une demande
                            // en route : tant qu'on le voit, il se relit.
                            LiveRefresh(
                              onRefresh: _provider.refreshMine,
                              child: RequestsInFlightStrip(
                                requests: provider.inFlight,
                                onOpen: _openRequest,
                                onSeeAll: () => _showView(RequestsView.mine),
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],
                          KeyedSubtree(
                            key: _filterBar.barKey,
                            child: _buildToolbar(compact),
                          ),
                          const SizedBox(height: 24),
                          Semantics(
                            header: true,
                            child: Text(
                              _title(provider),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppType.headline,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (provider.isLoading)
                  const SliverFillRemaining(child: LoadingView())
                else if (provider.errorMessage != null &&
                    provider.items.isEmpty)
                  SliverFillRemaining(
                    child: ErrorStateView(
                        message: provider.errorMessage!,
                        onRetry: _reloadCatalog),
                  )
                else if (provider.items.isEmpty)
                  SliverFillRemaining(
                    child: EmptyStateView(
                      icon: AppIcons.search,
                      title: tr('Aucun média trouvé'),
                      message:
                          tr('Essayez une autre recherche ou un autre filtre.'),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        // Le bas dégage la dernière rangée du bouton flottant.
                        horizontalPadding,
                        8,
                        horizontalPadding,
                        SliverScrollEnd.extentOf(context, 96)),
                    sliver: SliverLayoutBuilder(
                      builder: (context, constraints) {
                        final grid = AppLayout.posterGridDelegate(
                          context,
                          constraints.crossAxisExtent,
                          compact: AppLayout.isCompact(context),
                          withMeta: false,
                        ) as SliverGridDelegateWithFixedCrossAxisCount;
                        final columns = grid.crossAxisCount;
                        _cellWidth = (constraints.crossAxisExtent -
                                grid.crossAxisSpacing * (columns - 1)) /
                            columns;
                        _devicePixelRatio =
                            MediaQuery.devicePixelRatioOf(context);
                        // La grille est recréée à chaque nouveau résultat (le
                        // chargement la remplace par LoadingView) : la cascade
                        // rejoue alors, et pas aux pages ajoutées en bas.
                        return StaggeredEntranceScope(
                          playKey: provider.type,
                          child: SliverGrid(
                            gridDelegate: grid,
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final item = provider.items[index];
                                return StaggeredEntrance(
                                  index: index,
                                  child: RequestMediaCard(
                                    item: item,
                                    labelledStatus: !tv,
                                    progress: progressOf[
                                        '${item.mediaType.name}:${item.id}'],
                                  ),
                                );
                              },
                              childCount: provider.items.length,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (provider.isLoadingMore)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      )),
    );
  }

  /// L'en-tête épinglé du catalogue : il reste en haut de la page pendant
  /// tout le défilement, sur un fond qui cache les affiches qui passent
  /// dessous. Quand il ne tient pas sur une ligne, le titre part au
  /// défilement et seuls le sélecteur et la recherche restent.
  List<Widget> _pinnedHeader(
    MediaRequestsProvider provider, {
    required double horizontalPadding,
    required double width,
  }) {
    final oneLine = RequestsHeader.fitsOneLine(width);
    return [
      if (!oneLine)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                horizontalPadding, 0, horizontalPadding, 14),
            child: RequestsHeader.titleOf(context),
          ),
        ),
      PinnedHeaderSliver(
        child: PinnedHeaderBackdrop(
          key: _filterBar.headerKey,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                horizontalPadding, 0, horizontalPadding, 16),
            child: _buildHeader(provider, showTitle: oneLine),
          ),
        ),
      ),
    ];
  }

  /// L'en-tête d'un téléviseur, resté tel quel : le titre de la grille,
  /// « Mes demandes » en bouton, puis la ligne du type et de la recherche. La
  /// télécommande y a ses repères, et le sélecteur de vue n'y est pas encore
  /// passé.
  Widget _buildTvHeader(MediaRequestsProvider provider, bool compact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(_title(provider),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: compact ? 26 : 32)),
            ),
            if (_hasMyRequests)
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const MyRequestsScreen())),
                icon: const Icon(AppIcons.request),
                label: Text(tr('Mes demandes')),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(tr('Recherchez et demandez de nouveaux films et séries'),
            style: TextStyle(color: AppColors.textSecondary)),
        const SizedBox(height: 20),
        _buildSearchAndTypeRow(),
        if (!provider.filters.isDefault) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              Chip(
                label: Text(tr('Filtres avancés actifs')),
                deleteIcon: const Icon(AppIcons.close, size: 16),
                onDeleted: () {
                  setState(() {
                    _draftFilters = RequestCatalogFilters.defaults;
                  });
                  _reloadCatalog();
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Le panneau latéral des filtres posé à droite de la page
  /// ([OnyxFilterDock] décide s'il la resserre ou passe par-dessus).
  Widget _withFiltersPanel(Widget page) {
    if (TvMode.isTv || AppLayout.isCompact(context)) return page;
    void close() => setState(() => _filtersPanelOpen = false);
    return OnyxFilterDock(
      top: shellTabTopInset(context, embedded: widget.embedded),
      onDismiss: close,
      page: page,
      panel: _filtersPanelOpen
          ? RequestFiltersSidePanel(
              filters: _draftFilters,
              mediaType: _draftType,
              onChanged: _onFiltersChanged,
              onClose: close,
            )
          : null,
    );
  }
}
