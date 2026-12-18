import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/navigation/shell_navigator.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/library_provider.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/providers/search_provider.dart';
import 'package:onyx/screens/requests/requests_screen.dart';
import 'package:onyx/screens/search/desktop/desktop_search_sheet.dart';
import 'package:onyx/screens/shell/desktop_header_search.dart';
import 'package:onyx/screens/shell/shell_tabs.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/search_catalog_fakes.dart';

/// Sur le bureau, l'onglet Demandes n'a plus son propre champ : celui de
/// l'en-tête de la coquille fait sa recherche, sur place et sans voile.
///
/// Demande de l'utilisateur : deux barres de recherche l'une sous l'autre,
/// « je voudrais en garder qu'une », et celle du haut doit « réagir comme la
/// barre classique de demande ».

class _Api extends SearchCatalogApi {
  _Api()
      : super(catalog: {
          'dune': [
            catalogTitle(438631, 'Dune', status: RequestMediaStatus.available),
          ],
        });

  @override
  Future<bool> supportsMyRequests() async => true;

  @override
  Future<List<MyRequest>> getMyRequests() async => const [
        MyRequest(
          tmdbId: 438631,
          mediaType: RequestMediaType.movie,
          title: 'Dune',
          posterPath: null,
          seasons: [],
          status: MyRequestStatus.available,
          requestedAt: null,
          progress: null,
        ),
        MyRequest(
          tmdbId: 603,
          mediaType: RequestMediaType.movie,
          title: 'Matrix',
          posterPath: null,
          seasons: [],
          status: MyRequestStatus.pending,
          requestedAt: null,
          progress: null,
        ),
      ];
}

/// L'en-tête du bureau au-dessus de l'onglet Demandes, comme dans la
/// coquille. [tab] est l'onglet que l'en-tête croit affiché.
Future<_Api> _pump(WidgetTester tester,
    {String? tab = ShellTabs.requests}) async {
  SharedPreferences.setMockInitialValues({});
  final api = _Api();
  final auth = FakeAuth(api, const Permissions(requestMedia: true));
  addTearDown(auth.dispose);
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider(create: (_) => LibraryProvider(api)),
      ChangeNotifierProvider(create: (_) => SearchProvider()),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
    ],
    child: MaterialApp(
      home: Builder(
        // Sans animations : la pastille « en cours » respire sans fin.
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: Scaffold(
            body: Column(
              children: [
                Center(child: DesktopHeaderSearch(width: 500, tab: tab)),
                Expanded(
                  child: Navigator(
                    key: shellNavigatorKey,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => const RequestsScreen(embedded: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  // La pause dans la frappe qui relance le catalogue, puis sa réponse.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'sur le bureau, l’onglet Demandes n’a qu’un champ : celui de l’en-tête',
      (tester) async {
    await _pump(tester);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Rechercher un film ou une série…'), findsOneWidget);
  });

  testWidgets(
      'la frappe dans l’en-tête cherche dans le catalogue des demandes, '
      'sans ouvrir le voile', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSearchSheet), findsNothing);

    await _type(tester, 'dune');
    expect(api.asked.last, 'dune');
    expect(find.text('Résultats pour « dune »'), findsOneWidget);
    expect(find.byType(DesktopSearchSheet), findsNothing);
  });

  testWidgets(
      'dans « Mes demandes », le champ de l’en-tête filtre les demandes',
      (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Mes demandes'));
    await tester.pumpAndSettle();
    expect(find.text('Rechercher dans les demandes…'), findsOneWidget);

    await _type(tester, 'dun');
    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('Matrix'), findsNothing);
  });

  testWidgets(
      'le champ s’ouvre comme ailleurs tant qu’il a le focus, et se referme '
      'avec Échap en gardant la recherche', (tester) async {
    await _pump(tester);
    final search = Provider.of<SearchProvider>(
        tester.element(find.byType(DesktopHeaderSearch)),
        listen: false);
    expect(search.isExpanded, isFalse);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(search.isExpanded, isTrue);
    expect(find.byType(DesktopSearchSheet), findsNothing);

    await _type(tester, 'dune');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(search.isExpanded, isFalse);
    expect(find.text('Résultats pour « dune »'), findsOneWidget);
    expect(find.text('dune'), findsOneWidget);
  });

  testWidgets('sous Windows, un clic ailleurs dans l’app referme le champ',
      (tester) async {
    // Le défaut de Flutter sur un ordinateur laisse le focus au champ : le
    // champ restait ouvert au centre de l'en-tête.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pump(tester);
    final search = Provider.of<SearchProvider>(
        tester.element(find.byType(DesktopHeaderSearch)),
        listen: false);

    await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(search.isExpanded, isTrue);

    await tester.tap(find.text('Populaires'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(search.isExpanded, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
      'hors de l’onglet Demandes, ou une fiche par-dessus, le champ rouvre '
      'la recherche de la bibliothèque', (tester) async {
    await _pump(tester, tab: null);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSearchSheet), findsOneWidget);
  });
}
