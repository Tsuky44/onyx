import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/home_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/library/collection_screen.dart';
import 'package:onyx/screens/library/widgets/saga_step_marker.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/download_manager.dart';
import 'package:onyx/widgets/global/media_detail_widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';
import 'support/search_catalog_fakes.dart';

/// La page d'une saga et ce que l'assistant ajoute autour (ADR
/// 2026-12-30-fytroz-la-saga-dans-la-recherche).
///
/// Demande de l'utilisateur : « si une ia est connectée au serveur il pourrait
/// rajouter des trucs, que ça fasse un peu penser à l'interface des listes ».
CatalogItem _title(int id, String title,
        {int? localId, MediaType type = MediaType.movie}) =>
    CatalogItem(tmdbId: id, title: title, localId: localId, mediaType: type);

final _spinOffs = CollectionGroup(name: 'Films dérivés', titles: [
  _title(259316, 'Les Animaux fantastiques'),
]);

class _SagaApi extends SearchCatalogApi {
  _SagaApi({this.extras = const [], this.parts, List<HomeMediaItem>? movies})
      : super(
            movies: movies ??
                [libraryMovie(1, 'Harry Potter 1', finished: true)]);

  final List<CatalogItem>? parts;

  final List<CollectionGroup> extras;

  /// Ce que l'assistant répond ; nul, il échoue.
  CollectionExtras? answer =
      CollectionExtras(groups: [_spinOffs], remaining: 7);
  int completions = 0;

  /// Les demandes groupées reçues.
  final List<SagaRequestScope> askedScopes = [];

  @override
  Future<WatchListRequestResult> requestCollection(
      int collectionTmdbId, SagaRequestScope scope) async {
    askedScopes.add(scope);
    final titles = [
      _title(672, 'Harry Potter 2'),
      if (scope == SagaRequestScope.all) ..._spinOffs.titles,
    ];
    return WatchListRequestResult(
      requested: titles.length,
      alreadyRequested: 0,
      available: 0,
      failed: 0,
      items: [
        for (final title in titles)
          WatchListRequestOutcome(
            itemId: 0,
            title: title.title,
            tmdbId: title.tmdbId,
            outcome: WatchListRequestOutcomeKind.requested,
          ),
      ],
    );
  }

  @override
  Future<CollectionDetails> getCollectionDetails(int collectionTmdbId) async =>
      CollectionDetails(
        id: collectionTmdbId,
        name: 'Harry Potter - Saga',
        parts: parts ??
            [
              _title(671, 'Harry Potter 1', localId: 1),
              _title(672, 'Harry Potter 2'),
            ],
        extras: extras,
      );

  @override
  Future<CollectionExtras> completeCollection(int collectionTmdbId) async {
    completions++;
    final answer = this.answer;
    if (answer == null) {
      final request = RequestOptions(path: '/');
      throw DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 429,
          data: {'error': 'Limite du jour atteinte.'},
        ),
      );
    }
    return answer;
  }
}

Future<WatchListsProvider> _pump(WidgetTester tester, _SagaApi api,
    {bool assistant = true,
    double width = 1400,
    Permissions permissions = const Permissions()}) async {
  final auth = FakeAuth(api, permissions);
  addTearDown(auth.dispose);
  final lists = WatchListsProvider(api)..debugMarkSupported();
  if (assistant) lists.debugMarkAssistant();
  addTearDown(lists.dispose);
  await tester.binding.setSurfaceSize(Size(width, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<WatchListsProvider>.value(value: lists),
      ChangeNotifierProvider<DownloadManager>.value(
          value: DownloadManager.instance),
      ChangeNotifierProvider(create: (_) => HomeProvider(api)),
      ChangeNotifierProvider(create: (_) => LibraryProvider(api)),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
    ],
    child: const MaterialApp(home: CollectionScreen(collectionId: 1241)),
  ));
  await tester.pumpAndSettle();
  return lists;
}

