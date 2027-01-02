import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/responsive.dart';
import 'storage_browser.dart';
import 'storage_filter_bar.dart';
import 'storage_search.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// Un tri tout fait et ce qu'il pèse : on sait ce qu'il y a à gagner avant de
/// l'ouvrir.
class StoragePresetChip extends StatelessWidget {
  const StoragePresetChip({
    super.key,
    required this.browser,
    required this.weight,
  });

  final StorageBrowser browser;
  final StoragePresetWeight weight;

  static const double _radius = 10;

  @override
  Widget build(BuildContext context) {
    final selected = browser.preset == weight.preset;
    final name = storagePresetLabel(weight.preset);
    final size = formatBytes(weight.bytes);
    final ink = selected ? AppColors.background : AppColors.textPrimary;
    return StorageTarget(
      label: name,
      value: size,
      selected: selected,
      onTap: () => browser.showPreset(weight.preset),
      borderRadius: BorderRadius.circular(_radius),
      builder: (context, state) => AnimatedContainer(
        duration: AppMotion.fade(context, AppMotion.micro),
        curve: AppMotion.curve,
        constraints: BoxConstraints(
          minHeight: AppLayout.isCompact(context) ? 40 : 36,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.textPrimary
              : state.hovered
                  ? AppColors.surfaceElevated
                  : AppColors.surface,
          borderRadius: BorderRadius.circular(_radius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              size,
              maxLines: 1,
              style: TextStyle(
                color: selected
                    ? AppColors.background.withValues(alpha: 0.7)
                    : AppColors.textSecondary,
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vrai quand un filtre posé ne se lit pas sur les tris tout faits : il faut
/// alors dire qu'il y en a, et pouvoir les retirer.
bool storageFiltersBeyondPresets(StorageBrowser browser) {
  final filters = browser.effectiveFilters;
  return browser.preset == null ||
      filters.added.isActive ||
      filters.minSizeGb > 0;
}

/// La ligne de filtres d'un écran d'ordinateur : les tris tout faits à gauche,
/// « Ajouté », « Taille » et la recherche à droite. Faute de place, les seconds
/// passent dessous : une souris n'atteint pas ce qui déborde.
class StorageDeskFilters extends StatelessWidget {
  const StorageDeskFilters({
    super.key,
    required this.browser,
    required this.search,
  });

  final StorageBrowser browser;
  final TextEditingController search;

  @override
  Widget build(BuildContext context) {
    final scale =
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final weight in browser.presets)
                StoragePresetChip(browser: browser, weight: weight),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (storageFiltersBeyondPresets(browser))
                TextButton.icon(
                  onPressed: browser.resetFilters,
                  icon: const Icon(AppIcons.reset, size: 15),
                  label: Text(tr('Réinitialiser')),
                ),
              // Posé dans une fenêtre plus étroite, où il a sa puce : il se
              // lit encore une fois la fenêtre agrandie.
              if (browser.effectiveFilters.requested.isActive)
                StorageRequestedChip(browser: browser, dense: true),
              StorageAddedChip(browser: browser, dense: true),
              StorageSizeChip(browser: browser, dense: true),
              SizedBox(
                width: 210 * scale,
                child: StorageSearchField(
                  browser: browser,
                  controller: search,
                  dense: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
