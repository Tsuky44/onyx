import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/storage_admin.dart';
import '../../../services/api_client.dart';
import '../../../services/notices/notices.dart';
import '../../../theme/app_colors.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_touchpad_pace.dart';
import '../../../widgets/global/onyx_dialog.dart';
import '../storage/storage_browser.dart';
import '../storage/storage_bulk_delete.dart';
import '../storage/storage_bulk_sheet.dart';
import '../storage/storage_delete_dialog.dart';
import '../storage/storage_desk.dart';
import '../storage/storage_detail_view.dart';
import '../storage/storage_details_screen.dart';
import '../storage/storage_list.dart';
import '../storage/storage_open_title.dart';
import '../storage/storage_phone.dart';
import '../storage/storage_texts.dart';
import '../widgets/settings_ui.dart'
    show SettingsLayout, settingsErrorText;

/// Faire de la place (ADR-0115) : le gestionnaire de stockage de MediaHub, son
/// fonctionnement à l'identique, dans une interface d'Onyx (ADR
/// 2026-12-01-fytroz-le-stockage-fonctionne-comme-celui-de-mediahub).
///
/// Films ou séries, filtrés, triés, cherchés ; un titre, une saison ou une
/// sélection se supprime, jamais sans confirmation. Trois présentations du même
/// état (ADR 2027-01-02-fytroz-le-stockage-en-fiche-et-liste) : la fiche à côté
/// de la liste sur un ordinateur ([StorageDesk]), une liste à une main sur un
/// téléphone ([StoragePhone]), la liste en une colonne ailleurs
/// ([StorageListView]) ; hors de l'ordinateur, un titre s'ouvre sur son écran.
///
/// La page prend toute la largeur de son volet au lieu de la colonne de 820 px
/// des réglages : c'est un tableau. Elle porte donc son propre défilement et
/// ne peut pas être une section empilée sous une autre page.
class StoragePage extends StatefulWidget {
  const StoragePage({super.key, this.openTitle = openStorageTitle});

  /// Ouvre un titre dans le catalogue, par-dessus la page.
  final StorageTitleOpener openTitle;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

/// Le compte actif et l'adresse où partent vraiment les requêtes. Les deux : le
/// temps d'une bascule, le compte est déjà le nouveau et l'adresse encore
/// l'ancienne.
typedef _Source = ({String? account, String server});

_Source _sourceOf(ApiClient api) =>
    (account: api.accountId, server: api.baseUrl);

/// Une page par compte. Les numéros des titres n'ont de sens que chez leur
/// serveur : si l'app en change, tout repart de zéro (liste, sélection, titre
/// ouvert) chez l'autre. Une fenêtre ou un écran ouverts avant gardent le compte
/// de leur page, et ne lisent ni ne suppriment plus rien.
class _StoragePageState extends State<StoragePage> {
  late final ApiClient _api = context.read<ApiClient>();
  late _Source _source = _sourceOf(_api);

  void _onServerChanged() {
    if (!mounted || _sourceOf(_api) == _source) return;
    setState(() => _source = _sourceOf(_api));
  }

  @override
  Widget build(BuildContext context) => _AccountStorage(
        key: ValueKey(_source),
        source: _source,
        onServerChanged: _onServerChanged,
        openTitle: widget.openTitle,
      );
}

class _AccountStorage extends StatefulWidget {
  const _AccountStorage({
    super.key,
    required this.source,
    required this.onServerChanged,
    required this.openTitle,
  });

  /// Le compte et le serveur que montre cette page ; ils ne changent jamais.
  final _Source source;

  /// L'app est passée sur un autre compte.
  final VoidCallback onServerChanged;
  final StorageTitleOpener openTitle;

