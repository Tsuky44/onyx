import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/navigation/shell_navigator.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/home_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/providers/search_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/requests/assistant/recommend_session.dart';
import 'package:onyx/screens/shell/desktop_header_search.dart';
import 'package:onyx/screens/shell/phone_search.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/download_manager.dart';
import 'package:onyx/theme/app_icons.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/phone_search_harness.dart';
import 'support/search_catalog_fakes.dart';

/// Le mode assistant de la recherche (ADR
/// 2026-12-07-fytroz-la-recherche-a-un-mode-assistant).
///
/// Demande de l'utilisateur : « lorsqu'on soit dans la recherche il y ait un
/// bouton à droite de la barre qui lance le mode assistant et là ça nous dit
/// qu'on peut décrire nos besoins pour avoir les réponses de l'IA ».

const _starLabel = 'Assistant : que regarder ?';
const _backLabel = 'Revenir à la recherche';
const _welcome = 'Dis ce que tu as envie de regarder';
const _hint = 'Décris ce que tu as envie de regarder';

/// Un serveur dont l'assistant recommande, ouvert ou non au compte.
class _Api extends SearchCatalogApi {
  _Api({this.open = true})
      : super(
          movies: [libraryMovie(1, 'Dune', day: 3)],
          shows: [libraryMedia(11, 'Dark', type: MediaType.show, day: 4)],
        );

  final bool open;

  /// Les demandes reçues par l'assistant.
  final List<String> questions = [];

  @override
  Future<bool> supportsRecommendations() async => true;

  @override
  Future<ListAssistantAccess> getListAssistantAccess() async =>
      ListAssistantAccess(available: open, dailyLimit: 20, remaining: 20);

  @override
  Future<RecommendationAnswer> askRecommendations(
    List<Map<String, String>> messages, {
    bool serverOnly = false,
    bool useHistory = true,
  }) async {
    questions.add(messages.last['content']!);
    return const RecommendationAnswer(
      reply: 'Deux idées pour ce soir.',
      titles: [
        ListAssistantTitle(
          tmdbId: 603,
          mediaType: WatchListMediaType.movie,
          title: 'Matrix',
          mediaId: 1,
        ),
      ],
      context: '{"reply":"Deux idées pour ce soir."}',
      remaining: 19,
    );
  }
}

List<SingleChildWidget> _providers(_Api api, FakeAuth auth) => [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<WatchListsProvider>(
        create: (_) => WatchListsProvider(api)..debugMarkSupported(),
      ),
      ChangeNotifierProvider<DownloadManager>.value(
          value: DownloadManager.instance),
      ChangeNotifierProvider<HomeProvider>(create: (_) => HomeProvider(api)),
      ChangeNotifierProvider<LibraryProvider>(
          create: (_) => LibraryProvider(api)),
      ChangeNotifierProvider<SearchProvider>(create: (_) => SearchProvider()),
      ChangeNotifierProvider<MediaRequestsProvider>(
          create: (_) => MediaRequestsProvider(api)),
    ];

Finder get _field => find.byType(TextField);

String? _hintOf(WidgetTester tester) =>
    tester.widget<TextField>(_field).decoration?.hintText;

