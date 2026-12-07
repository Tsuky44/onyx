import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/library/show_opening.dart';
import 'package:onyx/screens/lists/add/list_add_panel.dart';
import 'package:onyx/screens/lists/add/list_add_seasons.dart';
import 'package:onyx/screens/lists/assistant/list_assistant_proposal.dart';
import 'package:onyx/screens/lists/assistant/list_assistant_session.dart';
import 'package:onyx/screens/lists/list_detail_screen.dart';
import 'package:onyx/screens/lists/widgets/list_item_card.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_doubles.dart';

/// Une saison d'une série se range seule dans une liste, entre deux films ou
/// dans une catégorie, et l'assistant la propose (ADR
/// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _lokiItem({int id = 41, int season = 0, bool onServer = true}) => {
      'id': id,
      'media_type': 'show',
      'tmdb_id': 84958,
      'title': 'Loki',
      'poster_url': '',
      'release_date': '2021-06-09',
      'added_at': '2026-10-19T20:00:00Z',
      'media_id': onServer ? 80 : 0,
      'watched': false,
      if (season > 0) 'season_number': season,
      if (onServer)
        'media': {
          'id': 80,
          'type': 'show',
          'title': 'Loki',
          'file_path': '',
          'versions': <Object>[],
        },
    };

Media _season(int number, {int id = 0, bool available = true}) => Media(
      id: id,
      type: MediaType.season,
      title: 'Saison $number',
      duration: 0,
      seasonNumber: number,
      isAvailable: available,
      createdAt: DateTime(2026),
    );

HomeMediaItem _episode(int season, int number,
        {bool finished = false, bool available = true}) =>
    HomeMediaItem(
      media: Media(
        id: season * 100 + number,
        type: MediaType.episode,
        title: 'S$season E$number',
        duration: 1800,
        seasonNumber: season,
        episodeNumber: number,
        isAvailable: available,
        createdAt: DateTime(2026),
      ),
      currentPositionSeconds: 0,
      duration: 1800,
      isFinished: finished,
    );

class _Api extends ApiClient {
  _Api(Dio dio) : super(httpClient: dio);

  @override
  String get baseUrl => 'http://localhost:8080';

  @override
  Future<List<HomeMediaItem>> getMovies() async => const [];

  @override
  Future<List<Media>> getShows() async => [
        Media(
          id: 80,
          type: MediaType.show,
          title: 'Loki',
          duration: 0,
          tmdbId: 84958,
          createdAt: DateTime(2026, 3, 1),
        ),
      ];
}

