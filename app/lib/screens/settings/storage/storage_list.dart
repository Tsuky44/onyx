import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../widgets/settings_ui.dart';
import 'storage_balance.dart';
import 'storage_browser.dart';
import 'storage_filter_bar.dart';
import 'storage_row.dart';
import 'storage_search_row.dart';
import 'storage_target.dart';
import 'storage_toolbar.dart';

/// Ce que la page du stockage fait défiler : l'en-tête (le poids, la
/// recherche), la barre épinglée (filtres, sélection, tri), puis les lignes.
///
/// Les lignes sont paresseuses et de hauteur égale : une bibliothèque entière
/// affichée ne construit que ce qui se voit.
class StorageListView extends StatelessWidget {
  const StorageListView({
    super.key,
    required this.browser,
    required this.width,
    required this.openId,
    required this.error,
    required this.search,
    required this.onOpen,
    required this.onDelete,
    required this.onDeleteSelection,
    required this.onLongPress,
  });

  final StorageBrowser browser;

  /// La largeur de la liste, sans le volet de détail.
  final double width;

  /// Le titre dont le détail est ouvert à côté.
  final int? openId;

  /// La dernière erreur de lecture, prête à afficher.
  final String? error;
  final TextEditingController search;
  final ValueChanged<StorageItem> onOpen;
  final ValueChanged<StorageItem> onDelete;
  final VoidCallback onDeleteSelection;
  final ValueChanged<StorageItem> onLongPress;

  /// Au-delà, un tableau ne se lit plus d'un regard : le titre et son poids
  /// seraient à un mètre l'un de l'autre sur un écran 21:9.
  static const double _maxContent = 1240;

  @override
  Widget build(BuildContext context) {
    final layout = SettingsLayout.maybeOf(context);
    final wide = layout?.isWide ?? false;
    final inset = math.max(wide ? 32.0 : 16.0, (width - _maxContent) / 2);
    final gutter = EdgeInsets.symmetric(horizontal: inset);
    final columns = StorageColumns.of(context, width - 2 * inset);
    final message = error;
    // Un téléphone couché n'a pas la hauteur de garder aussi les filtres : seules
    // la sélection et les colonnes y restent en vue.
    final short = MediaQuery.sizeOf(context).height < 480;
    final filters = StorageFilterBar(
      browser: browser,
      compact: width - 2 * inset < 600,
    );
    return RefreshIndicator(
      onRefresh: browser.load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: AppLayout.imageCacheExtent(context),
        slivers: [
          SliverPadding(
            padding: gutter,
            sliver: SliverToBoxAdapter(
              child: _Intro(
                browser: browser,
                search: search,
                wide: wide,
                error: message,
              ),
            ),
          ),
          if (browser.hasList) ...[
            if (short)
              SliverPadding(
                padding: gutter.copyWith(top: 8),
                sliver: SliverToBoxAdapter(child: filters),
              ),
            PinnedHeaderSliver(
              // Opaque : les lignes passent dessous.
              child: ColoredBox(
                color: AppColors.background,
                child: Padding(
                  padding: gutter.copyWith(top: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!short) filters,
                      StorageSelectionBar(
                        browser: browser,
                        onDelete: onDeleteSelection,
                      ),
                      StorageListHeader(browser: browser, columns: columns),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: AppColors.glassBorder,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (browser.loaded.isEmpty)
              SliverPadding(
                padding: gutter,
                sliver: SliverToBoxAdapter(
                  child: SettingsEmptyNote(
                    browser.isEmptyLibrary
                        ? tr('Aucun film ni série dans les bibliothèques.')
                        : tr('Aucun titre ne correspond à ces filtres.'),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: gutter,
                sliver: _rows(columns),
              ),
            SliverPadding(
              padding: gutter.copyWith(top: 16, bottom: 48),
              sliver: SliverToBoxAdapter(child: _More(browser: browser)),
            ),
          ] else if (message == null)
            const SliverToBoxAdapter(child: SettingsLoading()),
        ],
      ),
    );
  }

  Widget _rows(StorageColumns columns) {
    final items = browser.loaded;
    return SliverPrototypeExtentList.builder(
      prototypeItem: StorageRow.prototype(columns),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return StorageRow(
          key: ValueKey(item.id),
          item: item,
          columns: columns,
          selected: browser.isSelected(item.id),
          open: item.id == openId,
          blocked: browser.deletionBlockOf(item),
          requestsAvailable: browser.requestsAvailable,
          onOpen: () => onOpen(item),
          onToggle: () => browser.toggle(item.id),
          onDelete: () => onDelete(item),
          onLongPress: () => onLongPress(item),
        );
      },
    );
  }
}

/// Ce qui défile avec la page : le titre et les onglets de la catégorie, le
/// poids de la bibliothèque, la recherche.
class _Intro extends StatelessWidget {
  const _Intro({
    required this.browser,
    required this.search,
    required this.wide,
    required this.error,
  });

  final StorageBrowser browser;
  final TextEditingController search;
  final bool wide;
  final String? error;

  @override
  Widget build(BuildContext context) {
    // Le cadre que lit d'ordinaire `SettingsPage` : cette page dessine
    // elle-même son en-tête, parce qu'elle défile et prend la largeur
    // autrement, mais il doit être le même.
    final frame = SettingsPageFrame.maybeOf(context);
    final tabs = frame?.tabs;
    final message = error;
    return Padding(
      padding: EdgeInsets.only(top: wide ? 52 : 16, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide) ...[
            Text(
              frame?.title ?? tr('Stockage'),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontSize: AppType.largeTitle,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.8,
                  ),
            ),
            const SizedBox(height: 10),
          ],
          if (tabs != null) ...[
            tabs,
            SizedBox(height: wide ? 20 : 16),
          ],
          Text(
            tr('Ce que chaque film et chaque série occupe sur le disque, '
                'qui l’a demandé et qui le regarde. Supprimez ce qui ne sert plus.'),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.body,
              height: 1.45,
            ),
          ),
          SizedBox(height: wide ? 28 : 20),
          if (message != null) ...[
            SettingsBanner(message, tone: BannerTone.error),
            if (!browser.hasList)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: browser.load,
                  child: Text(tr('Réessayer')),
                ),
              ),
          ],
          if (browser.hasList) ...[
            // Avant tout le reste : on le lit avant de choisir quoi supprimer.
            if (browser.deletionBlocked.isNotEmpty)
              StorageReadable(
                child: SettingsBanner(
                  browser.deletionBlocked,
                  tone: BannerTone.error,
                ),
              ),
            StorageBalance(browser: browser),
            const SizedBox(height: 16),
            if (!browser.requestsAvailable)
              SettingsBanner(tr('Le service de demandes n’a pas répondu : les '
                  'demandes ne s’affichent pas.')),
            StorageSearchRow(browser: browser, controller: search),
          ],
        ],
      ),
    );
  }
}

/// « 100 sur 412 médias », et de quoi en voir plus.
class _More extends StatelessWidget {
  const _More({required this.browser});

  final StorageBrowser browser;

  @override
  Widget build(BuildContext context) {
    if (browser.loaded.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        Text(
          trPlural(browser.resultCount, '{1} sur {0} média',
              '{1} sur {0} médias', [browser.loaded.length]),
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: AppType.subhead,
          ),
        ),
        if (browser.hasMore) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: browser.loadMore,
            child: Text(tr('Charger plus')),
          ),
        ],
      ],
    );
  }
}
