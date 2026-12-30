import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/search/search_layout.dart';
import 'package:onyx/services/collection_search.dart';

import 'support/search_catalog_fakes.dart';

/// Les sagas d'une recherche (ADR
/// 2026-12-30-fytroz-la-saga-dans-la-recherche) : quand le serveur est
/// interrogé, et ce que l'écran en montre en attendant sa réponse.
void main() {
  const pause = Duration(milliseconds: 350);

  late SearchCatalogApi api;
  late CollectionSearch search;

  setUp(() {
    final potter = sagaMatch(1241, 'Harry Potter - Saga', owned: 8);
    api = SearchCatalogApi(sagas: {
      'harry': [potter, sagaMatch(5, 'L’inspecteur Harry - Saga', owned: 1)],
      'harry p': [potter],
    });
    search = CollectionSearch(api, debounce: pause);
  });
  tearDown(() => search.dispose());

  List<String> shown(String query) =>
      [for (final saga in search.resultsFor(query)) saga.info.name];

  testWidgets('une seule requête, à la pause dans la frappe', (tester) async {
    search.search('h');
    await tester.pump(pause * 2);
    search.search('har');
    await tester.pump(pause ~/ 2);
    search.search('harry');
    await tester.pump(pause);

    expect(api.askedSagas, ['harry']);
    expect(shown('harry'), hasLength(2));
  });

  testWidgets(
      'en attendant la suite, la saga qui répond encore reste à l’écran',
      (tester) async {
    search.search('harry');
    await tester.pump(pause);
    search.search('harry p');

    expect(shown('harry p'), ['Harry Potter - Saga']);
    expect(shown('dune'), isEmpty);
    expect(shown(''), isEmpty);

    // La réponse arrive : un test ne se termine pas sur une minuterie en cours.
    await tester.pump(pause);
    expect(api.askedSagas, ['harry', 'harry p']);
    expect(shown('harry p'), ['Harry Potter - Saga']);
  });

  test('chaque pastille ne garde que les sagas de son côté', () {
    final sagas = [
      sagaMatch(1, 'Des films ici', owned: 2),
      sagaMatch(2, 'La série ici', related: true),
      sagaMatch(3, 'Rien ici'),
    ];
    (List<int>, List<int>) ids(SearchFilter filter) {
      final layout = SagaLayout.of(sagas, filter);
      return (
        [for (final saga in layout.home) saga.info.id],
        [for (final saga in layout.away) saga.info.id],
      );
    }

    final all = ids(SearchFilter.all);
    expect(all.$1, [1, 2]);
    expect(all.$2, [3]);
    expect(ids(SearchFilter.movies).$1, [1, 2]);
    expect(ids(SearchFilter.movies).$2, isEmpty);
    expect(ids(SearchFilter.unavailable).$1, isEmpty);
    expect(ids(SearchFilter.unavailable).$2, [3]);
    expect(SagaLayout.of(sagas, SearchFilter.shows).isEmpty, isTrue);
  });

  testWidgets('un serveur plus ancien n’est pas interrogé', (tester) async {
    api.knowsCollections = false;
    search.search('harry');
    await tester.pump(pause);

    expect(api.askedSagas, isEmpty);
    expect(shown('harry'), isEmpty);
  });
}