/// Un serveur qui tient la liste 2, où la saison 1 de Loki est déjà rangée,
/// et qui connaît deux saisons à Loki. [seasons] : il sait ranger une saison
/// seule ; [failSeasons] fait échouer la prochaine lecture des saisons.
_Api _server(List<String> requests,
    {bool seasons = true, List<bool>? failSeasons}) {
  final list = {
    'id': 2,
    'kind': 'custom',
    'name': 'Marvel',
    'description': '',
    'is_shared': false,
    'is_mine': true,
    'can_edit': true,
    'owner': {'id': 1, 'username': 'alice'},
    'item_count': 1,
    'posters': <String>[],
    'updated_at': '2026-10-19T20:00:00Z',
    'watched_count': 0,
    'on_server_count': 1,
  };
  final dio = Dio()
    ..httpClientAdapter = Adapter((options) {
      final path = options.uri.path;
      requests.add('${options.method} ${options.uri.path}'
          '${options.uri.hasQuery ? '?${options.uri.query}' : ''}');
      if (options.method == 'POST' && path == '/api/lists/2/items') {
        requests.add('body ${jsonEncode(options.data)}');
        return _json(_lokiItem(id: 55, season: 2, onServer: false));
      }
      return switch (path) {
        '/api/ping' => _json({
            'status': 'ok',
            'capabilities': [
              'watch_lists',
              'watch_list_sections',
              if (seasons) 'watch_list_seasons',
            ],
          }),
        '/api/list-assistant' =>
          _json({'available': false, 'daily_limit': 0, 'remaining': 0}),
        '/api/lists' => _json({
            'mine': [list],
            'shared': <Object>[],
          }),
        '/api/lists/2' => _json({
            ...list,
            'items': [_lokiItem(season: 1)],
            'sections': <Object>[],
            'members': <Object>[],
          }),
        '/api/list-seasons' =>
          failSeasons != null && failSeasons.isNotEmpty && failSeasons.removeAt(0)
              ? _json({'error': 'panne'}, 500)
              : _json({
                  'seasons': [
                    {
                      'season_number': 1,
                      'name': 'Saison 1',
                      'episode_count': 6,
                      'air_date': '2021-06-09',
                      'on_server': true,
                    },
                    {
                      'season_number': 2,
                      'name': 'Saison 2',
                      'episode_count': 6,
                      'air_date': '2023-10-05',
                      'on_server': false,
                    },
                  ],
                }),
        _ => _json({'error': 'unexpected'}, 404),
      };
    });
  return _Api(dio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('les modèles', () {
    test('une saison rangée seule dit laquelle, et se recopie telle quelle',
        () {
      final season = WatchListItem.fromJson(_lokiItem(season: 2));
      expect(season.seasonNumber, 2);
      expect(season.seasonLabel, 'Saison 2');
      expect(season.fullTitle, 'Loki · Saison 2');
      expect(ListableTitle.fromItem(season).toJson(),
          {'media_id': 80, 'season_number': 2});

      final whole = WatchListItem.fromJson(_lokiItem());
      expect(whole.seasonLabel, isNull);
      expect(whole.fullTitle, 'Loki');
      expect(ListableTitle.fromItem(whole).toJson(), {'media_id': 80},
          reason: 'un titre entier n’envoie pas de saison');
    });

    test('une saison que le serveur n’a pas part avec son identifiant TMDB',
        () {
      final absent =
          WatchListItem.fromJson(_lokiItem(season: 3, onServer: false));
      expect(ListableTitle.fromItem(absent).toJson(), {
        'tmdb_id': 84958,
        'media_type': 'show',
        'title': 'Loki',
        'release_date': '2021-06-09',
        'season_number': 3,
      });
    });

    test('l’assistant distingue une série de chacune de ses saisons', () {
      ListAssistantTitle title(int season) => ListAssistantTitle.fromJson({
            'tmdb_id': 84958,
            'media_type': 'show',
            'title': 'Loki',
            if (season > 0) 'season_number': season,
          });
      expect({title(0).key, title(1).key, title(2).key}, hasLength(3));
      expect(title(2).seasonLabel, 'Saison 2');
      expect(title(2).toListable().toJson()['season_number'], 2);
      expect(title(0).toListable().toJson().containsKey('season_number'),
          isFalse);
    });

    test('le prochain titre d’une liste nomme sa saison', () {
      final next = WatchListNext.fromJson({
        'id': 41,
        'media_id': 80,
        'media_type': 'show',
        'title': 'Loki',
        'season_number': 2,
      });
      expect(next.seasonNumber, 2);
      expect(next.fullTitle, 'Loki · Saison 2');
    });
  });

  group('la fiche d’une série ouverte pour une saison', () {
    final seasons = [_season(1, id: 81), _season(2, id: 82), _season(3)];

    test('s’ouvre sur cette saison, pas sur celle à reprendre', () {
      final resume = ShowResumeResponse(
          hasEpisode: true, seasonId: 81, episode: _episode(1, 4));
      expect(openingSeason(seasons, resume)!.seasonNumber, 1);
      expect(openingSeason(seasons, resume, wanted: 2)!.seasonNumber, 2);
      expect(openingSeason(seasons, resume, wanted: 9)!.seasonNumber, 1,
          reason: 'une saison inconnue retombe sur l’ouverture ordinaire');
    });

    test('lance le prochain épisode de cette saison', () {
      final two = [
        _episode(2, 1, finished: true),
        _episode(2, 2),
        _episode(2, 3),
      ];
      // L'épisode à reprendre est d'une autre saison : on reste dans la
      // saison rangée.
      expect(
          autoPlayEpisode(resume: _episode(1, 4), episodes: two, season: 2)!
              .media
              .episodeNumber,
          2);
      // Il est de cette saison : c'est lui.
      expect(
          autoPlayEpisode(resume: _episode(2, 3), episodes: two, season: 2)!
              .media
              .episodeNumber,
          3);
      // Tout est vu : on repart du premier.
      final seen = [
        _episode(2, 1, finished: true),
        _episode(2, 2, finished: true),
      ];
      expect(
          autoPlayEpisode(resume: null, episodes: seen, season: 2)!
              .media
              .episodeNumber,
          1);
    });

    test('sans saison voulue, reprend comme avant', () {
      final one = [_episode(1, 1, available: false), _episode(1, 2)];
      expect(
          autoPlayEpisode(resume: _episode(1, 4), episodes: one)!
              .media
              .episodeNumber,
          4);
      expect(
          autoPlayEpisode(resume: null, episodes: one)!.media.episodeNumber,
          2,
          reason: 'le premier épisode qui a un fichier');
      expect(autoPlayEpisode(resume: null, episodes: const []), isNull);
    });
  });

  group('l’affiche', () {
    Future<void> pump(WidgetTester tester, WatchListItem item,
        {bool organizing = false}) async {
      await tester.pumpWidget(MultiProvider(
        providers: [Provider<ApiClient>.value(value: ApiClient())],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 180,
              height: 270,
              child: ListItemCard(
                item: item,
                organizing: organizing,
                onTap: (_) {},
                onMenu: (_) {},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('une saison rangée seule porte sa pastille', (tester) async {
      await pump(tester, WatchListItem.fromJson(_lokiItem(season: 2)));
      expect(find.text('Saison 2'), findsOneWidget);
    });

    testWidgets('elle la garde pendant qu’on range la liste', (tester) async {
      await pump(tester, WatchListItem.fromJson(_lokiItem(season: 2)),
          organizing: true);
      expect(find.text('Saison 2'), findsOneWidget);
    });

    testWidgets('une série entière n’en a pas', (tester) async {
      await pump(tester, WatchListItem.fromJson(_lokiItem()));
      expect(find.textContaining('Saison'), findsNothing);
    });

    testWidgets('commencée, elle dit l’épisode où reprendre', (tester) async {
      await pump(
          tester,
          WatchListItem.fromJson({
            ..._lokiItem(season: 2),
            'episodes_watched': 1,
            'episodes_total': 6,
            'next_episode_season': 2,
            'next_episode_number': 2,
          }));
      expect(find.text('S2 E2'), findsOneWidget);
      expect(find.text('Saison 2'), findsNothing);
    });
  });

  testWidgets('l’assistant dit la saison qu’il propose', (tester) async {
    final proposal = AssistantProposal(ListAssistantAnswer.fromJson({
      'reply': 'La phase 4.',
      'sections': [
        {
          'name': 'Phase 4',
          'titles': [
            {
              'tmdb_id': 84958,
              'media_type': 'show',
              'title': 'Loki',
              'release_date': '2021-06-09',
              'season_number': 1,
            },
            {
              'tmdb_id': 85271,
              'media_type': 'show',
              'title': 'WandaVision',
              'release_date': '2021-01-15',
            },
          ],
        },
      ],
      'context': '{}',
      'unresolved': 0,
      'remaining': 19,
    }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ListAssistantProposalCard(
            proposal: proposal,
            current: true,
            onToggle: (_) {},
            onSelectAll: (_) {},
            onApply: () {},
            onUndo: () {},
          ),
        ),
      ),
    ));
    expect(find.text('2021 · Saison 1'), findsOneWidget);
    expect(find.text('2021 · Série'), findsOneWidget);
  });

  group('une série déjà dans la liste, proposée par saisons', () {
    Map<String, Object?> seasonTitle(int season) => {
          'tmdb_id': 84958,
          'media_type': 'show',
          'title': 'Loki',
          'release_date': '2021-06-09',
          'media_id': season == 1 ? 80 : 0,
          'season_number': season,
          'replaces_series': true,
        };

    /// Un serveur dont l'assistant découpe Loki, que la liste a entière.
    (WatchListsProvider, List<String>) serve() {
      final requests = <String>[];
      final dio = Dio()
        ..httpClientAdapter = Adapter((options) {
          final path = options.uri.path;
          requests.add('${options.method} $path');
          if (options.method == 'POST') {
            requests.add('body ${jsonEncode(options.data)}');
          }
          return switch (path) {
            '/api/lists/2/assistant' => _json({
                'reply': 'Loki, saison par saison.',
                'sections': [
                  {
                    'name': 'Phase 4',
                    'titles': [seasonTitle(1), seasonTitle(2)],
                  },
                ],
                'context': '{}',
                'unresolved': 0,
                'remaining': 19,
              }),
            '/api/lists/2/batch' => _json({
                'item_ids': [61, 62],
                'section_ids': [7],
                'replaced': [
                  {'media_type': 'show', 'tmdb_id': 84958, 'media_id': 80},
                ],
              }),
            '/api/lists/2/batch/undo' => _json({'status': 'ok'}),
            _ => _json({'error': 'unexpected'}, 404),
          };
        });
      return (WatchListsProvider(_Api(dio)), requests);
    }

    Map<String, dynamic> body(List<String> requests, String path) {
      final at = requests.lastIndexOf('POST $path');
      return jsonDecode(requests[at + 1].substring(5)) as Map<String, dynamic>;
    }

    test('l’ajout remplace la série, et l’annulation la rend', () async {
      final (lists, requests) = serve();
      final session = ListAssistantSession(listId: 2, provider: lists);
      await session.ask('Loki par saisons');
      final proposal = session.turns.whereType<AssistantProposal>().single;
      expect(proposal.seriesToReplace, ['Loki']);

      expect(await session.apply(proposal), isNull);
      final sent = body(requests, '/api/lists/2/batch');
      expect(sent['replace_series'], isTrue);
      expect(sent['sections'], [
        {
          'name': 'Phase 4',
          'items': [
            {'media_id': 80, 'season_number': 1},
            {
              'tmdb_id': 84958,
              'media_type': 'show',
              'title': 'Loki',
              'release_date': '2021-06-09',
              'season_number': 2,
            },
          ],
        },
      ]);

      expect(await session.undo(proposal), isNull);
      expect(body(requests, '/api/lists/2/batch/undo'), {
        'item_ids': [61, 62],
        'section_ids': [7],
        'replaced': [
          {'media_type': 'show', 'tmdb_id': 84958, 'media_id': 80},
        ],
      });
    });

    test('décoché, la série reste à côté de ses saisons', () async {
      final (lists, requests) = serve();
      final session = ListAssistantSession(listId: 2, provider: lists);
      await session.ask('Loki par saisons');
      final proposal = session.turns.whereType<AssistantProposal>().single
        ..replaceSeries = false;
      await session.apply(proposal);
      expect(body(requests, '/api/lists/2/batch').containsKey('replace_series'),
          isFalse);
    });

    testWidgets('la proposition le dit, et laisse le choix', (tester) async {
      final proposal = AssistantProposal(ListAssistantAnswer.fromJson({
        'reply': '',
        'sections': [
          {
            'name': '',
            'titles': [seasonTitle(1), seasonTitle(2)],
          },
        ],
        'context': '{}',
        'unresolved': 0,
        'remaining': 19,
      }));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListAssistantProposalCard(
              proposal: proposal,
              current: true,
              onToggle: (_) {},
              onSelectAll: (_) {},
              onApply: () {},
              onUndo: () {},
            ),
          ),
        ),
      ));
      final choice =
          find.text('Retirer « Loki » entière : ses saisons la remplacent');
      expect(choice, findsOneWidget);
      expect(proposal.replaceSeries, isTrue);
      await tester.tap(choice);
      await tester.pump();
      expect(proposal.replaceSeries, isFalse);
    });
  });

  group('« Ajouter »', () {
    Future<List<String>> open(WidgetTester tester,
        {bool seasons = true, List<bool>? failSeasons}) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <String>[];
      final api = _server(requests, seasons: seasons, failSeasons: failSeasons);
      final lists = WatchListsProvider(api);
      await tester.runAsync(() async {
        await lists.load();
        await lists.loadDetail(2);
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthProvider>(
              create: (_) => AuthProvider(api)),
          ChangeNotifierProvider(create: (_) => LibraryProvider(api)),
          ChangeNotifierProvider<WatchListsProvider>.value(value: lists),
        ],
        child: const MaterialApp(home: ListDetailScreen(listId: 2)),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Ajouter'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.enterText(find.byType(TextField), 'loki');
      await tester.pump();
      expect(find.byType(ListAddPanel), findsOneWidget);
      return requests;
    }

    /// Un appui dont l'appel au serveur doit aboutir : il vit hors de
    /// l'horloge du test. L'image suivante est dessinée là aussi : c'est en
    /// apparaissant que les saisons se demandent.
    Future<void> tapLive(WidgetTester tester, Finder target) async {
      await tester.runAsync(() async {
        await tester.tap(target);
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    testWidgets('déplie les saisons d’une série et en range une',
        (tester) async {
      final requests = await open(tester);
      expect(find.byType(ListAddSeasons), findsNothing);

      await tapLive(tester, find.byTooltip('Choisir des saisons'));
      expect(requests, contains('GET /api/list-seasons?media_id=80'));
      // La saison 1 est déjà dans la liste ; la série entière, non.
      final panel = find.byType(ListAddSeasons);
      expect(
          find.descendant(
              of: panel, matching: find.text('Déjà dans la liste')),
          findsOneWidget);
      expect(find.text('2023 · 6 épisodes · Pas sur le serveur'),
          findsOneWidget);
      expect(find.byTooltip('Ajouter à la liste'), findsOneWidget,
          reason: 'la série entière reste ajoutable à côté de sa saison 1');

      await tapLive(tester, find.byTooltip('Ajouter Saison 2 à la liste'));
      final at = requests.lastIndexOf('POST /api/lists/2/items');
      expect(jsonDecode(requests[at + 1].substring(5)),
          {'media_id': 80, 'season_number': 2});
      expect(find.byTooltip('Retirer Saison 2 de la liste'), findsOneWidget);
      expect(find.text('1 titre ajouté'), findsOneWidget);

      await tester.tap(find.byTooltip('Masquer les saisons'));
      await tester.pump();
      expect(find.byType(ListAddSeasons), findsNothing);
    });

    testWidgets('un échec se dit et se retente', (tester) async {
      await open(tester, failSeasons: [true]);
      await tapLive(tester, find.byTooltip('Choisir des saisons'));
      expect(find.text('Impossible de charger les saisons.'), findsOneWidget);

      await tapLive(tester, find.text('Réessayer'));
      expect(find.text('Impossible de charger les saisons.'), findsNothing);
      expect(find.byTooltip('Ajouter Saison 2 à la liste'), findsOneWidget);
    });

    testWidgets('un serveur qui ne range pas les saisons ne les propose pas',
        (tester) async {
      await open(tester, seasons: false);
      expect(find.text('Loki'), findsWidgets);
      expect(find.byTooltip('Choisir des saisons'), findsNothing);
    });
  });
}
