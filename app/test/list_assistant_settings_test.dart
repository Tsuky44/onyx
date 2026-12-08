import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/pages/list_assistant_page.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_doubles.dart';

/// L'assistant se règle dans Paramètres → Serveur (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste) : plusieurs services
/// classés, chacun avec sa clé (ADR
/// 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services). Une clé est
/// testée avant d'être enregistrée, et c'est le service qui dit le modèle.

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

/// Un service allumé, sans clé ni modèle.
Map<String, dynamic> _service(String provider) => {
      'provider': provider,
      'enabled': true,
      'keyless': provider == 'pollinations',
      'api_key_set': false,
      'model': '',
    };

/// Un serveur réduit aux réglages de l'assistant. [puts] et [tests] gardent
/// les corps reçus ; [accepts] dit si le service accepte la clé testée ;
/// [ranked] à faux en fait un serveur d'avant le classement.
class _Server {
  _Server({this.accepts = true, this.ranked = true});

  final bool accepts;
  final bool ranked;
  String audience = 'all';
  bool enabled = false;
  int limit = 20;
  List<int> users = [];

  /// Le classement, dans l'ordre conseillé, sans aucune clé.
  List<Map<String, dynamic>> services = [
    _service('groq'),
    _service('gemini'),
    _service('openrouter'),
    _service('pollinations'),
  ];

  /// Ce que l'état en direct dit d'un service, à la place de ce qui se
  /// déduit des réglages.
  final Map<String, Map<String, dynamic>> live = {};
  final List<Map<String, dynamic>> puts = [];
  final List<Map<String, dynamic>> tests = [];

  /// Donne une clé et un modèle à un service.
  void ready(String provider, String model) {
    final service = services.firstWhere((s) => s['provider'] == provider);
    service['api_key_set'] = true;
    service['model'] = model;
  }

  static bool _usable(Map<String, dynamic> s) =>
      s['enabled'] == true &&
      (s['keyless'] == true ||
          (s['api_key_set'] == true && (s['model'] as String).isNotEmpty));

  Map<String, dynamic> get _settings => {
        'mediahub_url': '',
        'mediahub_api_key_set': false,
        'tmdb_api_key_set': true,
        'tmdb_language': 'fr-FR',
        'playback_logs_enabled': true,
        'playback_stats_enabled': true,
        'otp_policy': 'optional',
        'list_assistant_enabled': enabled,
        'list_assistant_provider': 'groq',
        'list_assistant_api_key_set': false,
        'list_assistant_model': '',
        if (ranked) 'list_assistant_services': services,
        'list_assistant_audience': audience,
        'list_assistant_users': users,
        'list_assistant_daily_limit': limit,
      };

  Map<String, dynamic> get _status {
    String? active;
    final out = <Map<String, dynamic>>[];
    for (final s in services) {
      final provider = s['provider'] as String;
      var state = 'ready';
      if (s['enabled'] != true) {
        state = 'disabled';
      } else if (!_usable(s)) {
        state = 'no_key';
      } else if (live[provider]?['state'] == 'resting') {
        state = 'resting';
      } else if (active == null && enabled) {
        state = 'active';
        active = provider;
      }
      out.add({
        'provider': provider,
        'requests_today': 0,
        'answers_total': 0,
        'models': <Object>[],
        ...?live[provider],
        'state': state,
      });
    }
    return {'enabled': enabled, 'active': active ?? '', 'services': out};
  }

  /// Comme le serveur : les services cités prennent l'ordre reçu, les autres
  /// suivent dans leur ordre d'avant.
  void _rank(List<dynamic> updates) {
    final left = {for (final s in services) s['provider'] as String: s};
    final next = <Map<String, dynamic>>[];
    for (final raw in updates) {
      final update = Map<String, dynamic>.from(raw as Map);
      final service = left.remove(update['provider'])!;
      if (update['enabled'] is bool) service['enabled'] = update['enabled'];
      if (update['clear_api_key'] == true) service['api_key_set'] = false;
      if (update['api_key'] is String) service['api_key_set'] = true;
      if (update['model'] is String) service['model'] = update['model'];
      next.add(service);
    }
    services = [...next, ...left.values];
  }

