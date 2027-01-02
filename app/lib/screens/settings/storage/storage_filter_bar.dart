import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/responsive.dart';
import 'storage_browser.dart';
import 'storage_filter_panel.dart';
import 'storage_search.dart';
import 'storage_target.dart';
import 'storage_texts.dart';
import 'storage_toolbar_flow.dart';

/// Les quatre filtres en puces, leur remise à zéro, la recherche à leur droite,
/// « Actualiser », et ce qu'ils gardent : le nombre de résultats et leur poids,
/// affichés en permanence.
class StorageFilterBar extends StatelessWidget {
  const StorageFilterBar({
    super.key,
    required this.browser,
    required this.search,
    required this.compact,
  });

  final StorageBrowser browser;
  final TextEditingController search;

  /// Un écran étroit : les puces défilent sur une ligne au lieu de s'empiler,
  /// qui prendraient la moitié d'un téléphone, et la recherche passe dessous.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final chips = _chips(context);
    final flow = StorageToolbarFlow(
      scale: MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body,
      filters: compact ? const [] : chips,
      search: StorageSearchField(browser: browser, controller: search),
      refresh: StorageRefreshButton(browser: browser),
      results: StorageResultsLine(browser: browser),
    );
    // La même colonne dans les deux cas : une fenêtre qu'on rétrécit passe de
    // l'un à l'autre, et le champ ne doit y perdre ni son focus ni son curseur.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // L'anneau de focus déborde des puces ; sans quoi il est coupé.
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (var i = 0; i < chips.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  chips[i],
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        flow,
      ],
    );
  }

  List<Widget> _chips(BuildContext context) {
    final filters = browser.effectiveFilters;
    return [
      StorageFilterChip(
        icon: Icons.visibility_outlined,
        name: tr('Regardé'),
        summary: filters.watched.isActive
            ? storageDateFilterSummary(filters.watched)
            : null,
        onTap: (anchor) => showStorageDateFilter(
          context,
          anchor: anchor,
          title: tr('Regardé'),
          modes: kStorageAllModes,
          hint: storageWatchedHint,
          requested: false,
          value: browser.filters.watched,
          onChanged: (value) =>
              browser.setFilters(browser.filters.copyWith(watched: value)),
        ),
      ),
      StorageRequestedChip(browser: browser),
      StorageAddedChip(browser: browser),
      StorageSizeChip(browser: browser),
      if (browser.activeFilterCount > 0)
        TextButton.icon(
          onPressed: browser.resetFilters,
          icon: const Icon(AppIcons.reset, size: 16),
          label: Text(tr('Réinitialiser ({0})', [browser.activeFilterCount])),
        ),
    ];
  }
}

/// Le filtre « Demandé » ; éteint et grisé quand les demandes manquent.
class StorageRequestedChip extends StatelessWidget {
  const StorageRequestedChip({
    super.key,
    required this.browser,
    this.dense = false,
  });

  final StorageBrowser browser;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final requested = browser.effectiveFilters.requested;
    return StorageFilterChip(
      icon: Icons.send_outlined,
      name: tr('Demandé'),
      summary:
          requested.isActive ? storageDateFilterSummary(requested) : null,
      disabledReason: browser.requestsAvailable
          ? null
          : tr('Le service de demandes n’a pas répondu : les '
              'demandes ne s’affichent pas.'),
      dense: dense,
      onTap: (anchor) => showStorageDateFilter(
        context,
        anchor: anchor,
        title: tr('Demandé'),
        modes: kStorageAllModes,
        hint: storageRequestedHint,
        requested: true,
        value: browser.filters.requested,
        onChanged: (value) =>
            browser.setFilters(browser.filters.copyWith(requested: value)),
      ),
    );
  }
}

/// Le filtre « Ajouté ».
class StorageAddedChip extends StatelessWidget {
  const StorageAddedChip({super.key, required this.browser, this.dense = false});

  final StorageBrowser browser;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final added = browser.effectiveFilters.added;
    return StorageFilterChip(
      icon: Icons.event_available_outlined,
      name: tr('Ajouté'),
      summary: added.isActive ? storageDateFilterSummary(added) : null,
      dense: dense,
      onTap: (anchor) => showStorageDateFilter(
        context,
        anchor: anchor,
        title: tr('Ajouté'),
        modes: kStorageAddedModes,
        hint: storageAddedHint,
        requested: false,
        value: browser.filters.added,
        onChanged: (value) =>
            browser.setFilters(browser.filters.copyWith(added: value)),
      ),
    );
  }
}

