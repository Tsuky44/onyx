import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_filters.dart';
import 'package:onyx/screens/settings/storage/storage_query.dart';

// Le tri et les filtres du gestionnaire de stockage : les mêmes résultats que
// ceux de MediaHub (`storage-filters.ts`, `storage-list.ts`).

const _gb = 1024 * 1024 * 1024;

final _now = DateTime(2026, 11, 12, 12);

StorageItem _item(
  String title, {
  bool show = false,
  int size = 0,
  DateTime? played,
  DateTime? added,
  DateTime? requested,
}) =>
    StorageItem(
      id: title.hashCode,
      isShow: show,
      title: title,
      size: size,
      lastPlayedAt: played,
      addedAt: added,
      requests: [
        if (requested != null)
          StorageRequest(
              requester: 'max', status: 'available', requestedAt: requested),
      ],
    );

List<String> _titles(List<StorageItem> library, StorageQuery query) => query
    .apply(StorageEntry.indexOf(library), now: _now)
    .items
    .map((item) => item.title)
    .toList();

void main() {
  group('les mois sont ceux du calendrier, comme setMonth en JavaScript', () {
    // Relevé de Node : `d.setMonth(d.getMonth() - n)` sur une date locale.
    final cases = [
      (DateTime(2026, 11, 12), 6, DateTime(2026, 5, 12)),
      (DateTime(2026, 1, 15), 1, DateTime(2025, 12, 15)),
      (DateTime(2026, 12, 1), 240, DateTime(2006, 12, 1)),
      // Le 31 d'un mois qui n'en a pas déborde sur le suivant.
      (DateTime(2026, 3, 31), 1, DateTime(2026, 3, 3)),
      (DateTime(2026, 3, 30), 1, DateTime(2026, 3, 2)),
      (DateTime(2024, 3, 31), 1, DateTime(2024, 3, 2)),
      (DateTime(2026, 5, 31), 3, DateTime(2026, 3, 3)),
      (DateTime(2026, 12, 31), 6, DateTime(2026, 7, 1)),
      (DateTime(2026, 10, 31), 8, DateTime(2026, 3, 3)),
      (DateTime(2026, 1, 31), 23, DateTime(2024, 3, 2)),
    ];
    for (final (now, months, expected) in cases) {
      test('$now moins $months mois', () {
        expect(storageMonthsAgo(months, now), expected);
      });
    }

    test('l’heure est gardée', () {
      expect(storageMonthsAgo(1, DateTime(2026, 5, 4, 10, 20, 30, 456)),
          DateTime(2026, 4, 4, 10, 20, 30, 456));
    });
  });

  group('un filtre de date', () {
    final old = DateTime(2026, 5, 12, 11, 59).millisecondsSinceEpoch;
    final edge = DateTime(2026, 5, 12, 12).millisecondsSinceEpoch;
    final recent = DateTime(2026, 11).millisecondsSinceEpoch;

    List<bool> keeps(StorageDateMode mode) {
      final test = StorageDateFilter(mode: mode).testAt(_now);
      return [test(null), test(old), test(edge), test(recent)];
    }

    test('any garde tout', () {
      expect(keeps(StorageDateMode.any), [true, true, true, true]);
    });
    test('never ne garde que l’absence de date', () {
      expect(keeps(StorageDateMode.never), [true, false, false, false]);
    });
    test('olderThan exclut l’absence et la borne exacte', () {
      expect(keeps(StorageDateMode.olderThan), [false, true, false, false]);
    });
    test('olderOrNever garde aussi l’absence', () {
      expect(keeps(StorageDateMode.olderOrNever), [true, true, false, false]);
    });
    test('within garde la borne exacte, pas l’absence', () {
      expect(keeps(StorageDateMode.within), [false, false, true, true]);
    });
  });

  test('le nombre de mois se borne de 1 à 240, une saisie vide ne change rien',
      () {
    expect(parseStorageMonths('12'), 12);
    expect(parseStorageMonths(' 1 '), 1);
    expect(parseStorageMonths('999'), 240);
    expect(parseStorageMonths('0'), isNull);
    expect(parseStorageMonths(''), isNull);
    expect(parseStorageMonths('abc'), isNull);
  });

  test('les filtres posés se comptent un par un', () {
    expect(const StorageFilters().activeCount, 0);
    expect(
      const StorageFilters(
        watched: StorageDateFilter(mode: StorageDateMode.never),
        added: StorageDateFilter(mode: StorageDateMode.within, months: 3),
        minSizeGb: 10,
      ).activeCount,
      3,
    );
  });

  group('les filtres', () {
    final library = [
      _item('Alien',
          size: 12 * _gb,
          played: DateTime(2025),
          added: DateTime(2024),
          requested: DateTime(2024)),
      _item('Brazil', size: 2 * _gb, added: DateTime(2026, 10)),
      _item('Chinatown',
          size: 10 * _gb, played: DateTime(2026, 11), added: DateTime(2024)),
      _item('Dark', show: true, size: 80 * _gb, added: DateTime(2024)),
    ];

    List<String> titles(StorageFilters filters, {bool shows = false}) =>
        _titles(library, StorageQuery(filters: filters, shows: shows));

    test('un seul type à la fois', () {
      expect(titles(const StorageFilters()), ['Alien', 'Chinatown', 'Brazil']);
      expect(titles(const StorageFilters(), shows: true), ['Dark']);
    });

    test('regardé, demandé et ajouté se cumulent', () {
      const idle = StorageDateFilter(mode: StorageDateMode.olderOrNever);
      const old = StorageDateFilter(mode: StorageDateMode.olderThan);
      expect(titles(const StorageFilters(watched: idle)), ['Alien', 'Brazil']);
      expect(titles(const StorageFilters(watched: idle, added: old)), ['Alien']);
      expect(
        titles(const StorageFilters(
            requested: StorageDateFilter(mode: StorageDateMode.never))),
        ['Chinatown', 'Brazil'],
      );
    });

    test('la taille minimale se compte en Gio, borne comprise', () {
      expect(titles(const StorageFilters(minSizeGb: 10)),
          ['Alien', 'Chinatown']);
      expect(titles(const StorageFilters(minSizeGb: 20)), isEmpty);
    });

    test('la recherche ignore la casse et les espaces du bord', () {
      expect(_titles(library, const StorageQuery(search: '  aL')), ['Alien']);
      expect(_titles(library, const StorageQuery(search: 'zzz')), isEmpty);
    });

    test('le poids cumulé est celui de tous les résultats', () {
      final result = const StorageQuery()
          .apply(StorageEntry.indexOf(library), now: _now);
      expect(result.bytes, 24 * _gb);
    });
  });

  group('le tri', () {
    final library = [
      _item('Moyen', size: 5, played: DateTime(2026, 3)),
      _item('Petit', size: 1),
      _item('Gros', size: 9, played: DateTime(2026, 1)),
      _item('Petit bis', size: 1, requested: DateTime(2026, 2)),
    ];

    List<String> sorted(StorageSort? sort) =>
        _titles(library, StorageQuery(sort: sort));

    test('par défaut, la taille décroissante', () {
      expect(sorted(null), ['Gros', 'Moyen', 'Petit', 'Petit bis']);
    });

    test('deux titres égaux gardent l’ordre du serveur, dans les deux sens',
        () {
      expect(sorted(const StorageSort(StorageSortKey.size, descending: false)),
          ['Petit', 'Petit bis', 'Moyen', 'Gros']);
    });

    test('une date absente vaut moins l’infini', () {
      expect(
        sorted(const StorageSort(StorageSortKey.lastPlayed, descending: true)),
        ['Moyen', 'Gros', 'Petit', 'Petit bis'],
      );
      expect(
        sorted(const StorageSort(StorageSortKey.lastPlayed, descending: false)),
        ['Petit', 'Petit bis', 'Gros', 'Moyen'],
      );
      expect(
        sorted(const StorageSort(StorageSortKey.requested, descending: true))
            .first,
        'Petit bis',
      );
    });

    test('un clic décroît, un deuxième croît, un troisième rend le défaut', () {
      const key = StorageSortKey.lastPlayed;
      final first = StorageSort.toggled(null, key);
      expect(first, const StorageSort(key, descending: true));
      final second = StorageSort.toggled(first, key);
      expect(second, const StorageSort(key, descending: false));
      expect(StorageSort.toggled(second, key), isNull);
      expect(StorageSort.toggled(second, StorageSortKey.size),
          const StorageSort(StorageSortKey.size, descending: true),
          reason: 'une autre colonne repart du décroissant');
    });
  });

  test('« Ajouté » trie aussi, l’inconnu en dernier', () {
    final library = [
      _item('Inconnu'),
      _item('Ancien', added: DateTime(2025)),
      _item('Récent', added: DateTime(2026)),
    ];
    expect(
      _titles(
        library,
        const StorageQuery(
          shows: false,
          sort: StorageSort(StorageSortKey.added, descending: true),
        ),
      ),
      ['Récent', 'Ancien', 'Inconnu'],
    );
  });
}