List<String> _posters(WidgetTester tester) => [
      for (final card in tester
          .widgetList<CatalogPosterCard>(find.byType(CatalogPosterCard)))
        card.item.title,
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('sans ajout, la saga est une seule grille dans l’ordre reçu',
      (tester) async {
    await _pump(tester, _SagaApi(), assistant: false);

    expect(_posters(tester), ['Harry Potter 1', 'Harry Potter 2']);
    expect(find.text('Les films de la saga'), findsNothing);
    expect(find.text('Compléter la saga'), findsNothing,
        reason: 'pas d’assistant pour ce compte');
  });

  /// Demande de l'utilisateur : « on voit pas ceux qui sont vus dans la saga,
  /// ça doit être vraiment visible » (maquette « Parcours »).
  for (final width in [1400.0, 390.0]) {
    testWidgets('le parcours montre ce qui est vu, sur $width de large',
        (tester) async {
      await _pump(
        tester,
        _SagaApi(
          parts: [
            for (var i = 1; i <= 4; i++)
              _title(670 + i, 'Harry Potter $i', localId: i),
          ],
          movies: [
            libraryMovie(1, 'Harry Potter 1', finished: true),
            libraryMovie(2, 'Harry Potter 2', finished: true),
            libraryMovie(3, 'Harry Potter 3', watchedSeconds: 3000),
            libraryMovie(4, 'Harry Potter 4'),
          ],
        ),
        assistant: false,
        width: width,
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('2 films vus'), findsOneWidget);
      expect(find.byType(SagaWatchedDisc), findsNWidgets(2));
      expect(find.text('Vu'), findsNWidgets(2));
      expect(find.text('En cours'), findsOneWidget);
      expect(find.text('À voir'), findsOneWidget);
      expect(find.text('Reprendre Harry Potter 3'), findsOneWidget);
      expect([
        for (final card in tester
            .widgetList<CatalogPosterCard>(find.byType(CatalogPosterCard)))
          card.seen,
      ], [
        true,
        true,
        false,
        false,
      ]);
    });
  }

  testWidgets(
      'l’assistant ajoute ses catégories sous les films, comme une liste',
      (tester) async {
    final api = _SagaApi();
    final lists = await _pump(tester, api);

    await tester.tap(find.text('Compléter la saga'));
    await tester.pumpAndSettle();

    expect(api.completions, 1);
    expect(lists.assistant.remaining, 7);
    expect(find.text('Les films de la saga'), findsOneWidget);
    expect(find.text('2 titres · 1 vu'), findsOneWidget);
    expect(find.text('Films dérivés'), findsOneWidget);
    expect(_posters(tester),
        ['Harry Potter 1', 'Harry Potter 2', 'Les Animaux fantastiques']);

    // Un appui sur l'en-tête replie la catégorie.
    await tester.tap(find.text('Films dérivés'));
    await tester.pumpAndSettle();
    expect(_posters(tester), ['Harry Potter 1', 'Harry Potter 2']);
  });

  testWidgets(
      'ce qu’un autre compte a demandé est déjà là, assistant ou non',
      (tester) async {
    final api = _SagaApi(extras: [_spinOffs]);
    await _pump(tester, api, assistant: false);

    expect(find.text('Films dérivés'), findsOneWidget);
    expect(api.completions, 0);
  });

  testWidgets('un refus se dit, et laisse la saga en place', (tester) async {
    await _pump(tester, _SagaApi()..answer = null);
    await tester.tap(find.text('Compléter la saga'));
    await tester.pumpAndSettle();

    expect(find.text('Limite du jour atteinte.'), findsOneWidget);
    expect(_posters(tester), ['Harry Potter 1', 'Harry Potter 2']);
  });

  testWidgets('rien à ajouter : l’assistant le dit', (tester) async {
    await _pump(
        tester, _SagaApi()..answer = const CollectionExtras(groups: []));
    await tester.tap(find.text('Compléter la saga'));
    await tester.pumpAndSettle();

    expect(find.text('L’assistant n’a rien trouvé d’autre dans cet univers.'),
        findsOneWidget);
  });

  /// Demande de l'utilisateur : « met aussi un bouton pour tout dl d'un coup »
  /// (ADR 2026-12-30-fytroz-demander-une-saga-d-un-coup).
  group('« Tout demander »', () {
    const canAsk = Permissions(requestMedia: true);
    setUp(NoticeBench.reset);

    testWidgets('demande les films absents, qui passent à « Demandé »',
        (tester) async {
      final api = _SagaApi();
      await _pump(tester, api, assistant: false, permissions: canAsk);
      expect(find.text('Indispo'), findsOneWidget);

      await tester.tap(find.text('Tout demander'));
      await tester.pumpAndSettle();
      expect(find.text('1 film de la saga'), findsOneWidget);
      await tester.tap(find.text('Demander'));
      await tester.pumpAndSettle();

      expect(api.askedScopes, [SagaRequestScope.films]);
      expect(find.text('Demandes envoyées'), findsOneWidget,
          reason: 'le récapitulatif survit au bouton');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Demandé'), findsOneWidget);
      expect(find.text('Tout demander'), findsNothing,
          reason: 'plus rien à demander');
    });

    testWidgets('avec des ajouts, laisse le choix', (tester) async {
      final api = _SagaApi(extras: [_spinOffs]);
      await _pump(tester, api, assistant: false, permissions: canAsk);

      await tester.tap(find.text('Tout demander'));
      await tester.pumpAndSettle();
      expect(find.text('Seulement les films'), findsOneWidget);
      await tester.tap(find.text('Tout demander').last);
      await tester.pumpAndSettle();

      expect(api.askedScopes, [SagaRequestScope.all]);
    });

    testWidgets('ne se montre qu’à qui peut demander, sur un serveur à jour',
        (tester) async {
      await _pump(tester, _SagaApi(), assistant: false);
      expect(find.text('Tout demander'), findsNothing);

      // La page se referme : la suivante repart de zéro.
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, _SagaApi()..knowsCollections = false,
          assistant: false, permissions: canAsk);
      expect(find.text('Tout demander'), findsNothing);
    });

    testWidgets('ne se montre pas quand la saga est complète',
        (tester) async {
      await _pump(
        tester,
        _SagaApi(parts: [_title(671, 'Harry Potter 1', localId: 1)]),
        assistant: false,
        permissions: canAsk,
      );
      expect(find.text('Tout demander'), findsNothing);
    });
  });
}
