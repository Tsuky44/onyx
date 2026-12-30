import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../providers/library_provider.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/media_detail_widgets.dart';
import '../../lists/widgets/list_section_header.dart';

/// Les affiches d'une saga : ses films, puis ce que l'assistant a ajouté
/// autour, rangés par catégories qui se replient comme celles d'une liste
/// (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche).
///
/// Sans ajout, une seule grille, sans en-tête : une saga n'a pas de catégories
/// tant qu'il n'y a que ses films.
class SagaGroupsSliver extends StatefulWidget {
  const SagaGroupsSliver({
    super.key,
    required this.parts,
    required this.extras,
    required this.top,
  });

  final List<CatalogItem> parts;
  final List<CollectionGroup> extras;

  /// L'air au-dessus de la première grille.
  final double top;

  @override
  State<SagaGroupsSliver> createState() => _SagaGroupsSliverState();
}

class _SagaGroupsSliverState extends State<SagaGroupsSliver> {
  /// Les catégories repliées, par rang.
  final Set<int> _collapsed = {};

  void _toggle(int rank) => setState(() {
        if (!_collapsed.remove(rank)) _collapsed.add(rank);
      });

  static bool _isWatched(LibraryProvider library, CatalogItem item) {
    final id = item.localId ?? 0;
    if (id <= 0) return false;
    if (item.mediaType == MediaType.movie) {
      return library.movieItemFor(id)?.isFinished ?? false;
    }
    return library.shows.any((show) => show.id == id && show.isFullyWatched);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.extras.isEmpty) return _grid(widget.parts, top: widget.top);

    final library = context.watch<LibraryProvider>();
    // Sur un téléviseur, l'en-tête ne se touche pas : un arrêt de plus par
    // catégorie ralentirait la télécommande.
    final folds = !TvScope.of(context);
    final padding = AppLayout.pagePadding(context);
    final groups = [
      CollectionGroup(name: tr('Les films de la saga'), titles: widget.parts),
      ...widget.extras,
    ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: widget.top)),
        for (final (rank, group) in groups.indexed) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padding, 0, padding - 8, 0),
            sliver: SliverToBoxAdapter(
              child: ListSectionHeader(
                title:
                    group.name.isEmpty ? tr('Autour de la saga') : group.name,
                total: group.titles.length,
                watched: group.titles
                    .where((item) => _isWatched(library, item))
                    .length,
                collapsed: _collapsed.contains(rank),
                onToggle: folds ? () => _toggle(rank) : null,
              ),
            ),
          ),
          if (!_collapsed.contains(rank)) _grid(group.titles, top: 8),
        ],
      ],
    );
  }

  Widget _grid(List<CatalogItem> titles, {required double top}) {
    return SliverPadding(
      padding: AppLayout.pageInsets(context, top: top, bottom: 28),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) => SliverGrid(
          gridDelegate: AppLayout.posterGridDelegate(
            context,
            constraints.crossAxisExtent,
            compact: AppLayout.isCompact(context),
            withMeta: false,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) => CatalogPosterCard(item: titles[index]),
            childCount: titles.length,
          ),
        ),
      ),
    );
  }
}
