import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/watch_list.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/app_platform.dart';
import '../../../utils/poster_url.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/poster_card.dart';
import '../../player/widgets/onyx/onyx_chrome_theme.dart';
import '../list_detail_view.dart';
import 'list_section_header.dart';

/// Ce que la grille rend à l'écran pendant qu'on range la liste : les
/// commandes des catégories et les titres qu'on glisse.
@immutable
class ListOrganizer {
  const ListOrganizer({
    required this.onMoveSection,
    required this.onRenameSection,
    required this.onDeleteSection,
    required this.onDrop,
    required this.onDragMove,
    required this.onDragEnd,
  });

  /// Monte (-1) ou descend (+1) une catégorie d'un cran.
  final void Function(WatchListSection section, int delta) onMoveSection;
  final ValueChanged<WatchListSection> onRenameSection;
  final ValueChanged<WatchListGroup> onDeleteSection;

  /// Le titre [itemId] est lâché dans la catégorie [sectionId] (0 : hors
  /// catégorie), sur [targetId] dont il prend la place, ou à la fin sans lui.
  final void Function(int itemId, int sectionId, {int? targetId}) onDrop;

  /// Le doigt ou la souris qui tient un titre, pour faire défiler la page
  /// quand il approche d'un bord.
  final ValueChanged<Offset> onDragMove;
  final VoidCallback onDragEnd;
}

/// Les titres d'une liste rangés sous ses catégories : un en-tête et une
/// grille d'affiches par [WatchListGroup]. Une liste sans catégorie
/// ([showHeaders] faux) est la grille seule.
///
/// Avec [organizer], la liste se range : chaque en-tête porte ses commandes,
/// chaque affiche se glisse sur une autre (elle prend sa place) ou sur un
/// en-tête (elle va à la fin de la catégorie).
class ListSectionsSliver extends StatelessWidget {
  const ListSectionsSliver({
    super.key,
    required this.groups,
    required this.showHeaders,
    required this.collapsed,
    required this.onToggle,
    required this.cardBuilder,
    required this.bottomInset,
    this.organizer,
  });

  final List<WatchListGroup> groups;
  final bool showHeaders;

  /// Les catégories repliées, par identifiant (0 : hors catégorie).
  final Set<int> collapsed;

  /// Replie ou déplie une catégorie ; null là où l'en-tête ne se touche pas
  /// (un téléviseur).
  final ValueChanged<int>? onToggle;

  final Widget Function(BuildContext context, WatchListItem item,
      {required bool autofocus}) cardBuilder;

  /// L'espace sous la dernière rangée : la barre de sélection y flotte.
  final double bottomInset;
  final ListOrganizer? organizer;

  @override
  Widget build(BuildContext context) {
    final padding = AppLayout.pagePadding(context);
    final organizer = this.organizer;
    final sections = [
      for (final g in groups)
        if (g.section != null) g.section!
    ];
    // La première affiche visible prend le focus d'un téléviseur.
    final firstOpen = groups
        .where((g) =>
            g.items.isNotEmpty &&
            !(showHeaders && collapsed.contains(g.sectionId)))
        .firstOrNull;

    final slivers = <Widget>[];
    for (final group in groups) {
      final section = group.section;
      final folded = showHeaders && collapsed.contains(group.sectionId);
      if (showHeaders) {
        final index = section == null ? -1 : sections.indexOf(section);
        final header = ListSectionHeader(
          title: section?.name ?? tr('Sans catégorie'),
          total: group.total,
          watched: group.watched,
          collapsed: folded,
          onToggle: onToggle == null ? null : () => onToggle!(group.sectionId),
          controls: organizer == null
              ? null
              : ListSectionControls(
                  onMoveUp: section != null && index > 0
                      ? () => organizer.onMoveSection(section, -1)
                      : null,
                  onMoveDown: section != null && index < sections.length - 1
                      ? () => organizer.onMoveSection(section, 1)
                      : null,
                  onRename: section == null
                      ? null
                      : () => organizer.onRenameSection(section),
                  onDelete: section == null
                      ? null
                      : () => organizer.onDeleteSection(group),
                ),
        );
        slivers.add(SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 12, padding - 8, 0),
          sliver: SliverToBoxAdapter(
            child: organizer == null
                ? header
                : _DropZone(
                    onDrop: (id) => organizer.onDrop(id, group.sectionId),
                    builder: (hovered) => ListSectionHeader(
                      title: header.title,
                      total: header.total,
                      watched: header.watched,
                      collapsed: header.collapsed,
                      onToggle: header.onToggle,
                      controls: header.controls,
                      highlighted: hovered,
                    ),
                  ),
          ),
        ));
      }
      if (folded) continue;
      if (group.items.isEmpty) {
        if (!showHeaders) continue;
        slivers.add(SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 4, padding, 12),
          sliver: SliverToBoxAdapter(
            child: organizer == null
                ? const _EmptySection(hovered: false, organizing: false)
                : _DropZone(
                    onDrop: (id) => organizer.onDrop(id, group.sectionId),
                    builder: (hovered) =>
                        _EmptySection(hovered: hovered, organizing: true),
                  ),
          ),
        ));
        continue;
      }
      slivers.add(SliverPadding(
        padding: EdgeInsets.fromLTRB(padding, 8, padding, showHeaders ? 16 : 0),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) => SliverGrid(
            gridDelegate: AppLayout.posterGridDelegate(
              context,
              constraints.crossAxisExtent,
              compact: AppLayout.isCompact(context),
              withMeta: false,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = group.items[index];
                final card = cardBuilder(
                  context,
                  item,
                  autofocus: identical(group, firstOpen) && index == 0,
                );
                if (organizer == null) {
                  return KeyedSubtree(key: ValueKey(item.id), child: card);
                }
                return _DraggableTile(
                  key: ValueKey(item.id),
                  item: item,
                  organizer: organizer,
                  sectionId: group.sectionId,
                  index: index,
                  siblings: [for (final i in group.items) i.id],
                  child: card,
                );
              },
              childCount: group.items.length,
            ),
          ),
        ),
      ));
    }
    slivers.add(SliverToBoxAdapter(child: SizedBox(height: bottomInset)));
    return SliverMainAxisGroup(slivers: slivers);
  }
}

