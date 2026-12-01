import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/storage_admin.dart';
import 'storage_filters.dart';
import 'storage_query.dart';

/// L'état du gestionnaire de stockage, sans écran : la liste du serveur, la
/// question posée (type, recherche, filtres, tri), ce qui est affiché et ce
/// qui est coché.
///
/// Les résultats se calculent quand la question ou la liste change, jamais
/// pendant une construction : une bibliothèque de 5000 titres ne se retrie pas
/// à chaque image.
class StorageBrowser extends ChangeNotifier {
  StorageBrowser({
    required Future<StorageList> Function() fetch,
    DateTime Function() clock = DateTime.now,
  })  : _fetch = fetch,
        _clock = clock;

  /// La liste se montre par paquets, comme dans MediaHub.
  static const int pageSize = 100;

  /// L'attente après la dernière lettre tapée avant de chercher.
  static const Duration searchDelay = Duration(milliseconds: 350);

  final Future<StorageList> Function() _fetch;
  final DateTime Function() _clock;

  StorageList? _list;
  List<StorageEntry> _entries = const [];
  Object? _error;
  bool _loading = false;
  int _request = 0;
  bool _disposed = false;

  bool _shows = false;
  String _searchText = '';
  String _search = '';
  Timer? _searchTimer;
  StorageFilters _filters = const StorageFilters();
  StorageSort? _sort;

  StorageResult _result = StorageResult.empty;
  int _shown = pageSize;
  List<StorageItem> _loaded = const [];

  Set<int> _selected = const {};
  int _selectedBytes = 0;

  int _moviesBytes = 0;
  int _showsBytes = 0;
  int _moviesCount = 0;
  int _showsCount = 0;

  // La liste

  /// Vrai dès qu'une liste est arrivée, même si la suivante a échoué.
  bool get hasList => _list != null;
  bool get loading => _loading;

  /// La dernière erreur de lecture ; la liste précédente reste affichée.
  Object? get error => _error;
  bool get isEmptyLibrary => _entries.isEmpty;

  bool get requestsAvailable => _list?.requestsAvailable ?? false;
  bool get trackingChoice => _list?.trackingChoice ?? false;

  /// Pourquoi le serveur ne pourra rien supprimer ; vide, il le peut.
  String get deletionBlocked => _list?.deletionBlocked ?? '';

  /// Pourquoi [item] ne peut pas être supprimé ; nul, il le peut. Un titre sans
  /// TMDB ne passe pas par MediaHub : rien ne le bloque.
  String? deletionBlockOf(StorageItem item) =>
      deletionBlocked.isEmpty || item.tmdbId <= 0 ? null : deletionBlocked;

  /// Pourquoi la sélection ne peut pas partir : un titre bloqué y suffit.
  String? get selectionBlock {
    for (final item in selectedItems) {
      final reason = deletionBlockOf(item);
      if (reason != null) return reason;
    }
    return null;
  }

  /// Le titre [id] tel que la dernière lecture l'a rendu ; nul s'il n'est
  /// plus là.
  StorageItem? itemById(int id) {
    for (final entry in _entries) {
      if (entry.item.id == id) return entry.item;
    }
    return null;
  }

  int get totalBytes => _moviesBytes + _showsBytes;
  int get moviesBytes => _moviesBytes;
  int get showsBytes => _showsBytes;
  int get moviesCount => _moviesCount;
  int get showsCount => _showsCount;

  // La question

  bool get shows => _shows;

  /// Ce qui est écrit dans le champ, avant même que la recherche parte.
  String get searchText => _searchText;
  StorageFilters get filters => _filters;
  StorageSort? get sort => _sort;

  /// Les filtres réellement appliqués. Sans les demandes (MediaHub muet ou
  /// absent), « jamais demandé » garderait toute la bibliothèque : le filtre
  /// « Demandé » se tait plutôt que de faire supprimer sur une absence.
  StorageFilters get effectiveFilters => requestsAvailable
      ? _filters
      : _filters.copyWith(requested: const StorageDateFilter());

  StorageSort? get effectiveSort =>
      !requestsAvailable && _sort?.key == StorageSortKey.requested
          ? null
          : _sort;

  int get activeFilterCount => effectiveFilters.activeCount;

  // Les résultats

  int get resultCount => _result.items.length;
  int get resultBytes => _result.bytes;

  /// Les lignes affichées : les premières des résultats, par paquets.
  List<StorageItem> get loaded => _loaded;
  bool get hasMore => _loaded.length < _result.items.length;

  // La sélection

  int get selectedCount => _selected.length;
  int get selectedBytes => _selectedBytes;
  bool isSelected(int id) => _selected.contains(id);

  /// Les titres cochés, dans l'ordre de la liste.
  List<StorageItem> get selectedItems =>
      [for (final item in _loaded) if (_selected.contains(item.id)) item];