  ApiClient get api {
    final dio = Dio()
      ..httpClientAdapter = Adapter((options) {
        final body = options.data is Map
            ? Map<String, dynamic>.from(options.data as Map)
            : <String, dynamic>{};
        switch ('${options.method} ${options.uri.path}') {
          case 'GET /api/ping':
            return _json({
              'status': 'ok',
              'capabilities': ['list_assistant'],
            });
          case 'GET /api/settings':
            return _json(_settings);
          case 'GET /api/settings/list-assistant/status':
            return ranked ? _json(_status) : _json({'error': 'absent'}, 404);
          case 'GET /api/list-people':
            return _json([
              {'id': 4, 'username': 'bob', 'avatar': ''},
            ]);
          case 'PUT /api/settings':
            puts.add(body);
            if (body['list_assistant_services'] is List) {
              _rank(body['list_assistant_services'] as List);
            }
            enabled = body['list_assistant_enabled'] as bool? ?? enabled;
            audience = body['list_assistant_audience'] as String? ?? audience;
            limit = body['list_assistant_daily_limit'] as int? ?? limit;
            if (body['list_assistant_users'] is List) {
              users = (body['list_assistant_users'] as List).cast<int>();
            }
            return _json(_settings);
          case 'POST /api/settings/list-assistant/test':
            tests.add(body);
            return _json(accepts
                ? {
                    'ok': true,
                    'reason': 'ok',
                    'message': 'Le service répond.',
                    'models': ['openai/gpt-oss-120b', 'autre-modele'],
                    'model': 'openai/gpt-oss-120b',
                  }
                : {
                    'ok': false,
                    'reason': 'invalid_key',
                    'message': 'Le service refuse cette clé.',
                    'models': <String>[],
                    'model': '',
                  });
          default:
            return _json({'error': 'unexpected'}, 404);
        }
      });
    return ApiClient(httpClient: dio);
  }
}

/// Laisse arriver une réponse partie sans qu'on l'attende (l'état en direct).
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, _Server server) async {
  // Assez haut pour toute la carte, un panneau ouvert compris : aucun bouton
  // à faire défiler.
  tester.view.physicalSize = const Size(1100, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [Provider<ApiClient>.value(value: server.api)],
    child: const MaterialApp(home: Scaffold(body: ListAssistantPage())),
  ));
  await _settle(tester);
}

Future<void> _press(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await _settle(tester);
}

