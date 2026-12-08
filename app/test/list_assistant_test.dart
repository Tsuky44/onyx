import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/lists/add/list_add_panel.dart';
import 'package:onyx/screens/lists/assistant/list_assistant_panel.dart';
import 'package:onyx/screens/lists/assistant/list_assistant_proposal.dart';
import 'package:onyx/screens/lists/assistant/list_assistant_session.dart';
import 'package:onyx/screens/lists/list_detail_screen.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_doubles.dart';

/// L'assistant d'une liste et « Ajouter » (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste) : l'assistant propose,
/// rien n'entre dans la liste sans « Ajouter à la liste », et ce qui y entre
/// se retire d'un geste.

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _title(int tmdbId, String title,
        {int mediaId = 0, bool inList = false, String type = 'movie'}) =>
    {
      'tmdb_id': tmdbId,
      'media_type': type,
      'title': title,
      'release_date': '2008-05-02',
      'poster_path': '',
      'media_id': mediaId,
      'in_list': inList,
    };

/// Ce que l'assistant répond dans ces tests : deux catégories, un film du
/// serveur, un absent, un déjà dans la liste, une série absente.
Map<String, Object?> _answer({int remaining = 19}) => {
      'reply': 'Voici la saga.',
      'sections': [
        {
          'name': 'Phase 1',
          'titles': [
            _title(1726, 'Iron Man', mediaId: 70),
            _title(1724, 'Hulk'),
          ],
        },
        {
          'name': 'Phase 2',
          'titles': [
            _title(68721, 'Iron Man 3', inList: true),
            _title(1403, 'Agents of SHIELD', type: 'show'),
          ],
        },
      ],
      'context': '{"reply":"Voici la saga."}',
      'unresolved': 1,
      'remaining': remaining,
    };

/// Les titres d'une liste déjà remplie.
List<Object> _items() => [
      for (final (id, tmdb, title) in [
        (41, 1726, 'Iron Man'),
        (42, 10195, 'Thor'),
      ])
        {
          'id': id,
          'media_type': 'movie',
          'tmdb_id': tmdb,
          'title': title,
          'poster_url': '',
          'release_date': '2008-05-02',
          'added_at': '2026-10-19T20:00:00Z',
          'media_id': 0,
          'watched': false,
        },
    ];

Map<String, Object?> _list({bool canEdit = true, bool filled = false}) => {
      'id': 2,
      'kind': 'custom',
      'name': 'Marvel',
      'description': '',
      'is_shared': false,
      'is_mine': true,
      'can_edit': canEdit,
      'owner': {'id': 1, 'username': 'alice'},
      'item_count': filled ? 2 : 0,
      'posters': <String>[],
      'updated_at': '2026-10-19T20:00:00Z',
      'watched_count': 0,
      'on_server_count': 0,
    };

class _Api extends ApiClient {
  _Api(Dio dio) : super(httpClient: dio);

  @override
  String get baseUrl => 'http://localhost:8080';

  @override
  Future<List<HomeMediaItem>> getMovies() async => [
        HomeMediaItem(
          media: Media(
            id: 70,
            type: MediaType.movie,
            title: 'Iron Man',
            duration: 6000,
            tmdbId: 1726,
            createdAt: DateTime(2026, 3, 1),
          ),
          currentPositionSeconds: 0,
          isFinished: false,
          duration: 6000,
        ),
      ];

  @override
  Future<List<Media>> getShows() async => const [];
}

/// Un serveur qui tient la liste 2 et répond à l'assistant. [requests] garde
/// les appels et leurs corps ; [assistant] ouvre ou non l'assistant au
/// compte ; [failAsk] fait échouer la prochaine demande.
_Api _server(
  List<String> requests, {
  bool assistant = true,
  bool canEdit = true,
  bool filled = false,
  List<bool>? failAsk,
  bool Function()? assistantOn,
}) {
  final dio = Dio()
    ..httpClientAdapter = Adapter((options) {
      final path = options.uri.path;
      requests.add('${options.method} $path');
      if (options.method == 'POST') {
        requests.add('body ${jsonEncode(options.data)}');
        switch (path) {
          case '/api/lists/2/assistant':
            if (failAsk != null && failAsk.isNotEmpty && failAsk.removeAt(0)) {
              return _json({'error': 'Le quota du service est épuisé.'}, 424);
            }
            return _json(_answer());
          case '/api/lists/2/batch':
            return _json({
              'item_ids': [41, 42],
              'section_ids': [7],
            });
          case '/api/lists/2/batch/undo':
            return _json({'status': 'ok'});
          case '/api/lists/2/items':
            return _json({
              'id': 55,
              'media_type': 'movie',
              'tmdb_id': 1726,
              'title': 'Iron Man',
              'poster_url': '',
              'release_date': '2008-05-02',
              'added_at': '2026-10-19T20:00:00Z',
              'media_id': 70,
              'watched': false,
            });
        }
      }
      return switch (path) {
        '/api/ping' => _json({
            'status': 'ok',
            'capabilities': [
              'watch_lists',
              'watch_list_sections',
              'list_assistant',
            ],
          }),
        '/api/list-assistant' => _json({
            'available': assistantOn?.call() ?? assistant,
            'daily_limit': 20,
            'remaining': 20,
          }),
        '/api/lists' => _json({
            'mine': [_list(canEdit: canEdit, filled: filled)],
            'shared': <Object>[],
          }),
        '/api/lists/2' => _json({
            ..._list(canEdit: canEdit, filled: filled),
            'items': filled ? _items() : <Object>[],
            'sections': <Object>[],
            'members': <Object>[],
          }),
        _ => _json({'error': 'unexpected'}, 404),
      };
    });
  return _Api(dio);
}