  @override
  State<_AccountStorage> createState() => _AccountStorageState();
}

class _AccountStorageState extends State<_AccountStorage> {
  late final ApiClient _api = context.read<ApiClient>();
  late final StorageBrowser _browser = StorageBrowser(fetch: _fetch);
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_browser.load());
  }

  @override
  void dispose() {
    _browser.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Refuse de continuer si l'app n'est plus sur le compte de cette page : le
  /// même numéro y est un autre titre. Rien ne réarme ce refus, la page de
  /// l'autre compte est une autre page.
  void _checkAccount() {
    if (_sourceOf(_api) == widget.source) return;
    // Pas tout de suite : la première lecture part pendant une construction.
    scheduleMicrotask(widget.onServerChanged);
    throw const StorageServerChanged();
  }

  Future<StorageList> _fetch() async {
    _checkAccount();
    final list = await _api.getAdminStorage();
    _checkAccount();
    return list;
  }

  Future<StorageDetails> _read(int id) async {
    _checkAccount();
    final details = await _api.getAdminStorageDetails(id);
    _checkAccount();
    return details;
  }

  Future<StorageDeleteReport> _delete(
    int id, {
    required bool stopTracking,
  }) async {
    _checkAccount();
    return _api.deleteAdminStorage(id, stopTracking: stopTracking);
  }

  void _reload() {
    if (mounted) unawaited(_browser.load());
  }

  void _forget(int id) {
    _browser.remove({id});
  }

  // Ce que l'on fait d'un titre

  Future<void> _openDetails(StorageItem item) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => StorageDetailsScreen(
        item: item,
        kind: _browser.kind(shows: item.isShow),
        requestsAvailable: _browser.requestsAvailable,
        trackingChoice: _browser.trackingChoice,
        blocked: _browser.deletionBlockOf(item),
        read: _read,
        delete: _delete,
        onDeleted: () => _forget(item.id),
        onSeasonDeleted: _reload,
        onFailed: _reload,
        onOpenTitle: _openTitle,
      ),
    ));
  }

  /// Une fiche restée ouverte après une bascule de compte ne mène nulle part :
  /// chez l'autre serveur, ce numéro est un autre titre.
  void _openTitle(BuildContext context, StorageItem item) {
    if (_sourceOf(_api) != widget.source) {
      widget.onServerChanged();
      return;
    }
    widget.openTitle(context, item);
  }

  Future<void> _deleteOne(StorageItem item) async {
    final report = await confirmStorageDelete(
      context,
      item: item,
      size: item.size,
      trackingChoice: _browser.trackingChoice,
      blocked: _browser.deletionBlockOf(item),
      delete: _delete,
      onFailed: _reload,
    );
    if (report == null) return;
    _forget(item.id);
    Notices.confirm(storageDeletedText(report));
  }

  Future<void> _deleteSelection() async {
    final targets = _browser.selectedItems;
    if (targets.isEmpty) return;
    // Le bouton est déjà grisé : ceci vaut pour qui arriverait autrement.
    final blocked = _browser.selectionBlock;
    if (blocked != null) {
      Notices.confirm(blocked, error: true);
      return;
    }
    await showStorageBulkDelete(
      context,
      targets: targets,
      trackingChoice: _browser.trackingChoice,
      delete: (item, {required stopTracking}) =>
          _delete(item.id, stopTracking: stopTracking),
      onDeleted: (item) => _forget(item.id),
      onFinished: () {
        if (!mounted) return;
        _browser.clearSelection();
        _reload();
      },
    );
  }

  /// L'appui long coche au doigt. À la télécommande il ouvre les actions : la
  /// barre de sélection est en haut de la liste, hors d'atteinte depuis la
  /// soixantième ligne.
  void _longPress(StorageItem item) {
    if (!TvScope.of(context)) {
      _browser.toggle(item.id);
      return;
    }
    unawaited(_showActions(item));
  }

  Future<void> _showActions(StorageItem item) async {
    final action = await showOnyxDialog<_RowAction>(
      context: context,
      builder: (context) {
        OnyxDialogAction choice(String label, _RowAction action,
                {bool autofocus = false, bool enabled = true}) =>
            OnyxDialogAction(
              label: label,
              autofocus: autofocus,
              onPressed:
                  enabled ? () => Navigator.of(context).pop(action) : null,
            );
        final selected = _browser.selectedCount;
        final blocked = _browser.deletionBlockOf(item);
        return OnyxDialog(
          title: item.title,
          message: blocked ?? storageWatchedSentence(item),
          actions: [
            choice(
              _browser.isSelected(item.id)
                  ? tr('Désélectionner')
                  : tr('Sélectionner'),
              _RowAction.toggle,
              autofocus: true,
            ),
            choice(tr('Supprimer'), _RowAction.delete,
                enabled: blocked == null),
            if (selected > 0) ...[
              choice(tr('Supprimer la sélection ({0})', [selected]),
                  _RowAction.deleteSelection,
                  enabled: _browser.selectionBlock == null),
              choice(tr('Tout désélectionner'), _RowAction.clear),
            ],
          ],
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _RowAction.toggle:
        _browser.toggle(item.id);
      case _RowAction.delete:
        await _deleteOne(item);
      case _RowAction.deleteSelection:
        await _deleteSelection();
      case _RowAction.clear:
        _browser.clearSelection();
    }
  }

  // L'écran

  String? get _error {
    final error = _browser.error;
    if (error == null) return null;
    return settingsErrorText(error, tr('Impossible de charger le stockage.'));
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvScope.of(context);
    final wide = SettingsLayout.maybeOf(context)?.isWide ?? false;
    // Des commandes, quelle que soit leur hauteur, pour le pavé de la Siri
    // Remote (ADR-0122), comme toute page de réglages.
    return TvTouchpadPace.precise(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final desk = !tv && wide && StorageDesk.fits(context, constraints);
          final phone =
              !tv && !wide && constraints.maxWidth < StoragePhone.maxWidth;
          return ListenableBuilder(
            listenable: _browser,
            builder: (context, _) {
              void open(StorageItem item) => unawaited(_openDetails(item));
              void deleteSelection() => unawaited(_deleteSelection());
              if (desk) {
                return StorageDesk(
                  browser: _browser,
                  error: _error,
                  search: _search,
                  detail: _detail,
                  onDeleteSelection: deleteSelection,
                );
              }
              if (phone) {
                return StoragePhone(
                  browser: _browser,
                  error: _error,
                  search: _search,
                  onOpen: open,
                  onDeleteSelection: deleteSelection,
                );
              }
              return StorageListView(
                browser: _browser,
                error: _error,
                search: _search,
                onOpen: open,
                onDelete: (item) => unawaited(_deleteOne(item)),
                onDeleteSelection: deleteSelection,
                onLongPress: _longPress,
              );
            },
          );
        },
      ),
    );
  }

  /// La fiche à côté de la liste.
  Widget _detail(StorageItem item) => StorageDetailView(
        key: ValueKey(item.id),
        item: item,
        kind: _browser.kind(shows: item.isShow),
        requestsAvailable: _browser.requestsAvailable,
        trackingChoice: _browser.trackingChoice,
        blocked: _browser.deletionBlockOf(item),
        read: _read,
        delete: _delete,
        onDeleted: () => _forget(item.id),
        onSeasonDeleted: _reload,
        onFailed: _reload,
        onOpenTitle: _openTitle,
        background: AppColors.surface,
      );
}

enum _RowAction { toggle, delete, deleteSelection, clear }
