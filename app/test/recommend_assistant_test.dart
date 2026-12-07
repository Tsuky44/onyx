import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/list_assistant.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_catalog_filters.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/assistant/recommend_panel.dart';
import 'package:onyx/screens/requests/assistant/recommend_results.dart';
import 'package:onyx/screens/requests/assistant/recommend_session.dart';
import 'package:onyx/screens/requests/requests_screen.dart';
import 'package:onyx/screens/requests/widgets/request_filters_side_panel.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_doubles.dart';

/// L'assistant de l'onglet Demandes (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder) : il recommande,
/// dit ce que le serveur a, et ne demande rien lui-même.

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _title(int tmdbId, String title,
        {int mediaId = 0, String type = 'movie'}) =>
    {
      'tmdb_id': tmdbId,
      'media_type': type,
      'title': title,
      'release_date': '2014-11-05',
      'poster_path': '',
      'media_id': mediaId,
    };

/// Ce que l'assistant répond dans ces tests : un film du serveur, un film et
/// une série qu'il n'a pas.
Map<String, Object?> _answer({
  bool serverOnly = false,
  int notOnServer = 0,
  int remaining = 19,
  List<Object>? titles,
}) =>
    {
      'reply': 'De la science-fiction ambitieuse.',
      'titles': titles ??
          [
            _title(157336, 'Interstellar', mediaId: 70),
            if (!serverOnly) _title(329865, 'Arrival'),
            if (!serverOnly) _title(63639, 'The Expanse', type: 'show'),
          ],
      'context': '{"reply":"De la science-fiction ambitieuse."}',
      'server_only': serverOnly,
      'not_on_server': notOnServer,
      'unresolved': 1,
      'remaining': remaining,
    };

class _Api extends ApiClient {
  _Api(Dio dio) : super(httpClient: dio);

  @override
  String get baseUrl => 'http://localhost:8080';

  @override
  Future<RequestCatalogPage> getRequestCatalog({
    required int page,
    required String type,
    String? query,
    RequestCatalogFilters filters = RequestCatalogFilters.defaults,
  }) async =>
      const RequestCatalogPage(page: 1, totalPages: 1, results: [
        RequestMediaItem(
          id: 603,
          mediaType: RequestMediaType.movie,
          title: 'Matrix',
          overview: '',
          posterPath: null,
          backdropPath: null,
          releaseDate: '1999-03-31',
          rating: 8,
          status: RequestMediaStatus.unknown,
        ),
      ]);

  @override
  Future<bool> supportsMyRequests() async => false;

  @override
  Future<List<MyRequest>> getMyRequests() async => const [];

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;
}

/// Un serveur qui recommande. [requests] garde les appels et leurs corps ;
/// [open] ouvre ou non l'assistant au compte ; [capable] dit s'il sait
/// recommander ; [failAsk] fait échouer les prochaines demandes.
_Api _server(
  List<String> requests, {
  bool open = true,
  bool capable = true,
  int remaining = 20,
  List<bool>? failAsk,
  Map<String, Object?> Function(Map<String, dynamic> body)? answer,
}) {
  final dio = Dio()
    ..httpClientAdapter = Adapter((options) {
      final path = options.uri.path;
      requests.add('${options.method} $path');
      if (options.method == 'POST' &&
          path == '/api/assistant/recommendations') {
        requests.add('body ${jsonEncode(options.data)}');
        if (failAsk != null && failAsk.isNotEmpty && failAsk.removeAt(0)) {
          return _json({'error': 'Le quota du service est épuisé.'}, 424);
        }
        final body = Map<String, dynamic>.from(options.data as Map);
        return _json(answer?.call(body) ??
            _answer(serverOnly: body['server_only'] == true));
      }
      return switch (path) {
        '/api/ping' => _json({
            'status': 'ok',
            'capabilities': [
              'list_assistant',
              if (capable) 'assistant_recommendations',
            ],
          }),
        '/api/list-assistant' => _json({
            'available': open,
            'daily_limit': 20,
            'remaining': remaining,
          }),
        _ => _json({'error': 'unexpected'}, 404),
      };
    });
  return _Api(dio);
}

/// Le corps de la dernière demande à l'assistant, décodé.
Map<String, dynamic> _asked(List<String> requests) {
  final at = requests.lastIndexOf('POST /api/assistant/recommendations');
  expect(at, isNonNegative, reason: 'aucune demande à l’assistant');
  return jsonDecode(requests[at + 1].substring(5)) as Map<String, dynamic>;
}

