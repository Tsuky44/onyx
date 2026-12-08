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

/// L'assistant de liste se règle dans Paramètres → Serveur (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste) : une clé est testée
/// avant d'être enregistrée, et c'est le service qui dit le modèle.

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

/// Un serveur réduit aux réglages de l'assistant. [puts] et [tests] gardent
/// les corps reçus ; [accepts] dit si le service accepte la clé testée.
class _Server {
  _Server({this.accepts = true});

  final bool accepts;
  String audience = 'all';
  String provider = 'groq';
  String model = '';
  bool keySet = false;
  bool enabled = false;
  int limit = 20;
  List<int> users = [];
  final List<Map<String, dynamic>> puts = [];
  final List<Map<String, dynamic>> tests = [];

  Map<String, dynamic> get _settings => {
        'mediahub_url': '',
        'mediahub_api_key_set': false,
        'tmdb_api_key_set': true,
        'tmdb_language': 'fr-FR',
        'playback_logs_enabled': true,
        'playback_stats_enabled': true,
        'otp_policy': 'optional',
        'list_assistant_enabled': enabled,
        'list_assistant_provider': provider,
        'list_assistant_api_key_set': keySet,
        'list_assistant_model': model,
        'list_assistant_audience': audience,
        'list_assistant_users': users,
        'list_assistant_daily_limit': limit,
      };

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
          case 'GET /api/list-people':
            return _json([
              {'id': 4, 'username': 'bob', 'avatar': ''},
            ]);
          case 'PUT /api/settings':
            puts.add(body);
            provider = body['list_assistant_provider'] as String? ?? provider;
            model = body['list_assistant_model'] as String? ?? model;
            keySet = keySet || body['list_assistant_api_key'] != null;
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

Future<void> _open(WidgetTester tester, _Server server) async {
  // Assez haut pour les trois groupes : aucun bouton à faire défiler.
  tester.view.physicalSize = const Size(1100, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [Provider<ApiClient>.value(value: server.api)],
    child: const MaterialApp(home: Scaffold(body: ListAssistantPage())),
  ));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('« Enregistrer » teste la clé, puis l’enregistre avec le modèle',
      (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.enterText(
        find.widgetWithText(TextField, 'Clé d’API'), 'gsk_test');
    await _press(tester, 'Enregistrer');

    expect(server.tests.single, {'provider': 'groq', 'api_key': 'gsk_test'});
    expect(server.puts.single, {
      'list_assistant_provider': 'groq',
      'list_assistant_api_key': 'gsk_test',
      'list_assistant_model': 'openai/gpt-oss-120b',
    });
    expect(find.text('Le service répond.'), findsOneWidget);
  });

  testWidgets('une clé que le service refuse n’est pas enregistrée',
      (tester) async {
    final server = _Server(accepts: false);
    await _open(tester, server);
    await tester.enterText(
        find.widgetWithText(TextField, 'Clé d’API'), 'mauvaise');
    await _press(tester, 'Enregistrer');

    expect(server.tests, hasLength(1));
    expect(server.puts, isEmpty);
    expect(find.text('Le service refuse cette clé.'), findsOneWidget);
  });

  testWidgets('changer de service teste la clé chez le nouveau, pas l’ancien',
      (tester) async {
    final server = _Server()..keySet = true;
    await _open(tester, server);
    await tester
        .tap(find.widgetWithText(SettingsSegmentButton, 'Google Gemini'));
    await tester.pumpAndSettle();
    await _press(tester, 'Tester');

    expect(server.tests.single, {'provider': 'gemini'},
        reason: 'sans clé tapée, le serveur décide : il n’envoie jamais la '
            'clé d’un service à un autre');
    expect(server.puts, isEmpty);
  });

  testWidgets(
      'sans rien régler, le service répond sans clé : il suffit d’allumer',
      (tester) async {
    final server = _Server()..provider = 'pollinations';
    await _open(tester, server);

    expect(find.widgetWithText(TextField, 'Clé d’API'), findsNothing,
        reason: 'un service sans clé ne montre pas de champ à remplir');
    expect(find.textContaining('Créer une clé'), findsNothing);
    expect(find.textContaining('Sans clé ni compte'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(server.puts.single, {'list_assistant_enabled': true});
    expect(find.text(
            'Le bouton « Assistant » apparaît dans les listes et dans la recherche.'),
        findsOneWidget);
  });

  testWidgets('revenir au service sans clé s’enregistre sans le tester',
      (tester) async {
    final server = _Server()..keySet = true;
    await _open(tester, server);
    await tester
        .tap(find.widgetWithText(SettingsSegmentButton, 'Pollinations'));
    await tester.pumpAndSettle();
    await _press(tester, 'Enregistrer');

    expect(server.tests, isEmpty,
        reason: 'le service sans clé compte chaque demande');
    expect(server.puts.single, {'list_assistant_provider': 'pollinations'});
  });

  testWidgets('l’interrupteur, le public et la limite partent tout de suite',
      (tester) async {
    final server = _Server();
    await _open(tester, server);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(SettingsSegmentButton, 'Personnes choisies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('bob'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Plus de demandes par jour'));
    await tester.pumpAndSettle();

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
