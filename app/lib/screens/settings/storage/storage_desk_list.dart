import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_browser.dart';
import 'storage_desk_row.dart';
import 'storage_filter_bar.dart' show StorageResultsLine;
import 'storage_list.dart' show StorageMore;
import 'storage_poster.dart';
import 'storage_scroll_reset.dart';
import 'storage_target.dart';
import 'storage_texts.dart';
import 'storage_toolbar.dart' show StorageSortButton, storageDangerFilledStyle;

/// La liste d'un écran d'ordinateur : l'en-tête qui trie reste en haut, les
/// titres défilent dessous, et la sélection se pose sur eux en bas.
class StorageDeskList extends StatefulWidget {
  const StorageDeskList({
    super.key,
    required this.browser,
    required this.openId,
    required this.onOpen,
    required this.onDeleteSelection,
  });

  final StorageBrowser browser;

  /// Le titre dont la fiche est à côté.
  final int? openId;
  final ValueChanged<StorageItem> onOpen;
  final VoidCallback onDeleteSelection;

  @override
  State<StorageDeskList> createState() => _StorageDeskListState();
}

class _StorageDeskListState extends State<StorageDeskList> {
  final ScrollController _scroll = ScrollController();
  late final StorageScrollReset _reset;

  @override
  void initState() {
    super.initState();
    _reset = StorageScrollReset(widget.browser, _scroll);
  }

  @override
  void dispose() {
    _reset.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final browser = widget.browser;
    final items = browser.loaded;
    final most = browser.kind(shows: true).maxBytes;
    final selecting = browser.selectedCount > 0;
    final scale =
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, constraints) {
        final columns = StorageDeskColumns.of(context, constraints.maxWidth);
        return Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StorageDeskHeader(browser: browser, columns: columns),
                Expanded(
                  child: Scrollbar(
                    controller: _scroll,
                    child: CustomScrollView(
                      controller: _scroll,
                      slivers: [
                        SliverPrototypeExtentList.builder(
                          prototypeItem: StorageDeskRow.prototype(columns),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return StorageDeskRow(
                              key: ValueKey(item.id),
                              item: item,
                              columns: columns,
                              most: most,
                              open: item.id == widget.openId,
                              checked: browser.isSelected(item.id),
                              requestsAvailable: browser.requestsAvailable,
                              onOpen: () => widget.onOpen(item),
                              onToggle: () => browser.toggle(item.id),
                            );
                          },
                        ),
                        SliverPadding(
                          // La barre de sélection ne cache jamais le dernier
                          // titre ni « Charger plus ».
                          padding: EdgeInsets.only(
                            top: 16,
                            bottom: 20 + (selecting ? 84 * scale : 0),
                          ),
                          sliver: SliverToBoxAdapter(
                            child: StorageMore(browser: browser),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: AnimatedSwitcher(
                duration: AppMotion.fade(context, AppMotion.micro),
                child: selecting
                    ? StorageDeskSelection(
                        browser: browser,
                        onDelete: widget.onDeleteSelection,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// La case qui coche tout, ce que la liste contient, et une colonne par tri.
class StorageDeskHeader extends StatelessWidget {
  const StorageDeskHeader({
    super.key,
    required this.browser,
    required this.columns,
  });

  final StorageBrowser browser;
  final StorageDeskColumns columns;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.textPrimary.withValues(alpha: 0.03),
        border: Border(bottom: BorderSide(color: AppColors.glassBorder)),
      ),
      child: Row(
        children: [
          const SizedBox(width: StorageDeskColumns.inset),
          StorageCheckbox(
            value: browser.allSelected,
            label: browser.allSelected == true
                ? tr('Tout désélectionner')
                : tr('Tout sélectionner'),
            onChanged: browser.loaded.isEmpty ? null : browser.toggleAll,
            plain: true,
          ),
          const SizedBox(width: 10),
          Expanded(child: StorageResultsLine(browser: browser)),
          for (final key in columns.keys) ...[
            const SizedBox(width: StorageDeskColumns.gap),
            SizedBox(
              width: columns.widthOf(key),
              child: Align(
                alignment: Alignment.centerLeft,
                // Le nom s'aligne sur sa colonne, pas la marge de son bouton.
                child: Transform.translate(
                  offset: const Offset(-4, 0),
                  child: StorageSortButton(
                    browser: browser,
                    sortKey: key,
                    dense: true,
                    arrowAtRest: true,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: StorageDeskColumns.inset),
        ],
      ),
    );
  }
}

/// Ce qu'on a coché, ce que ça libère, et la place qu'on aura après.
class StorageDeskSelection extends StatelessWidget {
  const StorageDeskSelection({
    super.key,
    required this.browser,
    required this.onDelete,
  });

  final StorageBrowser browser;
  final VoidCallback onDelete;

  static const int _posters = 3;

  @override
  Widget build(BuildContext context) {
    final blocked = browser.selectionBlock;
    final freed = tr('{0} à libérer', [formatBytes(browser.selectedBytes)]);
    final after = storageFreeAfterText(browser);
    final details = [
      trPlural(browser.selectedCount, '{0} titre choisi', '{0} titres choisis'),
      if (after.isNotEmpty) after,
    ].join(' · ');
    final scale =
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
    return Material(
      color: AppColors.border,
      elevation: 12,
      shadowColor: AppColors.background,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: LayoutBuilder(builder: (context, constraints) {
          final roomy = constraints.maxWidth >= 620 * scale;
          return Row(
            children: [
              if (roomy) ...[
                _thumbnails(),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: '$freed, $details',
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        freed,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.subhead,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (roomy)
                TextButton(
                  onPressed: browser.clearSelection,
                  child: Text(tr('Tout décocher')),
                )
              else
                IconButton(
                  tooltip: tr('Tout décocher'),
                  onPressed: browser.clearSelection,
                  icon: const Icon(AppIcons.close, size: 18),
                ),
              const SizedBox(width: 8),
              StorageBlockedTooltip(
                reason: blocked,
                child: FilledButton.icon(
                  style: storageDangerFilledStyle(),
                  onPressed: blocked == null ? onDelete : null,
                  icon: const Icon(AppIcons.delete, size: 17),
                  label: Text(tr('Supprimer')),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _thumbnails() {
    final items = browser.selectedItems.take(_posters);
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: StoragePoster(
                url: item.posterUrl,
                isShow: item.isShow,
                width: 28,
              ),
            ),
        ],
      ),
    );
  }
}
