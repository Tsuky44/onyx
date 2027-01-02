import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import '../../../utils/responsive.dart';
import '../widgets/settings_ui.dart';
import 'storage_browser.dart';
import 'storage_desk.dart' show storageNotices;
import 'storage_disk_bar.dart';
import 'storage_list.dart' show StorageMore;
import 'storage_phone_row.dart';
import 'storage_preset_bar.dart';
import 'storage_scroll_reset.dart';
import 'storage_search.dart';
import 'storage_sort_sheet.dart';
import 'storage_target.dart';
import 'storage_toolbar.dart' show storageDangerFilledStyle;

/// Le stockage sur un téléphone : le disque et ses deux onglets, les tris tout
/// faits qui restent en haut, et une ligne par titre.
///
/// Toucher un titre ouvre sa fiche ; l'appui long le coche, et toucher coche
/// ensuite les autres. Tant que rien n'est coché, aucune case n'encombre la
/// liste. Retour décoche avant de quitter la page.
///
/// Voir l'ADR 2027-01-02-fytroz-le-stockage-en-fiche-et-liste.
class StoragePhone extends StatefulWidget {
  const StoragePhone({
    super.key,
    required this.browser,
    required this.error,
    required this.search,
    required this.onOpen,
    required this.onDeleteSelection,
  });

  final StorageBrowser browser;

  /// La dernière erreur de lecture, prête à afficher.
  final String? error;
  final TextEditingController search;
  final ValueChanged<StorageItem> onOpen;
  final VoidCallback onDeleteSelection;

  /// Au-delà, une ligne par titre laisserait l'écran vide : la liste en une
  /// colonne montre toutes ses dates.
  static const double maxWidth = 600;

  @override
  State<StoragePhone> createState() => _StoragePhoneState();
}

class _StoragePhoneState extends State<StoragePhone> {
  final ScrollController _scroll = ScrollController();
  late final StorageScrollReset _reset;

