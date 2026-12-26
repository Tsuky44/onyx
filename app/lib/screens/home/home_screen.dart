import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../desktop_window.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/calendar_provider.dart';
import '../../providers/home_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/retro_provider.dart';
import '../../providers/tonight_provider.dart';
import '../../services/hero_series_preview.dart';
import '../../services/notices/notices.dart';
import '../../theme/app_colors.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import '../../utils/hero_slides.dart';
import '../../utils/on_screen.dart';
import '../../navigation/detail_flight.dart';
import '../../navigation/playback_launcher.dart';
import '../../utils/responsive.dart';
import '../../widgets/global/empty_state.dart';
import '../../widgets/global/interface_tour/tour_anchor.dart';
import '../../widgets/global/hero_carousel.dart';
import '../../widgets/global/live_progress_state.dart';
import '../../widgets/global/media_row.dart';
import '../../widgets/global/poster_launch_route.dart';
import '../../widgets/global/remote_playback_banner.dart';
import '../../widgets/global/watch_party_invite_banner.dart';
import '../../widgets/global/skeleton.dart';
import '../../widgets/global/hero_banner.dart' show HeroBanner;
import '../library/movie_detail_screen.dart';
import '../library/show_detail_screen.dart';
import '../retro/home/retro_hero_slide.dart';
import '../retro/home/retro_home_card.dart';
import '../retro/retro_screen.dart';
import '../setup/setup_launcher.dart';
import '../setup/widgets/setup_home_card.dart';
import 'home_calendar_row.dart';
import 'home_empty_view.dart';
import 'home_recent_rows.dart';
import 'home_tonight_card.dart';
import '../../l10n/tr.dart';
import '../../widgets/global/sliver_scroll_end.dart';

class HomeScreen extends StatefulWidget {
  final bool embedded;
  final VoidCallback? onNavigateToMovies;
  final VoidCallback? onNavigateToShows;

  /// « Tout voir » d'une rangée de bibliothèque : ouvre son onglet.
  final void Function(int libraryId)? onOpenLibrary;

  const HomeScreen({
    super.key,
    this.embedded = false,
    this.onNavigateToMovies,
    this.onNavigateToShows,
    this.onOpenLibrary,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with OnScreenState, LiveProgressState {
  HomeProvider? _homeProvider;
  final _scrollController = ScrollController();

  /// L'accueil n'était chargé qu'à l'ouverture de l'app : un téléphone sorti
  /// de veille gardait la rangée « Reprendre la lecture » d'avant, pendant que
  /// la série avançait sur un autre appareil. Il se relit à chaque retour à
  /// l'écran, et pendant qu'il reste affiché dès que la série avance ailleurs.
  /// Le tout premier chargement est celui d'`initState`.
  @override
  void onProgressChanged() {
    _homeProvider?.loadHome(silent: true);
    _loadTonight();
  }

  /// Les idées du soir changent de jour en jour, et quand un titre a été vu.
  void _loadTonight() =>
      Provider.of<TonightProvider?>(context, listen: false)?.load();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeProvider = Provider.of<HomeProvider>(context, listen: false);
      _homeProvider!.addListener(_onHomeProviderChanged);
      _homeProvider!.loadHome();
      Provider.of<LibraryProvider>(context, listen: false)
          .ensureCatalogLoaded();
      // Le Rétro de fin d'année : le menu du compte l'ouvre quand il est
      // visible (ADR 2026-11-26-tsuky-retro-annuel).
      Provider.of<RetroProvider?>(context, listen: false)?.load();
      // La rangée « Cette semaine » et l'onglet « À venir » (ADR
      // 2026-11-27-tsuky-calendrier-sorties-serveur).
      Provider.of<CalendarProvider?>(context, listen: false)?.ensureLoaded();
      _loadTonight();
      // Un serveur neuf ouvre l'assistant d'installation à son propriétaire
      // (ADR-0165).
      maybeOpenSetupWizard(context);
    });
  }

