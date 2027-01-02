import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/adaptive_panel.dart';
import 'storage_browser.dart';
import 'storage_filter_bar.dart';
import 'storage_query.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// « Trier et filtrer » d'un téléphone : ce que l'en-tête d'un tableau et sa
/// rangée de puces disent sur un grand écran. Chaque choix s'applique tout de
/// suite, derrière la feuille.
Future<void> showStorageSortSheet(
  BuildContext context,
  StorageBrowser browser,
) =>
    showAdaptivePanel<void>(
      context,
      width: 360,
      sheetColor: AppColors.surfaceElevated,
      dragHandle: true,
      builder: (context) => StorageSortSheet(browser: browser),
    );

class StorageSortSheet extends StatelessWidget {
  const StorageSortSheet({super.key, required this.browser});

  final StorageBrowser browser;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListenableBuilder(
          listenable: browser,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(tr('Trier')),
                for (final key in StorageSortKey.values)
                  _SortChoice(browser: browser, sortKey: key),
                const SizedBox(height: 12),
                _title(tr('Filtrer')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StorageAddedChip(browser: browser),
                      StorageSizeChip(browser: browser),
                      StorageRequestedChip(browser: browser),
                      if (browser.activeFilterCount > 0)
                        TextButton.icon(
                          onPressed: browser.resetFilters,
                          icon: const Icon(AppIcons.reset, size: 16),
                          label: Text(tr('Réinitialiser')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _title(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.headline,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}

/// Un tri : le toucher le choisit, le toucher encore en retourne l'ordre, comme
/// l'en-tête d'une colonne.
class _SortChoice extends StatelessWidget {
  const _SortChoice({required this.browser, required this.sortKey});

  final StorageBrowser browser;
  final StorageSortKey sortKey;

  @override
  Widget build(BuildContext context) {
    final sort = browser.effectiveSort;
    // Sans tri choisi, la liste est par taille décroissante.
    final mine = sort == null
        ? sortKey == StorageSortKey.size
        : sort.key == sortKey;
    final descending = sort?.descending ?? true;
    final enabled =
        sortKey != StorageSortKey.requested || browser.requestsAvailable;
    final order =
        descending ? tr('Ordre décroissant') : tr('Ordre croissant');
    final ink = !enabled
        ? AppColors.textMuted
        : mine
            ? AppColors.textPrimary
            : AppColors.textSecondary;
    return StorageTarget(
      label: storageSortTooltip(sortKey),
      value: mine ? order : null,
      selected: mine,
      onTap: enabled ? () => browser.turnSort(sortKey) : null,
      borderRadius: BorderRadius.circular(12),
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: state.hovered ? AppColors.surfaceHover : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                storageSortLabel(sortKey),
                style: TextStyle(
                  color: ink,
                  fontSize: AppType.callout,
                  fontWeight: mine ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (mine) ...[
              Flexible(
                child: Text(
                  order,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                descending
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 16,
                color: AppColors.textPrimary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
