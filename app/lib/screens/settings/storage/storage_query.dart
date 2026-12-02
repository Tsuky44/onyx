import '../../../models/storage_admin.dart';
import 'storage_filters.dart';

/// Le tri, les filtres et la recherche du gestionnaire de stockage, à
/// l'identique de MediaHub (`lib/services/storage-list.ts`). Le serveur d'Onyx
/// rend toute la bibliothèque en une fois : tout se calcule ici, sans
/// aller-retour.

enum StorageSortKey { size, lastPlayed, requested }

/// Le tri choisi d'un clic sur une colonne. Nul partout ailleurs : le tri par
/// défaut, la taille décroissante.
class StorageSort {
  const StorageSort(this.key, {required this.descending});

  final StorageSortKey key;
  final bool descending;

  /// Ce que devient le tri après un clic sur la colonne [key] : décroissant,
  /// puis croissant, puis retour au tri par défaut.
  static StorageSort? toggled(StorageSort? current, StorageSortKey key) {
    if (current == null || current.key != key) {
      return StorageSort(key, descending: true);
    }
    return current.descending ? StorageSort(key, descending: false) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is StorageSort &&
      other.key == key &&
      other.descending == descending;

  @override
  int get hashCode => Object.hash(key, descending);
}

/// Un titre prêt à trier : son titre en minuscules et ses dates en
/// millisecondes, calculés une fois à la lecture de la liste. Sur 5000 titres,
/// les recalculer à chaque comparaison du tri se sentait à la frappe.
class StorageEntry {
  StorageEntry(this.item, this.order)
      : foldedTitle = item.title.toLowerCase(),
        addedMs = item.addedAt?.millisecondsSinceEpoch,
        playedMs = item.lastPlayedAt?.millisecondsSinceEpoch,
        requestedMs = item.requestedAt?.millisecondsSinceEpoch;

  final StorageItem item;

  /// La place dans la liste du serveur. Deux titres égaux la gardent : le tri
  /// de JavaScript est stable, `List.sort` de Dart ne promet pas de l'être.
  final int order;
  final String foldedTitle;
  final int? addedMs;
  final int? playedMs;
  final int? requestedMs;

  static List<StorageEntry> indexOf(List<StorageItem> items) => [
        for (var i = 0; i < items.length; i++) StorageEntry(items[i], i),
      ];
}

/// Les titres que la question garde, dans l'ordre, et leur poids cumulé.
class StorageResult {
  const StorageResult(this.items, this.bytes);

  static const empty = StorageResult([], 0);

  final List<StorageItem> items;
  final int bytes;
}

/// La question posée à la bibliothèque.
class StorageQuery {
  const StorageQuery({
    this.shows = false,
    this.search = '',
    this.filters = const StorageFilters(),
    this.sort,
  });

  /// Un seul type à la fois : les séries, ou les films.
  final bool shows;
  final String search;
  final StorageFilters filters;
  final StorageSort? sort;

  StorageResult apply(List<StorageEntry> library, {required DateTime now}) {
    final needle = search.trim().toLowerCase();
    final minBytes = filters.minBytes;
    final watched = filters.watched.testAt(now);
    final requested = filters.requested.testAt(now);
    final added = filters.added.testAt(now);

    final rows = <StorageEntry>[
      for (final row in library)
        if (row.item.isShow == shows &&
            (needle.isEmpty || row.foldedTitle.contains(needle)) &&
            row.item.size >= minBytes &&
            added(row.addedMs) &&
            watched(row.playedMs) &&
            requested(row.requestedMs))
          row,
    ]..sort(_comparator());

    var bytes = 0;
    for (final row in rows) {
      bytes += row.item.size;
    }
    return StorageResult(
      List.unmodifiable([for (final row in rows) row.item]),
      bytes,
    );
  }

  Comparator<StorageEntry> _comparator() {
    final key = sort?.key ?? StorageSortKey.size;
    final sign = (sort?.descending ?? true) ? -1 : 1;
    int? value(StorageEntry row) => switch (key) {
          StorageSortKey.size => row.item.size,
          StorageSortKey.lastPlayed => row.playedMs,
          StorageSortKey.requested => row.requestedMs,
        };
    return (a, b) {
      final compared = sign * _compare(value(a), value(b));
      return compared != 0 ? compared : a.order.compareTo(b.order);
    };
  }

  /// Une date absente vaut moins l'infini : dernière d'un tri décroissant,
  /// première d'un tri croissant.
  static int _compare(int? a, int? b) {
    if (a == null) return b == null ? 0 : -1;
    if (b == null) return 1;
    return a.compareTo(b);
  }
}
