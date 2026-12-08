import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/list_assistant.dart';
import 'package:onyx/screens/requests/assistant/recommend_session.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/assistant/assistant_chat.dart';
import 'package:onyx/widgets/global/assistant/assistant_countdown.dart';
import 'package:onyx/widgets/global/assistant/assistant_wait.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une demande arrivée trop tôt pour le service sans clé attend son tour,
/// avec un décompte, puis part seule ; elle se retouche d'ici là (ADR
/// 2026-12-08-fytroz-l-assistant-attend-son-tour).

DioException _tooSoon(int seconds) {
  final options = RequestOptions(path: '/api/assistant/recommendations');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: 424,
      data: {
        'error': 'Le service sans clé espace ses réponses pour tout le '
            'serveur. Réessayez dans $seconds secondes.',
        'retry_after': seconds,
      },
    ),
  );
}

/// Un serveur dont l'assistant refuse d'abord la demande, le temps de
/// l'espacement du service, puis répond.
class _Api extends ApiClient {
  _Api() : super(httpClient: Dio());

  /// Combien de demandes le service refuse encore avant de répondre.
  int refusals = 1;
  final List<String> asked = [];

  @override
  Future<RecommendationAnswer> askRecommendations(
    List<Map<String, String>> messages, {
    bool serverOnly = false,
    bool useHistory = true,
  }) async {
    asked.add(messages.last['content']!);
    if (refusals > 0) {
      refusals--;
      throw _tooSoon(3);
    }
    return const RecommendationAnswer(
      reply: 'Deux idées pour ce soir.',
      titles: [],
      context: '{"reply":"Deux idées pour ce soir."}',
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('le délai du serveur', () {
    test('se lit dans retry_after', () {
      expect(assistantRetryAfter(_tooSoon(31)), const Duration(seconds: 31));
    });

    test('un refus sans délai, ou une limite du jour, reste un échec', () {
      final options = RequestOptions(path: '/x');
      final plain = DioException(
        requestOptions: options,
        response: Response(
            requestOptions: options, statusCode: 424, data: {'error': 'x'}),
      );
      expect(assistantRetryAfter(plain), isNull);
      expect(assistantRetryAfter(_tooSoon(3600)), isNull,
          reason: 'une heure d’attente est la limite du jour, pas un tour');
      expect(assistantRetryAfter(StateError('x')), isNull);
    });
  });

  group('l’attente', () {
    testWidgets(
        'décompte seconde par seconde, puis envoie la demande retouchée',
        (tester) async {
      final sent = <String>[];
      final wait = AssistantWait(onDue: sent.add);
      addTearDown(wait.dispose);

      wait.start('une comédie', const Duration(seconds: 3));
      expect(wait.active, isTrue);
      expect(wait.secondsLeft, 3);
      await tester.pump(const Duration(seconds: 1));
      expect(wait.secondsLeft, 2);
      wait.edit('une comédie française');
      await tester.pump(const Duration(seconds: 2));
      expect(wait.active, isFalse);
      expect(sent, ['une comédie française'],
          reason: 'c’est le texte retouché qui part');
    });

    testWidgets('annulée ou vidée, elle n’envoie rien', (tester) async {
      final sent = <String>[];
      final wait = AssistantWait(onDue: sent.add);
      addTearDown(wait.dispose);

      wait.start('une comédie', const Duration(seconds: 2));
      wait.cancel();
      await tester.pump(const Duration(seconds: 3));
      expect(sent, isEmpty);

      wait.start('une comédie', const Duration(seconds: 2));
      wait.edit('   ');
      await tester.pump(const Duration(seconds: 3));
      expect(sent, isEmpty, reason: 'un champ vidé ne demande plus rien');
    });
  });

  group('la conversation', () {
    testWidgets(
        'trop tôt pour le service, la demande attend au lieu d’échouer, '
        'puis part seule', (tester) async {
      final api = _Api();
      final session = RecommendSession(api);
      addTearDown(session.dispose);

      // Hors de runAsync : le décompte doit vivre dans le temps simulé.
      session.ask('une comédie');
      await tester.pump();
      expect(session.error, isNull, reason: 'une attente n’est pas un échec');
      expect(session.turns, isEmpty,
          reason: 'la demande quitte la conversation le temps d’attendre');
      expect(session.wait.active, isTrue);
      expect(session.wait.text, 'une comédie');
      expect(session.wait.secondsLeft, 3);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(api.asked, ['une comédie', 'une comédie']);
      expect(session.wait.active, isFalse);
      expect(session.turns.whereType<RecommendReply>(), hasLength(1));
    });
  });

  group('le champ', () {
    testWidgets(
        'la demande en attente revient dans le champ, le bouton compte, '
        'et le champ se vide quand elle part', (tester) async {
      final sent = <String>[];
      final wait = AssistantWait(onDue: sent.add);
      final controller = TextEditingController();
      final sync = AssistantDraftSync(wait: wait, controller: controller);
      addTearDown(() {
        sync.dispose();
        controller.dispose();
        wait.dispose();
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Spacer(),
              AssistantComposer(
                controller: controller,
                wait: wait,
                enabled: true,
                onSend: () {},
                hint: 'Décris ce que tu veux dans cette liste',
                maxLength: 600,
                note: '',
              ),
            ],
          ),
        ),
      ));
      expect(find.byType(AssistantCountdownRing), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);

      wait.start('des films Ghibli', const Duration(seconds: 3));
      await tester.pump();
      expect(controller.text, 'des films Ghibli');
      expect(find.byType(AssistantCountdownRing), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.readOnly, isFalse, reason: 'le texte se retouche');

      await tester.enterText(
          find.byType(TextField), 'des films Ghibli, par année');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('2'), findsOneWidget, reason: 'les secondes défilent');

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(sent, ['des films Ghibli, par année']);
      expect(controller.text, isEmpty);
      expect(find.byType(AssistantCountdownRing), findsNothing);
    });

    testWidgets('toucher le décompte annule l’envoi, le texte reste',
        (tester) async {
      final sent = <String>[];
      final wait = AssistantWait(onDue: sent.add);
      final controller = TextEditingController();
      final sync = AssistantDraftSync(wait: wait, controller: controller);
      addTearDown(() {
        sync.dispose();
        controller.dispose();
        wait.dispose();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(child: AssistantCountdownRing(wait: wait)),
        ),
      ));
      wait.start('une série courte', const Duration(seconds: 5));
      await tester.pump();
      await tester.tap(find.byType(AssistantCountdownRing));
      await tester.pump(const Duration(seconds: 6));
      expect(sent, isEmpty);
      expect(controller.text, 'une série courte');
    });
  });
}
