import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/watch_list.dart';
import '../../../services/api_client.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/poster_url.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/poster_card.dart';
import '../hooks/layout_shift.dart';
import '../hooks/list_drag_board.dart';
import '../list_detail_view.dart';
import '../list_drop_target.dart';
import 'list_drag_tile.dart';
import 'list_section_header.dart';

/// Ce que la grille rend à l'écran pendant qu'on range la liste : le plateau
/// qui suit le titre glissé, et les commandes des catégories.
@immutable
class ListOrganizer {
  const ListOrganizer({
    required this.board,
    required this.shift,
    required this.editingSectionId,
    required this.onMoveSection,
    required this.onRenameSection,
    required this.onNameSubmitted,
    required this.onDeleteSection,
    required this.onNewSection,
    required this.onDragMove,
    required this.onDragEnd,
  });

  final ListDragBoard board;
  final LayoutShift shift;

  /// La catégorie dont on écrit le nom dans son en-tête, ou null.
  final int? editingSectionId;

  /// Monte (-1) ou descend (+1) une catégorie d'un cran.
  final void Function(WatchListSection section, int delta) onMoveSection;

  /// Ouvre le nom d'une catégorie à la saisie, dans son en-tête.
  final ValueChanged<WatchListSection> onRenameSection;

  /// Le nom saisi, ou null quand on renonce.
  final void Function(WatchListSection section, String? name) onNameSubmitted;
  final ValueChanged<WatchListGroup> onDeleteSection;
  final VoidCallback onNewSection;

  /// Le doigt ou la souris qui tient un titre, pour suivre la cible et faire
  /// défiler la page quand il approche d'un bord.
  final ValueChanged<Offset> onDragMove;

  /// Le titre [itemId] est lâché ; [from] est le coin de l'affiche à cet
  /// instant, d'où elle rejoint sa place.
  final void Function(int itemId, Offset from) onDragEnd;
}

