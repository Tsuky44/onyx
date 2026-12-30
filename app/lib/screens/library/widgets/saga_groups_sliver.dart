import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/media_detail_widgets.dart';
import '../../../widgets/global/poster_card.dart';
import '../../lists/widgets/list_section_header.dart';
import '../saga_journey.dart';
import 'saga_step_marker.dart';

/// Les affiches d'une saga : ses films, puis ce que l'assistant a ajouté
/// autour, rangés par catégories qui se replient comme celles d'une liste
/// (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche).
///
/// Les films forment un parcours : au-dessus de chaque affiche, une étape
/// numérotée, cochée en vert une fois le film vu (ADR
/// 2026-12-30-fytroz-le-parcours-d-une-saga). Les ajouts n'ont pas d'ordre : un
/// titre vu y porte la même coche, sur son affiche.
///
/// Sans ajout, une seule grille, sans en-tête : une saga n'a pas de catégories
/// tant qu'il n'y a que ses films.
class SagaGroupsSliver extends StatefulWidget {
  const SagaGroupsSliver({
    super.key,
    required this.journey,
    required this.library,
    required this.extras,
    required this.isRequested,
    required this.top,
  });

  /// Les films de la saga, et où en est le compte.
  final SagaJourney journey;

  /// De quoi dire ce qui est vu parmi les ajouts.
  final SagaLibrary library;
  final List<CollectionGroup> extras;

  /// Ce titre absent est-il déjà en route ?
  final bool Function(CatalogItem title) isRequested;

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

  @override
  Widget build(BuildContext context) {
    final steps = widget.journey.steps;
    if (widget.extras.isEmpty) return _journey(steps, top: widget.top);

    final library = widget.library;
    // Sur un téléviseur, l'en-tête ne se touche pas : un arrêt de plus par
    // catégorie ralentirait la télécommande.
    final folds = !TvScope.of(context);
    final padding = AppLayout.pagePadding(context);
    final groups = [
      CollectionGroup(
        name: tr('Les films de la saga'),
        titles: [for (final step in steps) step.item],
      ),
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
                watched: group.titles.where(library.isWatched).length,
                collapsed: _collapsed.contains(rank),
                onToggle: folds ? () => _toggle(rank) : null,
              ),
            ),
          ),
          if (!_collapsed.contains(rank))
            rank == 0
                ? _journey(steps, top: 12)
                : _grid(
                    count: group.titles.length,
                    top: 8,
                    itemBuilder: (index, _) => _around(group.titles[index]),
                  ),
        ],
      ],
    );
  }

  Widget _journey(List<SagaStep> steps, {required double top}) => _grid(
        count: steps.length,
        top: top,
        headExtent: SagaStepMarker.heightOf(context),
        itemBuilder: (index, grid) {
          final columns = grid.crossAxisCount;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SagaStepMarker(
                step: steps[index],
                number: index + 1,
                gap: grid.crossAxisSpacing,
                afterWatched: index > 0 && steps[index - 1].isWatched,
                linkedBefore: index % columns != 0,
                linkedAfter: index % columns != columns - 1 &&
                    index != steps.length - 1,
              ),
              Expanded(child: _film(steps[index])),
            ],
          );
        },
      );

  Widget _film(SagaStep step) => CatalogPosterCard(
        item: step.item,
        seen: step.isWatched,
        requested: widget.isRequested(step.item),
        progress: step.progress,
        overlays: [
          if (step.isCurrent) const Positioned.fill(child: _CurrentOutline()),
        ],
      );

  Widget _around(CatalogItem title) {
    final watched = widget.library.isWatched(title);
    return CatalogPosterCard(
      item: title,
      seen: watched,
      requested: widget.isRequested(title),
      progress: widget.library.startedCopy(title)?.percentWatched,
      overlays: [
        if (watched)
          Positioned(
            top: PosterCard.overlayInset,
            right: PosterCard.overlayInset,
            child: Semantics(
              label: tr('Vu'),
              child: const SagaWatchedDisc(),
            ),
          ),
      ],
    );
  }

  Widget _grid({
    required int count,
    required double top,
    required Widget Function(
            int index, SliverGridDelegateWithFixedCrossAxisCount grid)
        itemBuilder,
    double headExtent = 0,
  }) {
    return SliverPadding(
      padding: AppLayout.pageInsets(context, top: top, bottom: 28),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final grid = AppLayout.posterGridDelegate(
            context,
            constraints.crossAxisExtent,
            compact: AppLayout.isCompact(context),
            withMeta: false,
            headExtent: headExtent,
          );
          return SliverGrid(
            gridDelegate: grid,
            delegate: SliverChildBuilderDelegate(
              (context, index) => itemBuilder(index, grid),
              childCount: count,
            ),
          );
        },
      ),
    );
  }
}

/// Le contour bleu du film où l'on en est. Le focus de la télécommande, lui,
/// est blanc et soulève l'affiche : les deux se distinguent (ADR-0111).
class _CurrentOutline extends StatelessWidget {
  const _CurrentOutline();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(PosterCard.radius),
            border: Border.all(color: AppColors.accent, width: 3),
          ),
        ),
      );
}
