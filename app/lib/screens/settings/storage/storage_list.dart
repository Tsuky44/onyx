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
import 'storage_scroll_anchor.dart';
import 'storage_search_row.dart';
import 'storage_target.dart';
import 'storage_toolbar.dart';

/// Comment la liste se présente dans la largeur qu'elle a : sa marge, ses
/// lignes, sa barre. Deux largeurs qui donnent la même présentation n'ont rien à
/// reconstruire, seulement à mettre en page.
@immutable
class _Frame {
  const _Frame({
    required this.inset,
    required this.columns,
    required this.compact,
  });

  factory _Frame.of(BuildContext context, double width, {required bool wide}) {
    final inset = math.max(wide ? 32.0 : 16.0, (width - _maxContent) / 2);
    final content = width - 2 * inset;
    return _Frame(
      inset: inset,
      columns: StorageColumns.of(context, content),
      compact: !wide && content < _compactUnder,
    );
  }

  /// Au-delà, un tableau ne se lit plus d'un regard : le titre et son poids
  /// seraient à un mètre l'un de l'autre sur un écran 21:9.
  static const double _maxContent = 1240;

  /// En dessous, sur un écran étroit, les puces défilent sur une ligne : elles
  /// prendraient la moitié d'un téléphone. Dans une fenêtre, volet ouvert, elles
  /// s'empilent : une souris n'atteint pas ce qui déborde.
  static const double _compactUnder = 600;

  final double inset;
  final StorageColumns columns;
  final bool compact;

  @override
  bool operator ==(Object other) =>
      other is _Frame &&
      other.inset == inset &&
      other.columns == columns &&
      other.compact == compact;

  @override
  int get hashCode => Object.hash(inset, columns, compact);
}

/// Ce que la page du stockage fait défiler : l'en-tête (le poids, la
/// recherche), la barre épinglée (filtres, sélection, tri), puis les lignes.
///
/// Les lignes sont paresseuses et de hauteur égale : une bibliothèque entière
/// affichée ne construit que ce qui se voit. Le volet de droite change la
/// largeur à chaque image de son ouverture : seule la mise en page de ce qui se
/// voit se refait, les widgets restent les mêmes d'une image à l'autre.
class StorageListView extends StatefulWidget {
  const StorageListView({
    super.key,
    required this.browser,
    required this.openId,
    required this.error,
    required this.search,
    required this.onOpen,
    required this.onDelete,
    required this.onDeleteSelection,
    required this.onLongPress,
  });

  final StorageBrowser browser;

  /// Le titre dont le détail est ouvert à côté.
  final int? openId;

  /// La dernière erreur de lecture, prête à afficher.
  final String? error;
  final TextEditingController search;
  final ValueChanged<StorageItem> onOpen;
  final ValueChanged<StorageItem> onDelete;
  final VoidCallback onDeleteSelection;
  final ValueChanged<StorageItem> onLongPress;

  @override
  State<StorageListView> createState() => _StorageListViewState();
}

class _StorageListViewState extends State<StorageListView> {
  _Frame? _frame;
  Widget? _scroll;

  StorageColumns? _rowsColumns;
  Widget? _rows;

  /// Le dernier titre ouvert : la ligne qui ne bouge pas pendant que le volet
  /// s'ouvre, puis pendant qu'il se ferme.
  int? _anchorId;

  @override
  Widget build(BuildContext context) {
    // Construite parce que quelque chose a changé : rien de gardé ne vaut plus.
    _scroll = null;
    _rows = null;
    _anchorId = widget.openId ?? _anchorId;
    // Lus ici et non dans le LayoutBuilder : qu'ils changent refait tout.
    final wide = SettingsLayout.maybeOf(context)?.isWide ?? false;
    // Un téléphone couché n'a pas la hauteur de garder aussi les filtres : seules
    // la sélection et les colonnes y restent en vue.
    final short = MediaQuery.sizeOf(context).height < 480;
    final cacheExtent = AppLayout.imageCacheExtent(context);
    return LayoutBuilder(builder: (context, constraints) {
      final frame = _Frame.of(context, constraints.maxWidth, wide: wide);
      final kept = _scroll;
      if (kept != null && frame == _frame) return kept;
      _frame = frame;
      return _scroll = _scrollView(
        frame,
        wide: wide,
        short: short,
        cacheExtent: cacheExtent,
      );
    });
  }

  Widget _scrollView(
    _Frame frame, {
    required bool wide,
    required bool short,
    required ScrollCacheExtent? cacheExtent,
  }) {
    final browser = widget.browser;
    final message = widget.error;
    final gutter = EdgeInsets.symmetric(horizontal: frame.inset);
    final filters = StorageFilterBar(
      browser: browser,
      compact: frame.compact,
    );
    return RefreshIndicator(
      onRefresh: browser.load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        scrollCacheExtent: cacheExtent,
        slivers: [
          SliverPadding(
            padding: gutter,
            sliver: SliverToBoxAdapter(
              child: _Intro(
                browser: browser,
                search: widget.search,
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
                        onDelete: widget.onDeleteSelection,
                      ),
                      StorageListHeader(
                          browser: browser, columns: frame.columns),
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
                sliver: _rowsFor(frame.columns),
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

  /// Les lignes, gardées tant que leurs colonnes ne changent pas : la marge d'un
  /// grand écran bouge à chaque image, elles non.
  Widget _rowsFor(StorageColumns columns) {
    final kept = _rows;
    if (kept != null && columns == _rowsColumns) return kept;
    _rowsColumns = columns;
    return _rows = _buildRows(columns);
  }

  Widget _buildRows(StorageColumns columns) {
    final browser = widget.browser;
    final items = browser.loaded;
    final anchor = items.indexWhere((item) => item.id == _anchorId);
    return StorageScrollAnchor(
      count: items.length,
      index: anchor < 0 ? null : anchor,
      open: widget.openId != null,
      sliver: SliverPrototypeExtentList.builder(
        prototypeItem: StorageRow.prototype(columns),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return StorageRow(
            key: ValueKey(item.id),
            item: item,
            columns: columns,
            selected: browser.isSelected(item.id),
            open: item.id == widget.openId,
            blocked: browser.deletionBlockOf(item),
            requestsAvailable: browser.requestsAvailable,
            onOpen: () => widget.onOpen(item),
            onToggle: () => browser.toggle(item.id),
            onDelete: () => widget.onDelete(item),
            onLongPress: () => widget.onLongPress(item),
          );
        },
      ),
    );
  }
}

/// Ce qui défile avec la page : le titre et les onglets de la catégorie, le
/// poids de la bibliothèque, ce qui empêche de s'en servir, et la recherche.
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