  /// L'état de « tout sélectionner » : vrai si toutes les lignes affichées
  /// sont cochées, nul si quelques-unes le sont, faux sinon.
  bool? get allSelected {
    if (_selected.isEmpty || _loaded.isEmpty) return false;
    return _loaded.every((item) => _selected.contains(item.id)) ? true : null;
  }

  // Ce que l'écran demande

  /// Lit la liste. La question reste la même ; la sélection perd ce qui a
  /// disparu. Une réponse dépassée par une autre lecture est ignorée.
  Future<void> load() async {
    final request = ++_request;
    _loading = true;
    _notify();
    try {
      final list = await _fetch();
      if (_disposed || request != _request) return;
      _list = list;
      _error = null;
      _entries = StorageEntry.indexOf(list.items);
      _loading = false;
      _recount();
      _recompute(keepShown: true);
    } catch (e) {
      if (_disposed || request != _request) return;
      _error = e;
      _loading = false;
    }
    _notify();
  }

  /// Passe aux films ou aux séries. La recherche, les filtres et le tri
  /// restent posés, comme dans MediaHub.
  void showShows(bool shows) {
    if (_shows == shows) return;
    _shows = shows;
    _ask();
  }

  /// La recherche par titre, [searchDelay] après la dernière lettre.
  void search(String text) {
    if (_searchText == text) return;
    final emptiedOrFilled = _searchText.isEmpty != text.isEmpty;
    _searchText = text;
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDelay, () {
      if (_disposed || _search == _searchText) return;
      _search = _searchText;
      _ask();
    });
    // La croix du champ apparaît et disparaît sans attendre la recherche.
    if (emptiedOrFilled) _notify();
  }

  void setFilters(StorageFilters filters) {
    if (_filters == filters) return;
    _filters = filters;
    _ask();
  }

  /// Retire tous les filtres.
  void resetFilters() => setFilters(const StorageFilters());

  /// Un clic sur une colonne (voir [StorageSort.toggled]).
  void toggleSort(StorageSortKey key) {
    _sort = StorageSort.toggled(effectiveSort, key);
    _ask();
  }

  void loadMore() {
    if (!hasMore) return;
    _shown += pageSize;
    _cut();
    _notify();
  }

  void toggle(int id) {
    final next = {..._selected};
    if (!next.remove(id)) next.add(id);
    _select(next);
    _notify();
  }

  /// Coche toutes les lignes affichées, ou les décoche si elles le sont déjà
  /// toutes.
  void toggleAll() {
    _select(allSelected == true
        ? const {}
        : {for (final item in _loaded) item.id});
    _notify();
  }

  void clearSelection() {
    if (_selected.isEmpty) return;
    _select(const {});
    _notify();
  }

  /// Retire des titres supprimés sans relire le serveur : la ligne disparaît
  /// et les totaux suivent aussitôt.
  void remove(Set<int> ids) {
    final list = _list;
    if (list == null || ids.isEmpty) return;
    final kept = [
      for (final item in list.items)
        if (!ids.contains(item.id)) item,
    ];
    if (kept.length == list.items.length) return;
    _list = StorageList(
      items: kept,
      requestsAvailable: list.requestsAvailable,
      trackingChoice: list.trackingChoice,
      deletionBlocked: list.deletionBlocked,
    );
    // Une lecture partie avant la suppression rendrait le titre supprimé.
    _request++;
    _loading = false;
    _entries = StorageEntry.indexOf(kept);
    _recount();
    _recompute(keepShown: true);
    _notify();
  }

  // Le calcul

  /// Une autre question : la liste repart du premier paquet, et la sélection
  /// se vide. Garder des titres cochés hors de vue ferait supprimer ce qu'on
  /// ne voit plus.
  void _ask() {
    _select(const {});
    _recompute(keepShown: false);
    _notify();
  }

  void _recompute({required bool keepShown}) {
    _result = StorageQuery(
      shows: _shows,
      search: _search,
      filters: effectiveFilters,
      sort: effectiveSort,
    ).apply(_entries, now: _clock());
    if (!keepShown) _shown = pageSize;
    _cut();
  }

  /// Coupe les résultats au paquet affiché, et la sélection à ce qui s'y
  /// trouve encore.
  void _cut() {
    final all = _result.items;
    _loaded = all.length <= _shown ? all : all.sublist(0, _shown);
    if (_selected.isEmpty) return;
    _select({
      for (final item in _loaded)
        if (_selected.contains(item.id)) item.id,
    });
  }

  void _select(Set<int> ids) {
    _selected = ids;
    var bytes = 0;
    if (ids.isNotEmpty) {
      for (final item in _loaded) {
        if (ids.contains(item.id)) bytes += item.size;
      }
    }
    _selectedBytes = bytes;
  }

  void _recount() {
    _moviesBytes = _showsBytes = _moviesCount = _showsCount = 0;
    for (final entry in _entries) {
      if (entry.item.isShow) {
        _showsBytes += entry.item.size;
        _showsCount++;
      } else {
        _moviesBytes += entry.item.size;
        _moviesCount++;
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimer?.cancel();
    super.dispose();
  }
}