/// Le corps du dernier appel à [path], décodé.
Map<String, dynamic> _bodyOf(List<String> requests, String path) {
  final at = requests.lastIndexOf('POST $path');
  expect(at, isNonNegative, reason: 'aucun appel à $path');
  return jsonDecode(requests[at + 1].substring(5)) as Map<String, dynamic>;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('la conversation', () {
    late List<String> requests;
    late WatchListsProvider lists;
    late ListAssistantSession session;

    Future<void> open({List<bool>? failAsk}) async {
      requests = [];
      final api = _server(requests, failAsk: failAsk);
      lists = WatchListsProvider(api);
      await lists.load();
      await lists.loadDetail(2);
      await lists.refreshAssistant();
      session = ListAssistantSession(listId: 2, provider: lists);
    }

    AssistantProposal proposal() =>
        session.turns.whereType<AssistantProposal>().last;

    test('une réponse coche tout, sauf ce que la liste a déjà', () async {
      await open();
      await session.ask('  tous les Marvel  ');
      expect(_bodyOf(requests, '/api/lists/2/assistant')['messages'], [
        {'role': 'user', 'content': 'tous les Marvel'},
      ]);
      expect(proposal().selected,
          {'movie:1726:0', 'movie:1724:0', 'show:1403:0'});
      expect(requests, isNot(contains('POST /api/lists/2/batch')),
          reason: 'l’assistant propose, il n’écrit pas');
      expect(lists.assistant.remaining, 19);
    });

    test('la demande suivante rappelle à l’assistant ce qu’il avait proposé',
        () async {
      await open();
      await session.ask('tous les Marvel');
      await session.ask('sans les séries');
      expect(_bodyOf(requests, '/api/lists/2/assistant')['messages'], [
        {'role': 'user', 'content': 'tous les Marvel'},
        {'role': 'assistant', 'content': '{"reply":"Voici la saga."}'},
        {'role': 'user', 'content': 'sans les séries'},
      ]);
      final proposals = session.turns.whereType<AssistantProposal>().toList();
      expect(session.isCurrent(proposals.first), isFalse,
          reason: 'chaque réponse remplace la précédente');
      expect(session.isCurrent(proposals.last), isTrue);
    });

    test('« Ajouter à la liste » n’envoie que les titres cochés, par catégorie',
        () async {
      await open();
      await session.ask('tous les Marvel');
      final shown = proposal();
      session.toggle(
          shown, shown.answer.titles.firstWhere((t) => t.title == 'Hulk'));
      expect(await session.apply(shown), isNull);
      expect(_bodyOf(requests, '/api/lists/2/batch'), {
        'sections': [
          {
            'name': 'Phase 1',
            'items': [
              {'media_id': 70},
            ],
          },
          {
            'name': 'Phase 2',
            'items': [
              {
                'tmdb_id': 1403,
                'media_type': 'show',
                'title': 'Agents of SHIELD',
                'release_date': '2008-05-02',
              },
            ],
          },
        ],
      });
      expect(shown.isApplied, isTrue);
    });

    test('« Annuler » retire ce que l’ajout a créé, et rien d’autre', () async {
      await open();
      await session.ask('tous les Marvel');
      await session.apply(proposal());
      expect(await session.undo(proposal()), isNull);
      expect(_bodyOf(requests, '/api/lists/2/batch/undo'), {
        'item_ids': [41, 42],
        'section_ids': [7],
      });
      expect(proposal().isApplied, isFalse);
    });

    test('seuls les films absents se demandent d’un geste', () async {
      await open();
      await session.ask('tous les Marvel');
      await session.apply(proposal());
      expect(proposal().toRequest.map((t) => t.title), ['Hulk'],
          reason: 'une série se demande depuis sa fiche, saisons choisies');
    });

    test('un refus du service se dit, et la demande se repose', () async {
      await open(failAsk: [true, false]);
      await session.ask('tous les Marvel');
      expect(session.error, 'Le quota du service est épuisé.');
      expect(session.turns.whereType<AssistantProposal>(), isEmpty);

      await session.retry();
      expect(session.error, isNull);
      expect(_bodyOf(requests, '/api/lists/2/assistant')['messages'], [
        {'role': 'user', 'content': 'tous les Marvel'},
      ]);
      expect(session.turns.whereType<AssistantProposal>(), hasLength(1));
    });

    test('une nouvelle demande remplace celle restée sans réponse', () async {
      await open(failAsk: [true, false]);
      await session.ask('tous les Marvel');
      await session.ask('les Ghibli');
      expect(_bodyOf(requests, '/api/lists/2/assistant')['messages'], [
        {'role': 'user', 'content': 'les Ghibli'},
      ]);
    });
  });

  group('la proposition', () {
    Future<void> pump(WidgetTester tester, AssistantProposal proposal,
        {bool current = true,
        List<String>? toggled,
        VoidCallback? onRequest}) {
      return tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListAssistantProposalCard(
              proposal: proposal,
              current: current,
              onToggle: (title) => toggled?.add(title.title),
              onSelectAll: (_) {},
              onApply: () {},
              onUndo: () {},
              onRequest: onRequest,
            ),
          ),
        ),
      ));
    }

    AssistantProposal fresh() => AssistantProposal(
        ListAssistantAnswer.fromJson(jsonDecode(jsonEncode(_answer()))
            as Map<String, dynamic>));

    testWidgets('chaque titre dit ce que le serveur en a', (tester) async {
      await pump(tester, fresh());
      expect(find.text('Sur le serveur'), findsOneWidget);
      expect(find.text('À demander'), findsNWidgets(2));
      expect(find.text('Déjà dans la liste'), findsOneWidget);
      expect(
          find.text(
              '4 titres · 2 catégories · 1 sur le serveur, 3 à demander'),
          findsOneWidget);
      expect(find.text('Ajouter 3 titres à la liste'), findsOneWidget);
      expect(
          find.text('1 titre cité n’a pas été retrouvé dans le catalogue.'),
          findsOneWidget);
    });

    testWidgets('un titre déjà dans la liste ne se coche pas',
        (tester) async {
      final toggled = <String>[];
      await pump(tester, fresh(), toggled: toggled);
      await tester.tap(find.text('Iron Man 3'));
      await tester.tap(find.text('Hulk'));
      expect(toggled, ['Hulk']);
    });

    testWidgets('une proposition remplacée ne garde que son résumé',
        (tester) async {
      await pump(tester, fresh(), current: false);
      expect(find.text('Hulk'), findsNothing);
      expect(find.textContaining('Proposition remplacée'), findsOneWidget);
      expect(find.textContaining('Ajouter'), findsNothing);
    });

    testWidgets('une fois ajoutée, elle offre d’annuler et de demander',
        (tester) async {
      final proposal = fresh()
        ..added = const WatchListAddition(itemIds: [41], sectionIds: [])
        ..toRequest = [
          const ListAssistantTitle(
              tmdbId: 1724, mediaType: WatchListMediaType.movie, title: 'Hulk'),
        ];
      await pump(tester, proposal, onRequest: () {});
      expect(find.text('Ajouté à la liste'), findsOneWidget);
      expect(find.text('Annuler'), findsOneWidget);
      expect(find.text('Demander le film absent'), findsOneWidget);
      expect(find.textContaining('Ajouter '), findsNothing);
    });
  });

  group('dans la liste', () {
    Future<List<String>> pump(
      WidgetTester tester, {
      bool assistant = true,
      bool canEdit = true,
      bool filled = false,
      Size size = const Size(1400, 1000),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <String>[];
      final api = _server(requests,
          assistant: assistant, canEdit: canEdit, filled: filled);
      final lists = WatchListsProvider(api);
      await tester.runAsync(() async {
        await lists.load();
        await lists.loadDetail(2);
        await lists.refreshAssistant();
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
      return requests;
    }

    testWidgets('qui remplit la liste voit « Ajouter » et « Assistant »',
        (tester) async {
      await pump(tester);
      expect(find.text('Ajouter'), findsOneWidget);
      expect(find.text('Assistant'), findsOneWidget);
    });

    for (final (name, size) in [
      ('sur un téléphone', const Size(390, 844)),
      ('sur un écran large', const Size(1400, 1000)),
    ]) {
      testWidgets('une liste déjà remplie garde « Assistant », $name',
          (tester) async {
        await pump(tester, filled: true, size: size);
        expect(find.text('Iron Man'), findsWidgets);
        expect(find.text('Assistant').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Assistant'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(ListAssistantPanel), findsOneWidget);
      });
    }

    // Vu sur l'appareil : l'assistant allumé après le lancement de l'app
    // manquait dans les listes déjà là, et n'apparaissait qu'en en créant
    // une. L'accès ne se relisait qu'avec les listes.
    testWidgets('allumé après le lancement, il apparaît en ouvrant une liste',
        (tester) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var on = false;
      final api = _server([], filled: true, assistantOn: () => on);
      final lists = WatchListsProvider(api);
      await tester.runAsync(() async {
        await lists.load();
        await lists.refreshAssistant();
        await lists.loadDetail(2);
      });
      expect(lists.assistant.available, isFalse);

      on = true;
      // L'écran redemande l'accès en s'ouvrant : sa requête doit vivre hors
      // du temps simulé pour aboutir.
      await tester.runAsync(() async {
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
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Assistant').hitTestable(), findsOneWidget);
    });

    testWidgets('sans assistant ouvert au compte, « Ajouter » reste seul',
        (tester) async {
      await pump(tester, assistant: false);
      expect(find.text('Ajouter'), findsOneWidget);
      expect(find.text('Assistant'), findsNothing);
    });

    testWidgets('qui ne fait que voir la liste n’a ni l’un ni l’autre',
        (tester) async {
      await pump(tester, canEdit: false);
      expect(find.text('Ajouter'), findsNothing);
      expect(find.text('Assistant'), findsNothing);
    });

    // ADR 2026-12-08-fytroz-l-assistant-prend-tout-l-ecran : sur grand
    // écran, l'assistant n'est plus un volet à côté de la liste.
    testWidgets('« Assistant » prend tout l’écran, et rend la liste en fermant',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('Assistant'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ListAssistantPanel), findsOneWidget);
      expect(find.text('Ne travaille que sur « Marvel »'), findsOneWidget);
      expect(find.text('Que mettre dans « Marvel » ?'), findsOneWidget);
      expect(find.text('Cette liste est vide'), findsNothing,
          reason: 'la page de l’assistant recouvre la liste');

      await tester.tap(find.byTooltip('Fermer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ListAssistantPanel), findsNothing);
      expect(find.text('Cette liste est vide'), findsOneWidget);
    });

    // Un lecteur d'écran lit le nom d'une cible, pas son icône (ADR-0054) :
    // les deux panneaux, tels qu'un téléphone et un grand écran les posent.
    for (final (name, size) in [
      ('sur un téléphone', const Size(390, 844)),
      ('sur un écran large', const Size(1400, 1000)),
    ]) {
      testWidgets('l’assistant nomme chaque cible, $name', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, size: size);
        await tester.tap(find.text('Assistant'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(ListAssistantPanel), findsOneWidget);
        expect(find.text('Décris ce que tu veux dans cette liste'),
            findsOneWidget);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });

      testWidgets('« Ajouter » nomme chaque cible, $name', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, size: size);
        await tester.tap(find.text('Ajouter'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        expect(find.byType(ListAddPanel), findsOneWidget);
        expect(find.text('Iron Man'), findsOneWidget,
            reason: 'sans recherche, les derniers ajouts du serveur');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }

    testWidgets('« Ajouter » cherche sur le serveur et ajoute sans fermer',
        (tester) async {
      final requests = await pump(tester);
      await tester.tap(find.text('Ajouter'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ListAddPanel), findsOneWidget);
      expect(find.text('Ajouter à « Marvel »'), findsOneWidget);

      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.enterText(find.byType(TextField), 'iron');
      await tester.pump();
      expect(find.text('Sur ton serveur'), findsOneWidget);
      expect(find.text('Iron Man'), findsOneWidget);

      // L'appel au serveur vit hors de l'horloge du test : le geste part
      // dans le temps réel, qui le laisse aboutir.
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Ajouter à la liste'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(_bodyOf(requests, '/api/lists/2/items'), {'media_id': 70});
      expect(find.byTooltip('Retirer de la liste'), findsOneWidget);
      expect(find.text('1 titre ajouté'), findsOneWidget);
      expect(find.byType(ListAddPanel), findsOneWidget);
    });
  });
}