/// Le filtre « Taille ».
class StorageSizeChip extends StatelessWidget {
  const StorageSizeChip({super.key, required this.browser, this.dense = false});

  final StorageBrowser browser;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final minimum = browser.effectiveFilters.minSizeGb;
    return StorageFilterChip(
      icon: Icons.storage_rounded,
      name: tr('Taille'),
      summary: minimum > 0 ? storageMinSizeLabel(minimum) : null,
      dense: dense,
      onTap: (anchor) => showStorageSizeFilter(
        context,
        anchor: anchor,
        value: browser.filters.minSizeGb,
        onChanged: (gb) =>
            browser.setFilters(browser.filters.copyWith(minSizeGb: gb)),
      ),
    );
  }
}

/// « 128 résultats · 1,2 To ». Une région vive : un lecteur d'écran l'annonce
/// quand un filtre ou une recherche la change.
class StorageResultsLine extends StatelessWidget {
  const StorageResultsLine({super.key, required this.browser});

  final StorageBrowser browser;

  @override
  Widget build(BuildContext context) {
    final count = trPlural(
        browser.resultCount, '{0} résultat', '{0} résultats');
    final text = '$count · ${formatBytes(browser.resultBytes)}';
    return Semantics(
      container: true,
      liveRegion: true,
      label: text,
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          text: count,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          children: [
            TextSpan(
              text: ' · ${formatBytes(browser.resultBytes)}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: AppType.subhead),
      ),
    );
  }
}

/// Une puce de filtre : au repos son nom, allumée sa valeur. Elle ouvre son
/// réglage ; [onTap] reçoit son contexte, où le panneau s'ancre.
class StorageFilterChip extends StatelessWidget {
  const StorageFilterChip({
    super.key,
    required this.icon,
    required this.name,
    required this.summary,
    required this.onTap,
    this.disabledReason,
    this.dense = false,
  });

  final IconData icon;
  final String name;

  /// La valeur du filtre ; nulle, il est éteint.
  final String? summary;

  /// Pourquoi la puce ne s'ouvre pas ; nulle, elle s'ouvre.
  final String? disabledReason;
  final ValueChanged<BuildContext> onTap;

  /// La puce basse et sans filet de l'écran d'ordinateur, à côté des tris tout
  /// faits et de la recherche.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    final reason = disabledReason;
    final active = summary != null;
    final enabled = reason == null;
    final ink = !enabled
        ? AppColors.textMuted
        : active
            ? AppColors.textPrimary
            : AppColors.textSecondary;
    final radius = BorderRadius.circular(dense ? 10 : 22);
    final chip = Builder(
      builder: (anchor) => StorageTarget(
        label: tr('Filtre {0}', [name]),
        value: reason ?? summary ?? tr('peu importe'),
        onTap: enabled ? () => onTap(anchor) : null,
        borderRadius: radius,
        builder: (context, state) => AnimatedContainer(
          duration: AppMotion.fade(context, AppMotion.micro),
          curve: AppMotion.curve,
          constraints: BoxConstraints(
            minHeight: dense ? 36 : AppLayout.minTouchTarget(context) - 4,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 12 : 14,
            vertical: dense ? 6 : 8,
          ),
          decoration: BoxDecoration(
            // L'accent pâle, comme une puce choisie des réglages, et non le
            // blanc des capsules : sur un téléviseur, le blanc est au focus.
            color: active
                ? AppColors.primary.withValues(alpha: 0.18)
                : state.hovered
                    ? AppColors.surfaceElevated
                    : AppColors.surface,
            borderRadius: radius,
            border: Border.all(
              color: active
                  ? AppColors.primary.withValues(alpha: 0.45)
                  : dense
                      ? Colors.transparent
                      : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: ink),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  active ? tr('{0} : {1}', [name, summary]) : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: AppType.subhead,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(AppIcons.expand, size: 14, color: ink),
            ],
          ),
        ),
      ),
    );
    return reason == null ? chip : Tooltip(message: reason, child: chip);
  }
}