/// Les titres d'une liste rangés sous ses catégories : un en-tête et une
/// grille d'affiches par [WatchListGroup]. Une liste sans catégorie
/// ([showHeaders] faux) est la grille seule.
///
/// Avec [organizer], la liste se range. Chaque catégorie devient un bac : un
/// titre lâché n'importe où dedans y tombe, à la fin, ou entre deux affiches
/// quand on l'y pose. « Sans catégorie » ferme la page, pour sortir un titre
/// de la sienne, et une bande « Nouvelle catégorie » en ouvre une.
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

  /// Ce dont le bac d'une catégorie déborde de la grille, de chaque côté.
  static const double _binInset = 12;

  @override
  Widget build(BuildContext context) {
    final padding = AppLayout.pagePadding(context);
    final organizer = this.organizer;
    final compact = AppLayout.isCompact(context);
    final gap = compact
        ? AppLayout.posterGridCompactCrossSpacing
        : AppLayout.posterGridCrossSpacing;
    final sections = [
      for (final g in groups)
        if (g.section != null) g.section!
    ];
    organizer?.board.layout(groups, headers: showHeaders);
    // La première affiche visible prend le focus d'un téléviseur.
    final firstOpen = groups
        .where((g) =>
            g.items.isNotEmpty &&
            !(showHeaders && collapsed.contains(g.sectionId)))
        .firstOrNull;

    Widget grid(WatchListGroup group, EdgeInsets padding) => SliverPadding(
          padding: padding,
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) => SliverGrid(
              gridDelegate: AppLayout.posterGridDelegate(
                context,
                constraints.crossAxisExtent,
                compact: compact,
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
                  return ListDragTile(
                    key: ValueKey(item.id),
                    itemId: item.id,
                    title: item.fullTitle,
                    posterUrl: cardPosterUrl(item.posterUrl,
                        serverBaseUrl: context.read<ApiClient>().baseUrl),
                    board: organizer.board,
                    shift: organizer.shift,
                    gap: gap,
                    onDragMove: organizer.onDragMove,
                    onDragEnd: organizer.onDragEnd,
                    child: card,
                  );
                },
                childCount: group.items.length,
                // Qui range la liste : l'affiche se peint elle-même, pour
                // savoir quand la mise en page la déplace ([ShiftedBox]), et
                // garde sa propre couche à l'intérieur.
                addRepaintBoundaries: organizer == null,
              ),
            ),
          ),
        );

    final slivers = <Widget>[];
    void addNewSection() {
      if (organizer == null) return;
      slivers.add(SliverPadding(
        padding:
            EdgeInsets.fromLTRB(padding - _binInset, 6, padding - _binInset, 6),
        sliver: SliverToBoxAdapter(
          child: ShiftedBox(
            id: 'new-section',
            shift: organizer.shift,
            child: _NewSectionStrip(
              board: organizer.board,
              onPressed: organizer.onNewSection,
            ),
          ),
        ),
      ));
    }

    // La bande « Nouvelle catégorie » suit la dernière catégorie : c'est là
    // que la nouvelle se rangera. Sans catégorie encore, elle ouvre la page.
    if (sections.isEmpty) addNewSection();
    for (final group in groups) {
      final section = group.section;
      if (section == null && sections.isNotEmpty) addNewSection();
      final folded = showHeaders && collapsed.contains(group.sectionId);
      if (!showHeaders) {
        if (group.items.isNotEmpty) {
          slivers.add(grid(group, EdgeInsets.fromLTRB(padding, 8, padding, 0)));
        }
        continue;
      }
      final index = section == null ? -1 : sections.indexOf(section);
      final title = section?.name ?? tr('Sans catégorie');
      final toggle = onToggle == null ? null : () => onToggle!(group.sectionId);
      if (organizer == null) {
        slivers.add(SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 12, padding - 8, 0),
          sliver: SliverToBoxAdapter(
            child: ListSectionHeader(
              title: title,
              total: group.total,
              watched: group.watched,
              collapsed: folded,
              onToggle: toggle,
            ),
          ),
        ));
        if (folded) continue;
        slivers.add(group.items.isEmpty
            ? SliverPadding(
                padding: EdgeInsets.fromLTRB(padding, 4, padding, 12),
                sliver: SliverToBoxAdapter(
                  child: _EmptySection(
                      text: tr('Aucun titre dans cette catégorie')),
                ),
              )
            : grid(group, EdgeInsets.fromLTRB(padding, 8, padding, 16)));
        continue;
      }
      final header = ShiftedBox(
        id: 'section-${group.sectionId}',
        shift: organizer.shift,
        child: _ZoneMark(
          board: organizer.board,
          sectionId: group.sectionId,
          child: ListSectionHeader(
            title: title,
            total: group.total,
            watched: group.watched,
            collapsed: folded,
            onToggle: toggle,
            editing:
                section != null && organizer.editingSectionId == section.id,
            onNameSubmitted: section == null
                ? null
                : (name) => organizer.onNameSubmitted(section, name),
            controls: ListSectionControls(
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
          ),
        ),
      );
      slivers.add(SliverPadding(
        key: ValueKey('bin-${group.sectionId}'),
        padding:
            EdgeInsets.fromLTRB(padding - _binInset, 6, padding - _binInset, 6),
        sliver: _Bin(
          board: organizer.board,
          sectionId: group.sectionId,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(_binInset, 4, 4, 0),
              sliver: SliverToBoxAdapter(child: header),
            ),
            if (folded)
              const SliverToBoxAdapter(child: SizedBox(height: 4))
            else if (group.items.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(_binInset, 4, _binInset, 12),
                sliver: SliverToBoxAdapter(
                  child: _EmptySection(
                    text: section == null
                        ? tr('Glissez ici un titre pour le sortir de sa '
                            'catégorie')
                        : tr('Glissez un titre ici'),
                  ),
                ),
              )
            else
              grid(group,
                  const EdgeInsets.fromLTRB(_binInset, 8, _binInset, 14)),
          ],
        ),
      ));
    }
    slivers.add(SliverToBoxAdapter(child: SizedBox(height: bottomInset)));
    return SliverMainAxisGroup(slivers: slivers);
  }
}