RecommendationAnswer _parsed(Map<String, Object?> answer) =>
    RecommendationAnswer.fromJson(
        jsonDecode(jsonEncode(answer)) as Map<String, dynamic>);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('la conversation', () {
    late List<String> requests;
    late RecommendSession session;

    Future<void> open({List<bool>? failAsk, bool capable = true}) async {
      requests = [];
      session = RecommendSession(
          _server(requests, failAsk: failAsk, capable: capable));
      addTearDown(session.dispose);
      await session.refreshAccess();
    }

    RecommendReply reply() => session.turns.whereType<RecommendReply>().last;

    test('une demande part avec ses deux réglages, l’historique par défaut',
        () async {
      await open();
      expect(session.access.available, isTrue);
      await session.ask('  de la SF  ');
      expect(_asked(requests), {
        'messages': [
          {'role': 'user', 'content': 'de la SF'},
        ],
        'server_only': false,
        'use_history': true,
      });
      expect(reply().answer.titles.map((t) => t.title),
          ['Interstellar', 'Arrival', 'The Expanse']);
      expect(session.access.remaining, 19,
          reason: 'la réponse dit ce qu’il reste au compte');
    });

    test('les réglages basculés suivent la demande', () async {
      await open();
      session
        ..serverOnly = true
        ..useHistory = false;
      await session.ask('une comédie');
      final body = _asked(requests);
      expect(body['server_only'], isTrue);
      expect(body['use_history'], isFalse,
          reason: 'sans cela, rien du compte ne sort du serveur');
      expect(reply().answer.serverOnly, isTrue);
    });

    test('la demande suivante rappelle ce qu’il avait recommandé', () async {
      await open();
      await session.ask('de la SF');
      await session.ask('plutôt des années 90');
      expect(_asked(requests)['messages'], [
        {'role': 'user', 'content': 'de la SF'},
        {
          'role': 'assistant',
          'content': '{"reply":"De la science-fiction ambitieuse."}',
        },
        {'role': 'user', 'content': 'plutôt des années 90'},
      ]);
    });

    test('un refus du service se dit, et la demande se repose', () async {
      await open(failAsk: [true]);
      await session.ask('de la SF');
      expect(session.error, 'Le quota du service est épuisé.');
      expect(session.turns, hasLength(1));

      await session.retry();
      expect(session.error, isNull);
      expect(session.turns, hasLength(2));
      expect(_asked(requests)['messages'], hasLength(1),
          reason: 'la même demande, pas une de plus');
    });

    test('un serveur qui ne recommande pas n’ouvre pas l’assistant',
        () async {
      await open(capable: false);
      expect(session.access.available, isFalse);
      expect(requests, isNot(contains('GET /api/list-assistant')));
    });
  });

  group('les titres recommandés', () {
    Future<List<String>> pump(WidgetTester tester, Map<String, Object?> answer,
        {bool canRequest = true}) async {
      final opened = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RecommendResults(
              answer: _parsed(answer),
              canRequest: canRequest,
              onOpen: (_, title) => opened.add(title.title),
            ),
          ),
        ),
      ));
      return opened;
    }

    testWidgets('chacun dit ce que le serveur en a, et s’ouvre',
        (tester) async {
      final opened = await pump(tester, _answer());
      expect(find.text('Sur le serveur'), findsOneWidget);
      expect(find.text('À demander'), findsNWidgets(2));
      expect(find.text('2014 · Série'), findsOneWidget);
      expect(find.text('3 titres · 1 sur le serveur, 2 à demander'),
          findsOneWidget);
      expect(
          find.text('1 titre cité n’a pas été retrouvé dans le catalogue.'),
          findsOneWidget);

      await tester.tap(find.text('Arrival'));
      await tester.tap(find.text('Interstellar'));
      expect(opened, ['Arrival', 'Interstellar']);
    });

    testWidgets('borné au serveur, il dit ce qu’il a écarté', (tester) async {
      await pump(tester, _answer(serverOnly: true, notOnServer: 4));
      expect(find.text('1 titre · tous sur le serveur'), findsOneWidget);
      expect(
          find.text('4 autres idées écartées : le serveur ne les a pas.'),
          findsOneWidget);
      expect(find.text('À demander'), findsNothing);
    });

    testWidgets('qui ne peut rien demander lit l’absent sans l’ouvrir',
        (tester) async {
      final opened = await pump(tester, _answer(), canRequest: false);
      expect(find.text('Pas sur le serveur'), findsNWidgets(2));
      expect(find.text('À demander'), findsNothing);

      await tester.tap(find.text('Arrival'));
      expect(opened, isEmpty);
      await tester.tap(find.text('Interstellar'));
      expect(opened, ['Interstellar'],
          reason: 'ce que le serveur a s’ouvre toujours');
    });
  });

  group('le volet', () {
    Future<(List<String>, RecommendSession)> pump(
      WidgetTester tester, {
      Size size = const Size(440, 900),
      int remaining = 20,
      Map<String, Object?> Function(Map<String, dynamic>)? answer,
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <String>[];
      final session = RecommendSession(
          _server(requests, remaining: remaining, answer: answer));
      addTearDown(session.dispose);
      await tester.runAsync(session.refreshAccess);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RecommendPanel(
            session: session,
            canRequest: true,
            onOpen: (_, __) {},
            onClose: () {},
          ),
        ),
      ));
      // Le volet relit l'accès en s'ouvrant : on laisse la réponse revenir.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 500));
      return (requests, session);
    }

    /// Laisse la demande partir et la réponse revenir, hors du temps simulé.
    Future<void> answered(WidgetTester tester) async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('une idée toute prête part d’un geste', (tester) async {
      final (requests, _) = await pump(tester);
      expect(find.text('Recommande quoi regarder'), findsOneWidget);
      expect(
          find.textContaining('20 demandes restantes aujourd’hui'),
          findsOneWidget);

      await tester.tap(find.text('Une comédie qui est sur le serveur'));
      await answered(tester);
      expect(_asked(requests)['messages'], [
        {'role': 'user', 'content': 'Une comédie qui est sur le serveur'},
      ]);
      expect(find.text('De la science-fiction ambitieuse.'), findsOneWidget);
      expect(find.text('Interstellar'), findsOneWidget);
      expect(
          find.textContaining('19 demandes restantes aujourd’hui'),
          findsOneWidget);
    });

    testWidgets('les deux réglages se basculent, et disent ce qui sort',
        (tester) async {
      final (_, session) = await pump(tester);
      expect(
          find.text('Les derniers titres que tu as terminés sont joints à la '
              'demande, sans ton nom.'),
          findsOneWidget);

      await tester.tap(find.text('Tenir compte de ce que j’ai regardé'));
      await tester.tap(find.text('Sur le serveur uniquement'));
      await tester.pump();
      expect(session.useHistory, isFalse);
      expect(session.serverOnly, isTrue);
      expect(find.textContaining('sans ton nom'), findsNothing,
          reason: 'plus rien du compte ne sort : plus rien à en dire');
    });

    testWidgets('quand le serveur n’a rien de ce qu’il cite, il le dit',
        (tester) async {
      final (_, session) = await pump(
        tester,
        answer: (_) =>
            _answer(serverOnly: true, notOnServer: 6, titles: const []),
      );
      session.ask('une comédie sur le serveur');
      await answered(tester);
      expect(
          find.text('Rien de ce que j’ai trouvé n’est sur le serveur. '
              'Demande sans te limiter au serveur pour voir ces idées.'),
          findsOneWidget);
      expect(find.byType(RecommendResults), findsOneWidget);
      expect(find.textContaining('idées écartées'), findsNothing,
          reason: 'pas de carte vide sous la phrase');
    });

    testWidgets('la limite du jour atteinte, plus rien ne part',
        (tester) async {
      final (requests, _) = await pump(tester, remaining: 0);
      expect(
          find.text('Limite du jour atteinte. Elle se remet à zéro demain.'),
          findsOneWidget);
      await tester.tap(find.text('Une comédie qui est sur le serveur'),
          warnIfMissed: false);
      await answered(tester);
      expect(requests,
          isNot(contains('POST /api/assistant/recommendations')));
    });

    // Un lecteur d'écran lit le nom d'une cible, pas son icône (ADR-0054).
    for (final (name, size) in [
      ('sur un téléphone', const Size(390, 844)),
      ('dans le volet d’un grand écran', const Size(440, 900)),
    ]) {
      testWidgets('le volet nomme chaque cible, $name', (tester) async {
        final handle = tester.ensureSemantics();
        final (_, session) = await pump(tester, size: size);
        session.ask('de la SF');
        await answered(tester);
        expect(find.text('Interstellar'), findsOneWidget);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  });

  group('dans l’onglet Demandes', () {
    Future<List<String>> pump(
      WidgetTester tester, {
      bool open = true,
      bool capable = true,
      Size size = const Size(1400, 900),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <String>[];
      final api = _server(requests, open: open, capable: capable);
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthProvider>(
              create: (_) => AuthProvider(api)),
          ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: const RequestsScreen(),
            ),
          ),
        ),
      ));
      // L'accès à l'assistant se demande au serveur, hors du temps simulé.
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      return requests;
    }

    final button = find.byTooltip('Assistant : que regarder ?');

    testWidgets('le bouton pose le volet à côté du catalogue', (tester) async {
      await pump(tester);
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(RecommendPanel), findsOneWidget);
      expect(find.text('Matrix'), findsOneWidget,
          reason: 'le catalogue reste visible à côté du volet');

      await tester.tap(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      expect(find.byType(RecommendPanel), findsNothing);
    });

    testWidgets('sur téléphone, il s’ouvre en feuille', (tester) async {
      await pump(tester, size: const Size(390, 844));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(RecommendPanel), findsOneWidget);
      expect(find.byType(RequestFiltersSidePanel), findsNothing);
    });

    testWidgets('fermé au compte, le bouton n’existe pas', (tester) async {
      await pump(tester, open: false);
      expect(button, findsNothing);
    });

    testWidgets('sur un serveur qui ne recommande pas, non plus',
        (tester) async {
      final requests = await pump(tester, capable: false);
      expect(button, findsNothing);
      expect(requests, isNot(contains('GET /api/list-assistant')));
    });
  });
}