  static const double _inset = 16;
  static const _gutter = EdgeInsets.symmetric(horizontal: _inset);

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
    final selecting = browser.selectedCount > 0;
    final bar = selecting
        ? StoragePhoneSelection(
            browser: browser,
            onDelete: widget.onDeleteSelection,
          )
        : const SizedBox(width: double.infinity);
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) browser.clearSelection();
      },
      child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: browser.load,
              child: _list(context, selecting: selecting),
            ),
          ),
          // Pas un AnimatedSize à durée nulle : il se mute lui-même pendant sa
          // mise en page (ADR-0092).
          if (AppMotion.reduced(context))
            bar
          else
            AnimatedSize(
              duration: AppMotion.move(context, AppMotion.micro),
              curve: AppMotion.curve,
              alignment: Alignment.topCenter,
              child: bar,
            ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, {required bool selecting}) {
    final browser = widget.browser;
    final error = widget.error;
    final items = browser.loaded;
    return CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      scrollCacheExtent: AppLayout.imageCacheExtent(context),
      slivers: [
        SliverPadding(
          padding: _gutter.copyWith(top: 12),
          sliver: SliverToBoxAdapter(child: _intro(context)),
        ),
        if (browser.hasList) ...[
          PinnedHeaderSliver(
            // Opaque : les lignes passent dessous.
            child: ColoredBox(
              color: AppColors.background,
              child: _tools(selecting: selecting),
            ),
          ),
          if (items.isEmpty)
            SliverToBoxAdapter(child: _nothing())
          else
            SliverPrototypeExtentList.builder(
              prototypeItem: StoragePhoneRow.prototype(),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return StoragePhoneRow(
                  key: ValueKey(item.id),
                  item: item,
                  selecting: selecting,
                  checked: browser.isSelected(item.id),
                  requestsAvailable: browser.requestsAvailable,
                  onOpen: () => widget.onOpen(item),
                  onToggle: () => browser.toggle(item.id),
                );
              },
            ),
          SliverPadding(
            padding: _gutter.copyWith(
              top: 16,
              bottom: 32 +
                  (selecting ? 0 : MediaQuery.paddingOf(context).bottom),
            ),
            sliver: SliverToBoxAdapter(child: StorageMore(browser: browser)),
          ),
        ] else if (error == null)
          const SliverToBoxAdapter(child: SettingsLoading()),
      ],
    );
  }

  /// Ce qui défile avec la page : les onglets de la catégorie, le disque, et ce
  /// qui empêche de s'en servir.
  Widget _intro(BuildContext context) {
    final browser = widget.browser;
    final tabs = SettingsPageFrame.maybeOf(context)?.tabs;
    final error = widget.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tabs != null) ...[tabs, const SizedBox(height: 14)],
        if (browser.hasList) ...[
          ...storageNotices(browser, error: error),
          StorageDiskBar(browser: browser, compact: true),
          const SizedBox(height: 4),
        ] else if (error != null) ...[
          SettingsBanner(error, tone: BannerTone.error),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: browser.load,
              child: Text(tr('Réessayer')),
            ),
          ),
        ],
      ],
    );
  }

  Widget _tools({required bool selecting}) {
    final browser = widget.browser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Le champ reste monté sous la sélection : cocher ne lui fait perdre ni
        // son texte ni son curseur, et la ligne garde sa hauteur.
        Stack(
          alignment: Alignment.center,
          children: [
            Visibility(
              visible: !selecting,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: _searchLine(),
            ),
            if (selecting) Positioned.fill(child: _selectionLine()),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: _gutter,
          child: Row(
            children: [
              for (final weight in browser.presets)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: StoragePresetChip(browser: browser, weight: weight),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 1, color: AppColors.glassBorder),
      ],
    );
  }

  Widget _searchLine() {
    final browser = widget.browser;
    final changed =
        storageFiltersBeyondPresets(browser) || browser.effectiveSort != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_inset, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: StorageSearchField(
              browser: browser,
              controller: widget.search,
              dense: true,
            ),
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: tr('Trier et filtrer'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => unawaited(showStorageSortSheet(context, browser)),
            icon: Badge(
              isLabelVisible: changed,
              backgroundColor: AppColors.accent,
              smallSize: 8,
              child: const Icon(AppIcons.filters, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectionLine() {
    final browser = widget.browser;
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 8),
      child: Row(
        children: [
          StorageCheckbox(
            value: browser.allSelected,
            label: browser.allSelected == true
                ? tr('Tout désélectionner')
                : tr('Tout sélectionner'),
            onChanged: browser.toggleAll,
            plain: true,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                trPlural(browser.selectedCount, '{0} titre choisi',
                    '{0} titres choisis'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: browser.clearSelection,
            child: Text(tr('Annuler')),
          ),
        ],
      ),
    );
  }

  Widget _nothing() {
    final browser = widget.browser;
    return Column(
      children: [
        SettingsEmptyNote(
          browser.isEmptyLibrary
              ? tr('Aucun film ni série dans les bibliothèques.')
              : tr('Aucun titre ne correspond à ces filtres.'),
        ),
        if (browser.activeFilterCount > 0)
          TextButton(
            onPressed: browser.resetFilters,
            child: Text(tr('Réinitialiser')),
          ),
      ],
    );
  }
}

/// Ce que la sélection libère, sous le pouce, et de quoi la supprimer.
class StoragePhoneSelection extends StatelessWidget {
  const StoragePhoneSelection({
    super.key,
    required this.browser,
    required this.onDelete,
  });

  final StorageBrowser browser;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final blocked = browser.selectionBlock;
    final free = browser.freeAfterSelection;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              MergeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      formatBytes(browser.selectedBytes),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppType.title1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (free != null)
                      Text(
                        tr('{0} libres après', [formatBytes(free)]),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppType.subhead,
                        ),
                      ),
                  ],
                ),
              ),
              // Au doigt, une infobulle sur un bouton grisé ne se trouve pas.
              if (blocked != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    blocked,
                    style: const TextStyle(
                      color: AppColors.error,
                      fontSize: AppType.subhead,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: storageDangerFilledStyle(height: 52),
                onPressed: blocked == null ? onDelete : null,
                icon: const Icon(AppIcons.delete, size: 18),
                label: Text(tr('Supprimer')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
