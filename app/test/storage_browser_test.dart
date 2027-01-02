import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_browser.dart';
import 'package:onyx/screens/settings/storage/storage_filters.dart';
import 'package:onyx/screens/settings/storage/storage_presets.dart';
import 'package:onyx/screens/settings/storage/storage_query.dart';

// L'état du gestionnaire de stockage : ce qui est affiché, ce qui est coché,
// et ce qui vide l'un ou l'autre.

StorageItem _movie(int id, {int? size, String? title}) => StorageItem(
      id: id,
      isShow: false,
      title: title ?? 'Film $id',
      size: size ?? 1000 - id,
    );

const _show =
    StorageItem(id: 9000, isShow: true, title: 'Dark', size: 70, episodeCount: 8);

StorageList _list(
  List<StorageItem> items, {
  bool requests = true,
  bool tracking = true,
}) =>
    StorageList(
      items: items,
      requestsAvailable: requests,
      trackingChoice: tracking,
    );

void main() {
  late StorageList served;

  Future<StorageBrowser> open(StorageList list) async {
    served = list;
    final browser = StorageBrowser(
      fetch: () async => served,
      clock: () => DateTime(2026, 11, 12),
    );
    addTearDown(browser.dispose);
    await browser.load();
    return browser;
  }

  List<int> ids(StorageBrowser browser) =>
      [for (final item in browser.loaded) item.id];

  test('un titre que MediaHub ne saura pas retirer ne peut pas être supprimé',
      () async {
    const known = StorageItem(
        id: 1, isShow: false, title: 'Alien', size: 3, tmdbId: 348);
    const unknown = StorageItem(id: 2, isShow: false, title: 'Vacances', size: 2);
    final browser = await open(const StorageList(
      items: [known, unknown],
      requestsAvailable: true,
      deletionBlocked: 'Mettez MediaHub à jour.',
    ));
    expect(browser.deletionBlocked, 'Mettez MediaHub à jour.');
    expect(browser.deletionBlockOf(known), 'Mettez MediaHub à jour.');
    expect(browser.deletionBlockOf(unknown), isNull,
        reason: 'sans TMDB, la suppression ne passe pas par MediaHub');

    browser.toggle(2);
    expect(browser.selectionBlock, isNull);
    browser.toggle(1);
    expect(browser.selectionBlock, 'Mettez MediaHub à jour.',
        reason: 'un titre bloqué bloque la sélection entière');

    browser.remove({2});
    expect(browser.deletionBlocked, 'Mettez MediaHub à jour.',
        reason: 'une ligne retirée ne débloque pas les autres');

    served = _list([known]);
    await browser.load();
    expect(browser.deletionBlockOf(known), isNull, reason: 'MediaHub à jour');
  });

  test('les totaux comptent toute la bibliothèque, quels que soient les filtres',
      () async {
    final browser = await open(_list([
      _movie(1, size: 10),
      _movie(2, size: 20),
      _show,
    ]));
    browser.setFilters(const StorageFilters(minSizeGb: 100));

    expect(browser.resultCount, 0);
    expect(browser.resultBytes, 0);
    expect(browser.totalBytes, 100);
    expect(browser.moviesBytes, 30);
    expect(browser.showsBytes, 70);
    expect(browser.moviesCount, 2);
    expect(browser.showsCount, 1);
  });

  test('la liste se montre par paquets de cent', () async {
    final browser = await open(_list([for (var i = 0; i < 250; i++) _movie(i)]));
    expect(browser.loaded, hasLength(100));
    expect(browser.resultCount, 250);
    expect(browser.hasMore, isTrue);

    browser.loadMore();
    expect(browser.loaded, hasLength(200));
    browser.loadMore();
    expect(browser.loaded, hasLength(250));
    expect(browser.hasMore, isFalse);

    browser.toggleSort(StorageSortKey.size);
    expect(browser.loaded, hasLength(100),
        reason: 'une autre question repart du premier paquet');
  });

  group('la sélection', () {
    test('compte ses titres et leur poids', () async {
      final browser =
          await open(_list([_movie(1, size: 10), _movie(2, size: 20)]));
      expect(browser.allSelected, isFalse);

      browser.toggle(1);
      expect(browser.selectedCount, 1);
      expect(browser.selectedBytes, 10);
      expect(browser.allSelected, isNull, reason: 'en partie');

      browser.toggleAll();
      expect(browser.selectedCount, 2);
      expect(browser.selectedBytes, 30);
      expect(browser.allSelected, isTrue);

      browser.toggleAll();
      expect(browser.selectedCount, 0);
      expect(browser.selectedBytes, 0);
    });

    test('« tout sélectionner » ne prend que les lignes affichées', () async {
      final browser =
          await open(_list([for (var i = 0; i < 150; i++) _movie(i)]));
      browser.toggleAll();
      expect(browser.selectedCount, 100);

      browser.loadMore();
      expect(browser.selectedCount, 100, reason: 'charger plus ne la vide pas');
      expect(browser.allSelected, isNull);
    });

    final changes = <String, void Function(StorageBrowser)>{
      'd’onglet': (b) => b.showShows(true),
      'de tri': (b) => b.toggleSort(StorageSortKey.lastPlayed),
      'de filtre': (b) => b.setFilters(const StorageFilters(
          watched: StorageDateFilter(mode: StorageDateMode.never))),
    };
    changes.forEach((what, change) {
      test('se vide quand on change $what', () async {
        final browser = await open(_list([_movie(1), _movie(2)]));
        browser.toggleAll();
        change(browser);
        expect(browser.selectedCount, 0);
        expect(browser.selectedBytes, 0);
      });
    });

    test('perd ce qui a disparu, garde le reste', () async {
      final browser = await open(
          _list([_movie(1, size: 10), _movie(2, size: 20), _movie(3)]));
      browser
        ..toggle(1)
        ..toggle(2);

      served = _list([_movie(1, size: 10), _movie(3)]);
      await browser.load();

      expect([for (final i in browser.selectedItems) i.id], [1]);
      expect(browser.selectedBytes, 10);
    });
  });

  testWidgets('la recherche attend 350 ms après la dernière lettre',
      (tester) async {
    final browser = await open(
        _list([_movie(1, title: 'Alien'), _movie(2, title: 'Brazil')]));
    browser.toggle(1);

    browser.search('a');
    await tester.pump(const Duration(milliseconds: 200));
    browser.search('al');
    await tester.pump(const Duration(milliseconds: 349));
    expect(ids(browser), [1, 2]);
    expect(browser.selectedCount, 1, reason: 'rien n’a encore été cherché');

    await tester.pump(const Duration(milliseconds: 1));
    expect(ids(browser), [1]);
    expect(browser.selectedCount, 0, reason: 'une recherche vide la sélection');
  });

  testWidgets('retaper la même recherche ne vide pas la sélection',
      (tester) async {
    final browser = await open(_list([_movie(1, title: 'Alien')]));
    browser.toggle(1);
    browser.search('x');
    browser.search('');
    await tester.pump(const Duration(milliseconds: 400));
    expect(browser.selectedCount, 1);
  });

  test('un titre supprimé part aussitôt, et les totaux avec lui', () async {
    final browser =
        await open(_list([_movie(1, size: 10), _movie(2, size: 20), _show]));
    browser
      ..toggle(1)
      ..toggle(2)
      ..remove({2});

    expect(ids(browser), [1]);
    expect(browser.totalBytes, 80);
    expect(browser.resultCount, 1);
    expect([for (final i in browser.selectedItems) i.id], [1]);
    expect(browser.trackingChoice, isTrue);
    expect(browser.itemById(2), isNull);
  });

  test('une lecture partie avant une suppression ne rend pas le titre',
      () async {
    final slow = Completer<StorageList>();
    var calls = 0;
    final browser = StorageBrowser(
      fetch: () => ++calls == 1
          ? Future.value(_list([_movie(1), _movie(2)]))
          : slow.future,
    );
    addTearDown(browser.dispose);
    await browser.load();

    final refresh = browser.load();
    browser.remove({2});
    slow.complete(_list([_movie(1), _movie(2)]));
    await refresh;

    expect(ids(browser), [1]);
    expect(browser.loading, isFalse);
  });

  test('une lecture qui échoue garde la liste précédente', () async {
    var fail = false;
    final browser = StorageBrowser(
      fetch: () async => fail ? throw StateError('x') : _list([_movie(1)]),
    );
    addTearDown(browser.dispose);
    await browser.load();
    fail = true;
    await browser.load();

    expect(browser.error, isA<StateError>());
    expect(ids(browser), [1]);
    fail = false;
    await browser.load();
    expect(browser.error, isNull);
  });

  test('le tri et les filtres survivent au changement d’onglet', () async {
    final browser = await open(_list([_movie(1), _show]));
    browser
      ..toggleSort(StorageSortKey.lastPlayed)
      ..setFilters(const StorageFilters(
          watched: StorageDateFilter(mode: StorageDateMode.never)))
      ..showShows(true);
    expect(ids(browser), [9000]);
    expect(browser.sort?.key, StorageSortKey.lastPlayed);
    expect(browser.activeFilterCount, 1);

    browser.resetFilters();
    expect(browser.activeFilterCount, 0);
    expect(browser.shows, isTrue, reason: 'réinitialiser ne change pas le type');
  });

  // Sans les demandes, « jamais demandé » garderait toute la bibliothèque, et
  // l'on supprimerait sur une absence qui ne veut rien dire.
  test('sans les demandes, le filtre et le tri « Demandé » se taisent',
      () async {
    final browser = await open(_list([_movie(1), _movie(2)]));
    browser
      ..setFilters(const StorageFilters(
          requested: StorageDateFilter(mode: StorageDateMode.within)))
      ..toggleSort(StorageSortKey.requested);
    expect(browser.resultCount, 0);

    served = _list([_movie(1), _movie(2)], requests: false);
    await browser.load();
    expect(browser.resultCount, 2);
    expect(browser.activeFilterCount, 0);
    expect(browser.effectiveSort, isNull);
  });

  test('cinq mille titres ne se retrient qu’à une question ou une liste neuve',
      () async {
    final browser = await open(
        _list([for (var i = 0; i < 5000; i++) _movie(i, size: i)]));
    final loaded = browser.loaded;
    browser.toggle(loaded.first.id);
    expect(identical(browser.loaded, loaded), isTrue,
        reason: 'cocher une ligne ne recalcule pas la liste');
  });

  group('les tris tout faits', () {
    final now = DateTime(2026, 11, 12);
    StorageItem film(int id, int size, {DateTime? played, bool? seen}) =>
        StorageItem(
          id: id,
          isShow: false,
          title: 'Film $id',
          size: size,
          lastPlayedAt: played,
          addedAt: now,
          seenByRequesters: seen,
        );
    final library = [
      film(1, 100, played: DateTime(2025, 1, 1), seen: true),
      film(2, 10, played: DateTime(2026, 11, 1), seen: true),
      film(3, 1, seen: false),
      _show,
    ];

    Map<StoragePreset, int> weights(StorageBrowser browser) => {
          for (final weight in browser.presets) weight.preset: weight.bytes,
        };

    test('disent ce que chacun garderait', () async {
      final browser = await open(_list(library));
      expect(weights(browser), {
        StoragePreset.all: 111,
        StoragePreset.never: 1,
        StoragePreset.forgotten: 100,
        StoragePreset.seen: 110,
      });
      for (final weight in browser.presets) {
        browser.showPreset(weight.preset);
        expect(browser.preset, weight.preset);
        expect(browser.resultBytes, weight.bytes, reason: '$weight');
      }
      browser.showShows(true);
      expect(weights(browser)[StoragePreset.all], 70);
    });

    test('laissent « Ajouté » et « Taille » en place', () async {
      const added = StorageDateFilter(mode: StorageDateMode.within);
      final browser = await open(_list(library));
      browser
        ..setFilters(const StorageFilters(added: added))
        ..showPreset(StoragePreset.never);
      expect(browser.filters.added, added);
      expect(browser.activeFilterCount, 2);
      browser.showPreset(StoragePreset.all);
      expect(browser.filters, const StorageFilters(added: added));
    });

    test('un réglage à la main n’est aucun d’eux', () async {
      final browser = await open(_list(library));
      browser.setFilters(const StorageFilters(
          watched:
              StorageDateFilter(mode: StorageDateMode.olderThan, months: 3)));
      expect(browser.preset, isNull);
    });

    test('sans les demandes, ou sans le savoir, pas de « vus par »', () async {
      final without = await open(_list(library, requests: false));
      without.setFilters(const StorageFilters(seenByRequesters: true));
      expect(weights(without).keys, isNot(contains(StoragePreset.seen)));
      expect(without.resultCount, 3, reason: 'le filtre se tait');

      final old = await open(_list([_movie(1), _movie(2)]));
      expect(weights(old).keys, isNot(contains(StoragePreset.seen)));
    });
  });

  test('chaque type a sa moyenne et son plus lourd', () async {
    final browser = await open(
        _list([_movie(1, size: 10), _movie(2, size: 30), _show]));
    final movies = browser.kind(shows: false);
    expect(movies.averageBytes, 20);
    expect(movies.maxBytes, 30);
    expect([for (final item in movies.heaviest) item.id], [2, 1]);
    expect(browser.kind(shows: true).maxBytes, 70);
  });

  test('la place libre suit la sélection, puis la suppression', () async {
    final browser = await open(StorageList(
      items: [_movie(1, size: 10), _movie(2, size: 30)],
      requestsAvailable: true,
      space: const StorageSpace(totalBytes: 100, freeBytes: 20),
    ));
    browser.toggle(2);
    expect(browser.freeAfterSelection, 50);
    browser.remove({2});
    expect(browser.space!.freeBytes, 50);
    expect(const StorageSpace(totalBytes: 100, freeBytes: 90)
        .freeing(50)
        .freeBytes, 100, reason: 'jamais plus que le disque');
  });

  test('retourner la taille ne redit pas l’ordre déjà affiché', () async {
    final browser = await open(_list([_movie(1, size: 10), _movie(2, size: 30)]));
    browser.turnSort(StorageSortKey.size);
    expect(ids(browser), [1, 2]);
    browser.turnSort(StorageSortKey.size);
    expect(ids(browser), [2, 1]);
    expect(browser.effectiveSort, isNull);
    browser.turnSort(StorageSortKey.added);
    expect(browser.effectiveSort,
        const StorageSort(StorageSortKey.added, descending: true));
  });
}