/// Une catégorie sans titre : celui qui range la liste voit où lâcher, celui
/// qui la lit qu'elle attend encore ses titres.
class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.hovered, required this.organizing});

  final bool hovered;
  final bool organizing;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: hovered ? AppColors.surfaceHover : AppColors.surface,
        borderRadius: BorderRadius.circular(PosterCard.radius),
        border: Border.all(
            color: hovered ? AppColors.focus : AppColors.border,
            width: hovered ? 2 : 1),
      ),
      child: Text(
        organizing
            ? tr('Glissez un titre ici, ou rangez-le depuis son menu')
            : tr('Aucun titre dans cette catégorie'),
        textAlign: TextAlign.center,
        style: const TextStyle(
            color: AppColors.textSecondary, fontSize: AppType.subhead),
      ),
    );
  }
}

/// Un endroit où lâcher un titre glissé : il dit à [builder] quand un titre
/// le survole.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.onDrop, required this.builder});

  final ValueChanged<int> onDrop;
  final Widget Function(bool hovered) builder;

  @override
  Widget build(BuildContext context) {
    return DragTarget<int>(
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, candidates, _) => builder(candidates.isNotEmpty),
    );
  }
}

/// Une affiche qu'on saisit pour la ranger : à la souris dès qu'on la tire, au
/// doigt après un appui long, pour que la page défile encore sous le pouce.
/// Lâchée sur une autre affiche, elle prend sa place.
class _DraggableTile extends StatelessWidget {
  const _DraggableTile({
    super.key,
    required this.item,
    required this.organizer,
    required this.sectionId,
    required this.index,
    required this.siblings,
    required this.child,
  });

  final WatchListItem item;
  final ListOrganizer organizer;
  final int sectionId;

  /// La place de l'affiche dans sa catégorie, et les titres de celle-ci dans
  /// l'ordre : de quoi dire de quel côté une affiche glissée se posera.
  final int index;
  final List<int> siblings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final baseUrl = context.read<ApiClient>().baseUrl;
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final feedback = _DragFeedback(
        size: size,
        url: cardPosterUrl(item.posterUrl, serverBaseUrl: baseUrl),
        title: item.title,
      );
      final resting = DragTarget<int>(
        onWillAcceptWithDetails: (details) => details.data != item.id,
        onAcceptWithDetails: (details) =>
            organizer.onDrop(details.data, sectionId, targetId: item.id),
        builder: (context, candidates, _) => Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            child,
            // Le filet dit où l'affiche glissée va se poser : derrière
            // celle-ci quand elle vient de plus haut dans la catégorie,
            // devant sinon.
            if (candidates.isNotEmpty)
              Positioned(
                left: dropLandsAfter(siblings.indexOf(candidates.first!), index)
                    ? null
                    : -5,
                right:
                    dropLandsAfter(siblings.indexOf(candidates.first!), index)
                        ? -5
                        : null,
                top: 0,
                bottom: 0,
                width: 3,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.focus,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
      void onUpdate(DragUpdateDetails d) =>
          organizer.onDragMove(d.globalPosition);
      void onEnd(DraggableDetails _) => organizer.onDragEnd();
      void onCancel(Velocity _, Offset __) => organizer.onDragEnd();
      final ghost = Opacity(opacity: 0.25, child: child);
      // Au doigt, l'appui long : un glissé immédiat prendrait le défilement de
      // la page.
      if (AppPlatform.isMobile) {
        return LongPressDraggable<int>(
          data: item.id,
          feedback: feedback,
          childWhenDragging: ghost,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragUpdate: onUpdate,
          onDragEnd: onEnd,
          onDraggableCanceled: onCancel,
          child: resting,
        );
      }
      return Draggable<int>(
        data: item.id,
        feedback: feedback,
        childWhenDragging: ghost,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragUpdate: onUpdate,
        onDragEnd: onEnd,
        onDraggableCanceled: onCancel,
        child: resting,
      );
    });
  }
}

/// L'affiche sous le doigt pendant qu'on la glisse : la même, un peu plus
/// petite et levée par son ombre, pour qu'on voie où elle va se poser.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({
    required this.size,
    required this.url,
    required this.title,
  });

  final Size size;
  final String? url;
  final String title;

  static const double _scale = 0.8;

  @override
  Widget build(BuildContext context) {
    final width = size.width * _scale;
    final height = size.height * _scale;
    return Transform.translate(
      // Centrée sous le pointeur plutôt que pendue à son coin.
      offset: Offset(-width / 2, -height / 2),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PosterCard.radius),
          boxShadow: const [
            BoxShadow(
              color: OnyxChromeTheme.glassShadow,
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(PosterCard.radius),
          child: url == null
              ? ColoredBox(
                  color: AppColors.surfaceHover,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(title,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: AppType.footnote,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none)),
                    ),
                  ),
                )
              : AppNetworkImage(
                  url: url,
                  fit: BoxFit.cover,
                  decodeWidth: width,
                  placeholder: const ColoredBox(color: AppColors.surfaceHover),
                  errorWidget: const ColoredBox(color: AppColors.surfaceHover),
                ),
        ),
      ),
    );
  }
}