  @override
  void dispose() {
    _homeProvider?.removeListener(_onHomeProviderChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onHomeProviderChanged() {
    if (!mounted || _homeProvider == null) return;
    final completion = _homeProvider!.consumeCompletion();
    if (completion != null) {
      // Un travail de fond fini tout seul : la cloche en garde la trace.
      Notices.announce(completion.message, tone: NoticeTone.success);
      if (completion.refreshesLibrary) {
        final library = Provider.of<LibraryProvider>(context, listen: false);
        library.loadShows();
        library.loadMovies();
        // Une analyse suit souvent une bibliothèque ajoutée ou déplacée.
        library.loadLibraries();
        library.reloadOpenLibraries();
      }
    }
  }

  void _openMedia(BuildContext context, Media media) {
    if (media.type == MediaType.movie) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => MovieDetailScreen(movie: media)),
      );
    } else if (media.type == MediaType.show) {
      final library = Provider.of<LibraryProvider>(context, listen: false);
      final resolved = library.resolveCanonicalShow(media);
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ShowDetailScreen(show: resolved)),
      );
    }
  }

  void _openContinueWatchingDetails(
    BuildContext context,
    HomeMediaItem item, {
    LaunchOrigin? origin,
  }) {
    final target = item.detailMedia;
    if (target == null) return;
    // Pas de carte à mesurer ici, ce contexte est celui de l'accueil : sans
    // [origin], une route ordinaire.
    openMediaDetail(
      context,
      target,
      item: target.type == MediaType.movie ? item : null,
      origin: origin,
      measureCard: false,
    );
  }

  Future<void> _playMedia(
    BuildContext context,
    dynamic media, {
    LaunchOrigin? origin,
  }) async {
    await PlaybackLauncher.play(context, media, origin: origin);
    // L'épisode à suivre d'une série du bandeau vient de changer (ADR-0154).
    HeroSeriesPreviewCache.clear();
    if (!context.mounted) return;
    Provider.of<HomeProvider>(context, listen: false).loadHome(silent: true);
    _loadTonight();
  }

  /// Une série proposée ce soir s'ouvre sur sa fiche, qui lance le premier
  /// épisode : elle seule sait lequel.
  Future<void> _playIdea(BuildContext context, Media title) async {
    if (title.type != MediaType.show) return _playMedia(context, title);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ShowDetailScreen(show: title, autoPlay: true),
    ));
    _loadTonight();
  }

  void _onHeroPlay(BuildContext context, HeroSlide slide) {
    if (slide.continueItem != null) {
      _playMedia(context, slide.continueItem);
      return;
    }
    if (slide.media.type == MediaType.movie) {
      _playMedia(context, slide.media);
    } else if (slide.media.type == MediaType.show) {
      // L'épisode que le bandeau annonce (ADR-0154). Tant que le serveur ne
      // l'a pas dit, la fiche, comme avant.
      final next = HeroSeriesPreviewCache.peek(slide.media.id)?.next;
      if (next != null) {
        _playMedia(context, next);
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ShowDetailScreen(show: slide.media)),
      );
    }
  }

  void _onHeroInfo(BuildContext context, HeroSlide slide) {
    _openMedia(context, slide.media);
  }

  @override
  Widget build(BuildContext context) {
    final homeProvider = Provider.of<HomeProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    // Barre d'état + la barre du haut du téléphone (voir [MobileTopBar]),
    // ou hauteur de l'en-tête de verre sur grand écran / TV (voir [ShellDesktopHeader]).
    final headerInset = widget.embedded
        ? shellHeaderHeight(context)
        : MediaQuery.paddingOf(context).top + 56;
    final isTv = TvScope.of(context);
    // Un téléphone garde sa carte en bas de l'écran ; tous les autres
    // écrans ont la notification en haut à droite (ADR-0127).
    final isPhone = !isTv && AppLayout.isCompact(context);
    // Sur téléviseur, l'image du bandeau part du haut de l'écran, derrière
    // la pilule des onglets (ADR-0118) : la barre n'est plus une bande
    // opaque, et le texte du bandeau est calé en bas, loin d'elle. Sur
    // téléphone aussi (ADR-0144) : l'image monte sous l'heure et sous les
    // pièces de verre de la barre du haut, et le bandeau grandit d'autant
    // ([heroExtend]) pour que son texte et la suite de la page restent où
    // ils étaient.
    final heroUnderBar = isTv || !widget.embedded;
    final heroTop = heroUnderBar ? 0.0 : headerInset;
    final heroExtend = !isTv && !widget.embedded ? headerInset : 0.0;
    final data = homeProvider.homeData;
    final discovery = data == null
        ? const <Media>[]
        : _interleave(data.discoveryMovies, data.discoveryShows);
    final heroSlides = data != null
        ? buildHeroSlides(
            data,
            serverBaseUrl: authProvider.apiClient.baseUrl,
            userId: authProvider.currentUser?.id ?? 0,
          )
        : <HeroSlide>[];

    // Le Rétro de fin d'année (ADR 2026-11-26-tsuky-retro-annuel) : la
    // première diapo du carrousel tant qu'il n'a pas été ouvert, puis une
    // carte au-dessus de « Reprendre la lecture ». Rien hors saison, sous le
    // seuil, ou sur un serveur qui ne le connaît pas.
    final retro = Provider.of<RetroProvider?>(context);
    final retroStatus = retro?.status;
    final userName = authProvider.currentUser?.username ?? '';
    void openRetro() {
      final year = retroStatus?.year;
      if (year != null) RetroScreen.open(context, year);
    }

    final retroHero = retro != null && retroStatus != null && retro.showsHero
        ? (BuildContext context, bool autofocus) => RetroHeroSlide(
              status: retroStatus,
              report: retro.report,
              name: userName,
              serverBaseUrl: authProvider.apiClient.baseUrl,
              extendTop: heroExtend,
              autofocus: autofocus,
              onOpen: openRetro,
              onLater: retro.later,
            )
        : null;
    final hasHero = heroSlides.isNotEmpty || retroHero != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: homeProvider.isLoading
          ? HomeSkeleton(
              heroHeight: HeroBanner.heightFor(context) + heroExtend,
              topInset: heroTop,
            )
          : homeProvider.errorMessage != null
              ? ErrorStateView(
                  message: homeProvider.errorMessage!,
                  onRetry: () => homeProvider.loadHome(),
                )
              : Stack(
                  children: [
                    RefreshIndicator(
                      onRefresh: () => homeProvider.loadHome(),
                      color: AppColors.primary,
                      edgeOffset: headerInset,
                      child: CustomScrollView(
                        scrollCacheExtent: AppLayout.imageCacheExtent(context),
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          // Le carrousel commence derrière la barre du haut
                          // sur téléviseur et sur téléphone ([heroTop]) ; sur
                          // grand écran, sous l'en-tête de verre. Sans
                          // bandeau, le texte d'accueil passerait sous la
                          // barre : il garde sa marge.
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: hasHero ? heroTop : headerInset,
                            ),
                          ),
                          if (hasHero)
                            SliverToBoxAdapter(
                              child: HeroCarousel(
                                slides: heroSlides,
                                leading: retroHero,
                                onPlay: (slide) => _onHeroPlay(context, slide),
                                onInfo: (slide) => _onHeroInfo(context, slide),
                                extendTop: heroExtend,
                                // On a television the banner is where the
                                // remote starts. See below for why it is not
                                // the first row.
                                autofocusPlay: isTv,
                              ),
                            )
                          else
                            SliverToBoxAdapter(
                              child: SizedBox(
                                height: widget.embedded ? 120 : 200,
                                child: Center(
                                  child: Text(
                                    tr('Bienvenue sur Onyx'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                ),
                              ),
                            ),
                          if (data != null &&
                              data.continueWatching.isEmpty &&
                              data.recentMovies.isEmpty &&
                              data.recentShows.isEmpty)
                            SliverFillRemaining(
                              child: Consumer<LibraryProvider>(
                                builder: (context, library, _) => HomeEmptyView(
                                  libraries: library.librariesLoaded
                                      ? library.libraries
                                      : null,
                                  permissions: authProvider.permissions,
                                  homeProvider: homeProvider,
                                ),
                              ),
                            )
                          else ...[
                            const SliverToBoxAdapter(
                                child: SizedBox(height: 8)),
                            SliverToBoxAdapter(
                              child: SetupHomeCard(
                                canManage:
                                    authProvider.permissions.manageSettings,
                              ),
                            ),
                            if (retro != null &&
                                retroStatus != null &&
                                retro.showsCard)
                              SliverToBoxAdapter(
                                child: RetroHomeCard(
                                  status: retroStatus,
                                  report: retro.report,
                                  name: userName,
                                  serverBaseUrl: authProvider.apiClient.baseUrl,
                                  onOpen: openRetro,
                                ),
                              ),
                            if (data != null &&
                                data.continueWatching.isNotEmpty)
                              SliverToBoxAdapter(
                                child: TourTarget(
                                  anchor: TourAnchor.resume,
                                  child: MediaRow(
                                    title: tr('Reprendre la lecture'),
                                    items: data.continueWatching,
                                    isContinueWatching: true,
                                    // Never on a television, where taking the
                                    // focus also scrolls this row to the middle
                                    // of the screen — the banner the user has
                                    // not seen yet goes off the top, and the home
                                    // screen opens on a poster. The banner's play
                                    // button holds the focus there instead.
                                    autofocusFirstItem: !isTv,
                                    onItemTap: (item) =>
                                        _playMedia(context, item),
                                    onContinueWatchingPlay: (item, origin) =>
                                        _playMedia(context, item,
                                            origin: origin),
                                    onContinueWatchingTitleTap:
                                        (item, origin) =>
                                            _openContinueWatchingDetails(
                                      context,
                                      item,
                                      origin: origin,
                                    ),
                                    onContinueWatchingMarkWatched: (item) =>
                                        homeProvider
                                            .markContinueWatchingAsWatched(
                                                item),
                                    onContinueWatchingRemove: (item) =>
                                        homeProvider
                                            .hideContinueWatchingItem(item),
                                  ),
                                ),
                              ),
                            SliverToBoxAdapter(
                              child: HomeTonightCard(
                                onPlay: (title) => _playIdea(context, title),
                                onOpen: (title) => _openMedia(context, title),
                              ),
                            ),
                            const SliverToBoxAdapter(
                              child: HomeCalendarRow(),
                            ),
                            if (data != null)
                              ...homeRecentSlivers(
                                data: data,
                                isTv: isTv,
                                onOpenLibrary: widget.onOpenLibrary,
                                onSeeAllMovies: widget.onNavigateToMovies,
                                onSeeAllShows: widget.onNavigateToShows,
                              ),
                            if (data != null && discovery.isNotEmpty) ...[
                              const SliverToBoxAdapter(
                                  child: SizedBox(height: 32)),
                              // Le serveur tire ces titres au hasard dans la
                              // bibliothèque pour des rangées « découverte »
                              // que l'accueil n'affichait pas : seul le bandeau
                              // en piochait quelques-uns. Sans elle, l'accueil
                              // ne changeait qu'à l'ajout d'un fichier.
                              SliverToBoxAdapter(
                                child: MediaRow(
                                  title: tr('À découvrir'),
                                  items: discovery,
                                ),
                              ),
                            ],
                            const SliverScrollEnd(),
                          ],
                        ],
                      ),
                    ),
                    // Une notification en haut à droite, sous le compte : elle
                    // ne déplace rien. Sur téléviseur on reprend en
                    // maintenant lecture/pause. La Siri Remote a toujours
                    // cette touche ; les autres télécommandes pas toutes, ou
                    // ne savent pas la tenir, et la notification y prend
                    // aussi le focus, pour OK (ADR-0136). Une invitation à
                    // regarder ensemble s'empile dessous (ADR-0148).
                    if (!isPhone)
                      Positioned(
                        top: headerInset + 6,
                        right: AppLayout.pagePadding(context),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            RemotePlaybackBanner.notice(
                              hold: isTv,
                              selectable: isTv && !AppPlatform.isTvOS,
                              // Sur un ordinateur, le premier défilement
                              // la range dans la barre du haut.
                              scroll: _scrollController,
                            ),
                            const WatchPartyInviteBanner(),
                          ],
                        ),
                      ),
                    if (isPhone)
                      const Positioned(
                        left: 12,
                        right: 12,
                        bottom: 14,
                        child: SafeArea(
                          top: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Center(
                                child: WatchPartyInviteBanner(compact: true),
                              ),
                              Center(child: RemotePlaybackBanner()),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}

/// Films et séries en alternance, pour qu'une rangée ne soit pas faite de
/// vingt films puis de vingt séries.
List<Media> _interleave(List<Media> movies, List<Media> shows) {
  final merged = <Media>[];
  final length = movies.length > shows.length ? movies.length : shows.length;
  for (var i = 0; i < length; i++) {
    if (i < movies.length) merged.add(movies[i]);
    if (i < shows.length) merged.add(shows[i]);
  }
  return merged;
}