/// Le bac d'une catégorie qu'on range : son en-tête et ses affiches dans un
/// même cadre, qui s'allume quand le titre glissé y tomberait. On vise la
/// catégorie, pas une affiche.
class _Bin extends StatelessWidget {
  const _Bin({
    required this.board,
    required this.sectionId,
    required this.slivers,
  });

  final ListDragBoard board;
  final int sectionId;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    final content = SliverMainAxisGroup(slivers: slivers);
    return ValueListenableBuilder<ListDropTarget?>(
      valueListenable: board.target,
      builder: (context, target, _) {
        final aimed = target != null &&
            !target.newSection &&
            target.sectionId == sectionId;
        return DecoratedSliver(
          decoration: BoxDecoration(
            color: aimed
                ? AppColors.surfaceHover.withValues(alpha: 0.55)
                : AppColors.surface.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: aimed ? AppColors.focus : AppColors.border,
              width: aimed ? 1.5 : 1,
            ),
          ),
          sliver: content,
        );
      },
    );
  }
}

/// Dit au plateau où est l'en-tête d'une catégorie : c'est lui qui marque le
/// haut de son bac.
class _ZoneMark extends StatefulWidget {
  const _ZoneMark({
    required this.board,
    required this.sectionId,
    required this.child,
  });

  final ListDragBoard board;
  final int sectionId;
  final Widget child;

  @override
  State<_ZoneMark> createState() => _ZoneMarkState();
}

class _ZoneMarkState extends State<_ZoneMark> {
  @override
  void initState() {
    super.initState();
    widget.board.addZone(widget.sectionId, context);
  }

  @override
  void didUpdateWidget(_ZoneMark old) {
    super.didUpdateWidget(old);
    if (old.sectionId != widget.sectionId || old.board != widget.board) {
      old.board.removeZone(old.sectionId, context);
      widget.board.addZone(widget.sectionId, context);
    }
  }

  @override
  void dispose() {
    widget.board.removeZone(widget.sectionId, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Une catégorie sans titre : celui qui range la liste voit où lâcher, celui
/// qui la lit qu'elle attend encore ses titres.
class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(PosterCard.radius),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
            color: AppColors.textSecondary, fontSize: AppType.subhead),
      ),
    );
  }
}

/// La bande « Nouvelle catégorie » : un appui en ouvre une, un titre lâché
/// dessus l'ouvre et s'y range. Elle s'allume quand le titre glissé la vise.
class _NewSectionStrip extends StatefulWidget {
  const _NewSectionStrip({required this.board, required this.onPressed});

  final ListDragBoard board;
  final VoidCallback onPressed;

  @override
  State<_NewSectionStrip> createState() => _NewSectionStripState();
}

class _NewSectionStripState extends State<_NewSectionStrip> {
  @override
  void initState() {
    super.initState();
    widget.board.addNewSection(context);
  }

  @override
  void dispose() {
    widget.board.removeNewSection(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    return ListenableBuilder(
      listenable: Listenable.merge([board.target, board.dragging]),
      builder: (context, _) {
        final aimed = board.target.value?.newSection ?? false;
        final dragging = board.dragging.value != null;
        final color = aimed ? AppColors.textPrimary : AppColors.textSecondary;
        return Material(
          color: aimed
              ? AppColors.surfaceHover
              : AppColors.surface.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: aimed ? AppColors.focus : AppColors.border,
              width: aimed ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPressed,
            // La bande garde sa taille pendant le glissé : une page qui
            // bouge sous le titre qu'on tient déplacerait sa cible.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(AppIcons.newSection, size: 18, color: color),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      dragging
                          ? tr('Lâchez ici pour créer une catégorie avec '
                              'ce titre')
                          : tr('Nouvelle catégorie'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: color,
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
