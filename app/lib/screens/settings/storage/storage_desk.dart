import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../widgets/settings_ui.dart';
import 'storage_browser.dart';
import 'storage_desk_list.dart';
import 'storage_detail_fade.dart';
import 'storage_disk_bar.dart';
import 'storage_preset_bar.dart';
import 'storage_search.dart';

/// Le stockage sur un écran d'ordinateur : le disque et les filtres en haut, la
/// fiche du titre choisi à gauche, la liste à droite. Seuls les deux volets
/// défilent, chacun pour soi : la fiche et sa suppression restent à l'écran
/// aussi loin qu'on descende.
///
/// Voir l'ADR 2027-01-02-fytroz-le-stockage-en-fiche-et-liste.
class StorageDesk extends StatefulWidget {
  const StorageDesk({
    super.key,
    required this.browser,
    required this.error,
    required this.search,
    required this.detail,
    required this.onDeleteSelection,
  });

  final StorageBrowser browser;

  /// La dernière erreur de lecture, prête à afficher.
  final String? error;
  final TextEditingController search;

  /// La fiche d'un titre, clé comprise.
  final Widget Function(StorageItem item) detail;
  final VoidCallback onDeleteSelection;

  /// Sous ces mesures, deux volets ne se lisent plus : la page garde sa liste
  /// en une colonne. La largeur suit la taille du texte.
  static const Size minSize = Size(940, 480);

  static bool fits(BuildContext context, BoxConstraints constraints) {
    final scale = math.max(1.0,
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body);
    return constraints.maxWidth >= minSize.width * scale &&
        constraints.maxHeight >= minSize.height * scale;
  }

  @override
  State<StorageDesk> createState() => _StorageDeskState();
}

class _StorageDeskState extends State<StorageDesk> {
  int? _openId;

  /// Sa place dans la liste : le titre qui l'occupe après une suppression lui
  /// succède.
  int _openIndex = 0;

  StorageBrowser get _browser => widget.browser;

  @override
  void initState() {
    super.initState();
    _settle();
    // L'écran entier se reconstruit déjà à chaque changement : ceci ne fait que
    // choisir, avant, le titre à montrer.
    _browser.addListener(_settle);
  }

  @override
  void dispose() {
    _browser.removeListener(_settle);
    super.dispose();
  }

  /// Une fiche est toujours ouverte tant qu'il y a un titre : le même s'il est
  /// encore là, son voisin s'il vient d'être supprimé, le premier sinon.
  void _settle() {
    final items = _browser.loaded;
    if (items.isEmpty) return;
    final id = _openId;
    final index = items.indexWhere((item) => item.id == id);
    if (index >= 0) {
      _openIndex = index;
      return;
    }
    final deleted = id != null && _browser.itemById(id) == null;
    _openIndex = deleted ? math.min(_openIndex, items.length - 1) : 0;
    _openId = items[_openIndex].id;
  }

  void _open(StorageItem item) {
    if (_openId == item.id) return;
    setState(() {
      _openId = item.id;
      _openIndex =
          math.max(0, _browser.loaded.indexWhere((i) => i.id == item.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      fill: true,
      title: tr('Stockage'),
      description: '',
      actions: [StorageRefreshButton(browser: _browser)],
      body: _body(),
    );
  }

  Widget _body() {
    final browser = _browser;
    final error = widget.error;
    if (!browser.hasList) {
      return error == null
          ? const Center(child: SettingsLoading())
          : _Message(
              error,
              icon: Icons.error_outline_rounded,
              action: (tr('Réessayer'), browser.load),
            );
    }
    if (browser.isEmptyLibrary) {
      return _Message(
        tr('Aucun film ni série dans les bibliothèques.'),
        icon: AppIcons.movie,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StorageDiskBar(browser: browser),
        const SizedBox(height: kSettingsDenseCardGap),
        ...storageNotices(browser, error: error),
        StorageDeskFilters(browser: browser, search: widget.search),
        const SizedBox(height: kSettingsDenseCardGap),
        Expanded(child: _panes()),
      ],
    );
  }

  Widget _panes() {
    final browser = _browser;
    final open = browser.loaded.where((i) => i.id == _openId).firstOrNull;
    if (open == null) {
      return _Message(
        tr('Aucun titre ne correspond à ces filtres.'),
        icon: Icons.filter_alt_off_rounded,
        action: browser.activeFilterCount > 0
            ? (tr('Réinitialiser'), browser.resetFilters)
            : null,
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (constraints.maxWidth * 0.32).clamp(320.0, 500.0),
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: StorageDetailFade(child: widget.detail(open)),
            ),
          ),
          const SizedBox(width: kSettingsDenseCardGap),
          Expanded(
            child: StorageDeskList(
              browser: browser,
              openId: open.id,
              onOpen: _open,
              onDeleteSelection: widget.onDeleteSelection,
            ),
          ),
        ],
      );
    });
  }
}

/// Ce qui empêche de se servir de la page, ou d'y croire : une relecture qui a
/// échoué, des suppressions impossibles, des demandes absentes.
List<Widget> storageNotices(StorageBrowser browser, {required String? error}) =>
    [
      if (error != null) SettingsBanner(error, tone: BannerTone.error),
      if (browser.deletionBlocked.isNotEmpty)
        SettingsBanner(browser.deletionBlocked, tone: BannerTone.error),
      if (!browser.requestsAvailable)
        SettingsBanner(tr('Le service de demandes n’a pas répondu : les '
            'demandes ne s’affichent pas.')),
    ];

/// Un mot au milieu de la page quand il n'y a pas de liste à montrer, et ce
/// qu'on peut y faire.
class _Message extends StatelessWidget {
  const _Message(this.text, {required this.icon, this.action});

  final String text;
  final IconData icon;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsEmptyNote(text, icon: icon),
              if (action != null)
                TextButton(onPressed: action.$2, child: Text(action.$1)),
            ],
          ),
        ),
      ),
    );
  }
}
