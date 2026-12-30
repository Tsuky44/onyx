import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/home_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/media_requests_provider.dart';
import '../../providers/watch_lists_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../utils/poster_url.dart';
import '../../utils/responsive.dart';
import '../../widgets/global/app_network_image.dart';
import '../../widgets/global/overlay_back_button.dart';
import '../../widgets/global/poster_grid_zoom_region.dart';
import '../../widgets/global/poster_grid_display_menu.dart';
import '../../theme/app_type.dart';
import '../../l10n/tr.dart';
import '../player/widgets/onyx/onyx_capsule_button.dart';
import '../requests/request_availability.dart';
import 'saga_assistant.dart';
import 'saga_journey.dart';
import 'saga_request.dart';
import 'saga_request_action.dart';
import 'widgets/saga_assistant_bar.dart';
import 'widgets/saga_groups_sliver.dart';
import 'widgets/saga_progress_bar.dart';
import 'widgets/saga_resume_button.dart';

class CollectionScreen extends StatefulWidget {
  final int collectionId;
  final String? initialName;
  final String? initialBackdropUrl;

  const CollectionScreen({
    super.key,
    required this.collectionId,
    this.initialName,
    this.initialBackdropUrl,
  });

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  CollectionDetails? _collection;
  bool _loading = true;
  bool _failed = false;

  /// Ce que l'assistant ajoute autour de la saga.
  late final SagaAssistant _assistant;

  /// Demander d'un coup ce que le serveur n'a pas.
  late final SagaRequest _request;

  @override
  void initState() {
    super.initState();
    _assistant = SagaAssistant(
      collectionId: widget.collectionId,
      provider: context.read<WatchListsProvider>(),
    )..addListener(_refresh);
    _request = SagaRequest(
      collectionId: widget.collectionId,
      api: context.read<AuthProvider>().apiClient,
    )..addListener(_refresh);
    _load();
    // Ce qui est vu se compte dans la bibliothèque.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<LibraryProvider>().ensureCatalogLoaded();
      if (!context.read<AuthProvider>().permissions.requestMedia) return;
      _request.start();
      // Ce que le compte a déjà demandé n'est plus à demander.
      context.read<MediaRequestsProvider>().refreshMine();
    });
  }

  @override
  void dispose() {
    _assistant.dispose();
    _request.dispose();
    super.dispose();
  }

  /// Des catégories ajoutées, des titres demandés : la page les relit.
  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final api = Provider.of<AuthProvider>(context, listen: false).apiClient;
      final collection = await api.getCollectionDetails(widget.collectionId);
      if (!mounted) return;
      setState(() {
        _collection = collection;
        _loading = false;
      });
      await _assistant.start(collection.extras);
    } catch (error) {
      debugPrint('CollectionScreen: collection unavailable: $error');
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final ownedCount = collection?.parts.where((p) => p.isOwned).length ?? 0;
    final catalog = context.watch<LibraryProvider>();
    final home = context.watch<HomeProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: PosterGridZoomRegion(
        child: CustomScrollView(
          scrollCacheExtent: AppLayout.imageCacheExtent(context),
          slivers: [
            SliverToBoxAdapter(
              child: _CollectionHeader(
                name: collection?.name ?? widget.initialName ?? '',
                overview: collection?.overview,
                backdropUrl:
                    collection?.backdropUrl ?? widget.initialBackdropUrl,
                partsCount: collection?.parts.length ?? 0,
                ownedCount: ownedCount,
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(64),
                  child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2.5)),
                ),
              )
            else if (_failed || collection == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(64),
                  child: Center(
                    child: Text(
                      tr('Impossible de charger cette saga.'),
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                ),
              )
            else ...[
              ..._content(context, collection, catalog, home),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          ],
        ),
      ),
    );
  }

  /// Où en est le compte, de quoi reprendre, puis les affiches.
  List<Widget> _content(BuildContext context, CollectionDetails collection,
      LibraryProvider catalog, HomeProvider home) {
    final library = SagaLibrary(
      movies: catalog.movies,
      shows: catalog.shows,
      titles: [
        ...collection.parts,
        for (final group in _assistant.groups) ...group.titles,
      ],
    );
    final journey = SagaJourney.of(
      parts: collection.parts,
      library: library,
      continueWatching: home.homeData?.continueWatching ?? const [],
    );
    final resume = journey.resume;
    final mine = context.watch<MediaRequestsProvider>().mine;
    bool isRequested(CatalogItem title) => _request.isAsked(title, mine);
    bool toRequest(CatalogItem title) =>
        !title.isOwned && title.tmdbId > 0 && !isRequested(title);
    final films = collection.parts.where(toRequest).length;
    final extras = {
      for (final group in _assistant.groups)
        for (final title in group.titles)
          if (toRequest(title)) (title.mediaType, title.tmdbId),
    }.length;
    final canRequest = _request.supported &&
        films + extras > 0 &&
        canRequestMedia(context, listen: true);
    return [
      SliverPadding(
        padding: AppLayout.pageInsets(context),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (journey.hasProgress) ...[
                SagaProgressBar(journey: journey),
                const SizedBox(height: 20),
              ],
              SagaAssistantBar(
                assistant: _assistant,
                leading: [
                  if (resume != null) SagaResumeButton(film: resume),
                  if (canRequest)
                    OnyxCapsuleButton(
                      label: tr('Tout demander'),
                      icon: AppIcons.request,
                      busy: _request.busy,
                      onPressed: () => requestSaga(
                        this.context,
                        request: _request,
                        name: collection.name,
                        films: films,
                        extras: extras,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SliverPosterGridDisplayBar(),
      SagaGroupsSliver(
        journey: journey,
        library: library,
        extras: _assistant.groups,
        isRequested: isRequested,
        // La barre de l'affichage apporte déjà l'air au-dessus.
        top: PosterGridDisplayMenu.availableIn(context) ? 0 : 28,
      ),
    ];
  }
}

class _CollectionHeader extends StatelessWidget {
  final String name;
  final String? overview;
  final String? backdropUrl;
  final int partsCount;
  final int ownedCount;
  final VoidCallback onBack;

  const _CollectionHeader({
    required this.name,
    required this.overview,
    required this.backdropUrl,
    required this.partsCount,
    required this.ownedCount,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 380,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AppNetworkImage(
            url: backdropImageUrl(backdropUrl),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            decodeWidth: MediaQuery.sizeOf(context).width,
            placeholder: const ColoredBox(color: AppColors.surface),
            errorWidget: const ColoredBox(color: AppColors.surface),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, AppColors.background],
                stops: [0.25, 1.0],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  AppColors.background.withValues(alpha: 0.85),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.8],
              ),
            ),
          ),
          Positioned(
            left: AppLayout.pagePadding(context),
            right: AppLayout.pagePadding(context),
            bottom: 32,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Saga').toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.footnote,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  name,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                ),
                if (partsCount > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${trPlural(partsCount, '{0} film', '{0} films')}'
                    '${ownedCount > 0 ? ' · ${tr('{0} dans ta bibliothèque', [ownedCount])}' : ''}',
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: AppType.body),
                  ),
                ],
                if (overview != null && overview!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Text(
                      overview!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppType.body,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            top: 4,
            left: AppLayout.pagePadding(context) - OverlayBackButton.discInset,
            child: OverlayBackButton(onPressed: onBack),
          ),
        ],
      ),
    );
  }
}