void main() {
  group('sur le bureau', () {
    Future<_Api> pump(WidgetTester tester, {bool open = true}) async {
      SharedPreferences.setMockInitialValues({});
      final api = _Api(open: open);
      final auth = FakeAuth(api, const Permissions());
      addTearDown(auth.dispose);
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: _providers(api, auth),
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const Center(child: DesktopHeaderSearch(width: 500)),
                Expanded(
                  child: Navigator(
                    key: shellNavigatorKey,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => const Center(child: Text('Accueil')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(_field);
      await tester.pumpAndSettle();
      return api;
    }

    SearchProvider search(WidgetTester tester) =>
        Provider.of<SearchProvider>(tester.element(_field), listen: false);

    testWidgets('recherche ouverte, l’étoile est au bout du champ',
        (tester) async {
      await pump(tester);

      final star = find.byTooltip(_starLabel);
      expect(star, findsOneWidget);
      expect(
        tester.getCenter(star).dx,
        greaterThan(tester.getRect(_field).center.dx),
        reason: 'à droite de la barre',
      );
      expect(find.descendant(of: _field, matching: star), findsOneWidget);
    });

    testWidgets('fermé au compte, pas d’étoile', (tester) async {
      await pump(tester, open: false);

      expect(find.byTooltip(_starLabel), findsNothing);
    });

    testWidgets(
        'l’étoile fait parler la barre à l’assistant : la feuille dit quoi '
        'décrire, Entrée demande, la réponse arrive', (tester) async {
      final api = await pump(tester);

      await tester.tap(find.byTooltip(_starLabel));
      await tester.pumpAndSettle();
      expect(search(tester).isAssistant, isTrue);
      expect(_hintOf(tester), _hint);
      expect(find.textContaining(_welcome), findsOneWidget);
      expect(find.text('Ajoutés récemment'), findsNothing);

      await tester.enterText(_field, 'une comédie pour ce soir');
      await tester.pump();
      expect(search(tester).query, isEmpty,
          reason: 'une demande ne filtre pas les titres');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(api.questions, ['une comédie pour ce soir']);
      expect(find.text('une comédie pour ce soir'), findsOneWidget,
          reason: 'la demande est dans la conversation');
      expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
      expect(find.text('Deux idées pour ce soir.'), findsOneWidget);
      expect(find.text('Matrix'), findsOneWidget);
    });

    // Demande de l'utilisateur : « le texte déjà envoyé ne peut pas être
    // sélectionné ni copié ».
    testWidgets(
        'la demande envoyée et la réponse se sélectionnent, le champ aussi',
        (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip(_starLabel));
      await tester.pumpAndSettle();

      await tester.enterText(_field, 'une comédie pour ce soir');
      await tester.pump();
      final field = tester.widget<TextField>(_field);
      expect(field.enabled ?? true, isTrue);
      expect(field.selectionEnabled, isTrue,
          reason: 'le texte du champ se sélectionne');

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      for (final text in [
        'une comédie pour ce soir',
        'Deux idées pour ce soir.',
      ]) {
        expect(
            find.byWidgetPredicate(
                (w) => w is SelectableText && w.data == text),
            findsOneWidget,
            reason: '« $text » se sélectionne et se copie');
      }
    });

    testWidgets('l’étoile rend la recherche, et la conversation reste',
        (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip(_starLabel));
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'un film court');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(_backLabel));
      await tester.pumpAndSettle();
      expect(search(tester).isAssistant, isFalse);
      expect(find.text('Deux idées pour ce soir.'), findsNothing);
      expect(_hintOf(tester), 'Titre, film, série…');

      await tester.tap(find.byTooltip(_starLabel));
      await tester.pumpAndSettle();
      expect(find.text('Deux idées pour ce soir.'), findsOneWidget);
    });

    testWidgets('Échap referme tout : la recherche rouvre en recherche',
        (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip(_starLabel));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(search(tester).isExpanded, isFalse);
      expect(search(tester).isAssistant, isFalse);
    });
  });

  group('sur le téléphone', () {
    Future<_Api> pump(WidgetTester tester, {bool open = true}) async {
      SharedPreferences.setMockInitialValues({});
      final api = _Api(open: open);
      final auth = FakeAuth(api, const Permissions());
      addTearDown(auth.dispose);
      final session = PhoneSearchSession(
        navigatorKey: shellNavigatorKey,
        assistant: RecommendSession(api),
      );
      addTearDown(session.dispose);
      await tester.binding.setSurfaceSize(const Size(400, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: _providers(api, auth),
        child: MaterialApp(home: phoneSearchHarness(session)),
      ));
      await tester.pumpAndSettle();
      await openPhoneSearchIn(tester, session);
      return api;
    }

    testWidgets('l’étoile est dans la bulle, à droite du champ',
        (tester) async {
      await pump(tester);

      final star = find.bySemanticsLabel(_starLabel);
      expect(star, findsOneWidget);
      expect(tester.getCenter(star).dx,
          greaterThan(tester.getCenter(_field).dx));
    });

    testWidgets('fermé au compte, pas d’étoile', (tester) async {
      await pump(tester, open: false);

      expect(find.bySemanticsLabel(_starLabel), findsNothing);
    });

    testWidgets(
        'touchée, la bulle devient le champ de l’assistant et la page sa '
        'conversation', (tester) async {
      final api = await pump(tester);
      expect(find.text('Ajoutés récemment'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(_starLabel));
      await tester.pumpAndSettle();
      expect(_hintOf(tester), _hint);
      expect(find.textContaining(_welcome), findsOneWidget);
      expect(find.text('Ajoutés récemment'), findsNothing);

      await tester.enterText(_field, 'une série courte');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();

      expect(api.questions, ['une série courte']);
      expect(find.text('Deux idées pour ce soir.'), findsOneWidget);
      expect(find.text('Matrix'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(_backLabel));
      await tester.pumpAndSettle();
      expect(find.text('Ajoutés récemment'), findsOneWidget);
      expect(find.byIcon(AppIcons.search), findsWidgets);
    });
  });
}