/// L'ordre que l'app envoie : tous les services, chacun avec ce qui change.
List<Map<String, dynamic>> _order(List<String> providers,
        [Map<String, Map<String, dynamic>> changes = const {}]) =>
    [
      for (final provider in providers)
        {'provider': provider, ...?changes[provider]},
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      '« Enregistrer » teste la clé d’un service, puis l’enregistre sans '
      'toucher au classement', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await _press(tester, 'Groq');
    await tester.enterText(
        find.widgetWithText(TextField, 'Clé d’API'), 'gsk_test');
    await _press(tester, 'Enregistrer');

    expect(server.tests.single, {'provider': 'groq', 'api_key': 'gsk_test'});
    expect(server.puts.single, {
      'list_assistant_services':
          _order(['groq', 'gemini', 'openrouter', 'pollinations'], {
        'groq': {'api_key': 'gsk_test', 'model': 'openai/gpt-oss-120b'},
      }),
    });
  });

  testWidgets('une clé que le service refuse n’est pas enregistrée',
      (tester) async {
    final server = _Server(accepts: false);
    await _open(tester, server);
    await _press(tester, 'Groq');
    await tester.enterText(
        find.widgetWithText(TextField, 'Clé d’API'), 'mauvaise');
    await _press(tester, 'Enregistrer');

    expect(server.tests, hasLength(1));
    expect(server.puts, isEmpty);
    expect(find.text('Le service refuse cette clé.'), findsOneWidget);
  });

  testWidgets('tester un service n’envoie jamais la clé d’un autre',
      (tester) async {
    final server = _Server()..ready('groq', 'openai/gpt-oss-120b');
    await _open(tester, server);
    await _press(tester, 'Google Gemini');
    // Le dernier « Tester » de la page est celui du panneau ouvert, sous le
    // service principal.
    await _press(tester, 'Tester');

    expect(server.tests.single, {'provider': 'gemini'},
        reason: 'sans clé tapée, le serveur décide : il n’envoie jamais la '
            'clé d’un service à un autre');
    expect(server.puts, isEmpty);
  });

  testWidgets(
      'sans rien régler, le service sans clé est le principal : il suffit '
      'd’allumer', (tester) async {
    final server = _Server();
    await _open(tester, server);

    expect(find.text('SERVICE PRINCIPAL'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Clé d’API'), findsNothing,
        reason: 'un service sans clé ne montre pas de champ à remplir');
    expect(find.textContaining('Sans clé ni compte'), findsOneWidget);
    expect(find.text('Sans clé ou éteints, donc ignorés'), findsOneWidget);

    // Le premier interrupteur est celui de l'assistant ; le suivant, celui
    // du service principal.
    await tester.tap(find.byType(Switch).first);
    await _settle(tester);
    expect(server.puts.single, {'list_assistant_enabled': true});
    expect(
        find.text('Le bouton « Assistant » apparaît dans les listes et dans '
            'la recherche.'),
        findsOneWidget);
    expect(find.text('En service'), findsOneWidget);
  });

  testWidgets('éteindre le seul service qui répond le dit', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.byType(Switch).last);
    await _settle(tester);

    expect(server.puts.single, {
      'list_assistant_services':
          _order(['groq', 'gemini', 'openrouter', 'pollinations'], {
        'pollinations': {'enabled': false},
      }),
    });
    expect(find.textContaining('Aucun service ne peut répondre'),
        findsOneWidget);
    expect(find.text('SERVICE PRINCIPAL'), findsNothing);
  });

  testWidgets('monter un relais le fait passer devant, les autres suivent',
      (tester) async {
    final server = _Server()
      ..ready('groq', 'openai/gpt-oss-120b')
      ..ready('gemini', 'gemini-2.5-flash');
    await _open(tester, server);
    await _press(tester, 'Google Gemini');
    // La flèche du service principal est grisée ; la dernière est celle du
    // relais ouvert.
    await tester.tap(find.byTooltip('Monter dans le classement').last);
    await _settle(tester);

    expect(server.puts.single, {
      'list_assistant_services':
          _order(['gemini', 'groq', 'openrouter', 'pollinations']),
    }, reason: 'un service sans clé garde sa place dans l’ordre du serveur');
  });

  testWidgets('« Rétablir l’ordre conseillé » renvoie le classement d’origine',
      (tester) async {
    final server = _Server();
    server.services = server.services.reversed.toList();
    await _open(tester, server);
    await _press(tester, 'Rétablir l’ordre conseillé');

    expect(server.puts.single, {
      'list_assistant_services':
          _order(['groq', 'gemini', 'openrouter', 'pollinations']),
    });
    expect(find.text('Rétablir l’ordre conseillé'), findsNothing);
  });

  testWidgets(
      'l’état en direct dit qui répond, qui se repose et ce que chaque '
      'modèle a servi', (tester) async {
    final server = _Server()
      ..enabled = true
      ..ready('groq', 'openai/gpt-oss-120b')
      ..ready('gemini', 'gemini-2.5-flash');
    server.live['groq'] = {
      'state': 'resting',
      'reason': 'quota',
      'retry_after_seconds': 600,
      'requests_today': 31,
      'answers_total': 120,
      'models': [
        {'model': 'openai/gpt-oss-120b', 'answers': 118},
        {'model': 'ancien-modele', 'answers': 2},
      ],
    };
    server.live['gemini'] = {
      'requests_today': 2,
      'answers_total': 2,
      'models': [
        {'model': 'gemini-2.5-flash', 'answers': 2},
      ],
    };
    await _open(tester, server);

    expect(find.textContaining('Quota atteint · reprise dans'), findsOneWidget);
    expect(find.text('En service'), findsOneWidget,
        reason: 'Groq au quota : Gemini a pris le relais');
    expect(find.text('gemini-2.5-flash · 2 réponses'), findsOneWidget);
    // Le service principal montre son détail, modèle par modèle.
    expect(find.text('31 demandes'), findsOneWidget);
    expect(find.text('120 réponses'), findsOneWidget);
    expect(find.text('ancien-modele'), findsOneWidget);
    expect(find.text('118 réponses'), findsOneWidget);
  });

  testWidgets(
      'un serveur d’avant le classement garde son seul service, réglé comme '
      'avant', (tester) async {
    final server = _Server(ranked: false);
    await _open(tester, server);

    expect(find.text('Utiliser ce service'), findsNothing);
    expect(find.textContaining('n’utilise qu’un service à la fois'),
        findsOneWidget);

    await _press(tester, 'Groq');
    await tester.enterText(
        find.widgetWithText(TextField, 'Clé d’API'), 'gsk_test');
    await _press(tester, 'Enregistrer');
    expect(server.puts.single, {
      'list_assistant_provider': 'groq',
      'list_assistant_api_key': 'gsk_test',
      'list_assistant_model': 'openai/gpt-oss-120b',
    });
  });

  testWidgets('l’interrupteur, le public et la limite partent tout de suite',
      (tester) async {
    final server = _Server();
    await _open(tester, server);

    await tester.tap(find.byType(Switch).first);
    await _settle(tester);
    await tester
        .tap(find.widgetWithText(SettingsSegmentButton, 'Personnes choisies'));
    await _settle(tester);
    await tester.tap(find.text('bob'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Plus de demandes par jour'));
    await _settle(tester);

    expect(server.puts, [
      {'list_assistant_enabled': true},
      {'list_assistant_audience': 'picked'},
      {
        'list_assistant_users': [4],
      },
      {'list_assistant_daily_limit': 25},
    ]);
    expect(find.text('25 demandes par jour'), findsOneWidget);
  });
}
