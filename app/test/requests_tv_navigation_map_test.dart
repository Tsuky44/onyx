import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_catalog_filters.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/requests_screen.dart';
import 'package:onyx/screens/requests/widgets/my_request_card.dart';
import 'package:onyx/screens/requests/widgets/request_counters.dart';
import 'package:onyx/screens/requests/widgets/request_media_card.dart';
import 'package:onyx/screens/requests/widgets/requests_in_flight_strip.dart';
import 'package:onyx/screens/shell/shell_header_zone.dart';
import 'package:onyx/screens/shell/shell_tab_stack.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/tv/nav/tv_nav_engine.dart';
import 'package:onyx/tv/tv_focus_ring.dart';
import 'package:onyx/widgets/global/glass_chrome.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tv_nav_harness.dart';

/// La carte de navigation de l'onglet Demandes sur un téléviseur : « depuis X,
/// telle flèche amène en Y », pour les deux systèmes de navigation.
///
/// Le banc pose le vrai [RequestsScreen] sous l'en-tête du shell, comme
/// `MainShell`. Un téléviseur a la même interface que les autres écrans : le
/// sélecteur « Découvrir / Mes demandes », le bandeau des demandes en cours,
/// et « Mes demandes » en vue de l'onglet. Avant, il gardait l'ancien en-tête,
/// et « Mes demandes » y était un bouton qui ouvrait un autre écran.

MyRequest _request(int tmdbId, String title, MyRequestStatus status,
        {double? progress}) =>
    MyRequest(
      tmdbId: tmdbId,
      mediaType: RequestMediaType.movie,
      title: title,
      posterPath: null,
      seasons: const [],
      status: status,
      requestedAt: null,
      progress: progress,
      requestIds: [tmdbId],
    );

/// Deux demandes en route, une arrivée, et un catalogue plus haut que l'écran.
class _Api extends ApiClient {
  _Api({this.supported = true});

  /// Faux : le serveur ne relaie pas les demandes du compte.
  final bool supported;

  @override
  Future<RequestCatalogPage> getRequestCatalog({
    required int page,
    required String type,
    String? query,
    RequestCatalogFilters filters = RequestCatalogFilters.defaults,
  }) async =>
      RequestCatalogPage(page: 1, totalPages: 1, results: [
        for (var i = 0; i < 24; i++)
          RequestMediaItem(
            id: 10000 + i,
            mediaType: RequestMediaType.movie,
            title: 'Film $i',
            overview: '',
            posterPath: null,
            backdropPath: null,
            releaseDate: '2020-01-01',
            rating: 7,
            status: RequestMediaStatus.unknown,
          ),
      ]);

  @override
  Future<bool> supportsMyRequests() async => supported;

  @override
  Future<bool> supportsRequestWithdraw() async => true;

  @override
  Future<List<MyRequest>> getMyRequests() async => [
        _request(603, 'Matrix', MyRequestStatus.processing, progress: 62),
        _request(27205, 'Inception', MyRequestStatus.pending),
        _request(438631, 'Dune', MyRequestStatus.available),
      ];

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;
}

const _tabs = <String, String>{'home': 'Accueil', 'requests': 'Demandes'};

/// L'en-tête par-dessus l'onglet Demandes, comme `MainShell` les pose sur un
/// téléviseur.
class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final FocusNode _header = FocusNode(
    debugLabel: 'shell-header',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final Map<String, FocusNode> _tabNodes = {
    for (final tab in _tabs.keys) tab: FocusNode(debugLabel: 'nav-tab-$tab'),
  };

  @override
  void dispose() {
    for (final node in _tabNodes.values) {
      node.dispose();
    }
    _header.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ShellTabStack(
              selected: 'requests',
              mounted: const {'requests'},
              tabs: const {
                'home': SizedBox.shrink(),
                'requests': RequestsScreen(embedded: true),
              },
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ShellHeaderZone(
              focusNode: _header,
              // Ce que fait `MainShell._headerEntry`.
              entryFor: (landed) => _tabNodes.values.contains(landed)
                  ? _tabNodes['requests']
                  : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final MapEntry(key: tab, value: label) in _tabs.entries)
                    GlassNavTab(
                      label: label,
                      selected: tab == 'requests',
                      focusNode: _tabNodes[tab],
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Les textes sous [node], dans l'ordre de l'écran.
List<String> _textsOf(FocusNode node) {
  final texts = <String>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Text) {
      final text = widget.data ?? widget.textSpan?.toPlainText();
      if (text != null) texts.add(text);
      return;
    }
    element.visitChildren(visit);
  }

  (node.context! as Element).visitChildren(visit);
  return texts;
}

const _decisions = {'Supprimer', 'Refuser', 'Approuver'};

/// Ce que la télécommande désigne : l'onglet par son nom, une affiche ou une
/// demande par son titre, un compteur par sa famille, un bouton par son texte.
String? _labelOf(FocusNode node) {
  final context = node.context;
  if (context == null) return null;
  final tab = context.findAncestorWidgetOfExactType<GlassNavTab>();
  if (tab != null) return tab.label;
  final poster = context.findAncestorWidgetOfExactType<RequestMediaCard>();
  if (poster != null) return poster.item.title;
  final own = focusedLabelOf(node);
  final card = context.findAncestorWidgetOfExactType<MyRequestCard>();
  if (card != null) {
    final title = card.request.title;
    return _decisions.contains(own) ? '$own $title' : 'demande $title';
  }
  if (context.findAncestorWidgetOfExactType<RequestCounters>() != null) {
    // Le compte, puis le nom de la famille.
    return 'compteur ${_textsOf(node).last}';
  }
  return own;
}

String? _focused() {
  final node = FocusManager.instance.primaryFocus;
  return node == null ? null : _labelOf(node);
}

Future<void> _focusOn(WidgetTester tester, String label) async {
  final node = FocusManager.instance.rootScope.traversalDescendants.firstWhere(
    (node) => node.context != null && _labelOf(node) == label,
    orElse: () => fail('aucune cible « $label »'),
  );
  node.requestFocus();
  await TvNavHarness.settle(tester);
  await tester.pumpAndSettle();
  expect(_focused(), label, reason: 'point de départ');
}

const _up = TraversalDirection.up;
const _down = TraversalDirection.down;
const _left = TraversalDirection.left;
const _right = TraversalDirection.right;

const _search = 'Rechercher un film ou une série…';

typedef _Step = ({String from, TraversalDirection direction, String to});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  TvNavHarness.forEachEngine((engine) {
    Future<TvNavHarness> pump(WidgetTester tester,
        {bool supported = true}) async {
      final api = _Api(supported: supported);
      final harness = await TvNavHarness.pump(
        tester,
        const _Shell(),
        engine: engine,
        around: (app) => MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: api),
            ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
          ],
          child: app,
        ),
      );
      await tester.pumpAndSettle();
      return harness;
    }

    /// Ouvre « Mes demandes » comme à la télécommande : OK sur son segment.
    Future<TvNavHarness> pumpMine(WidgetTester tester) async {
      final nav = await pump(tester);
      await _focusOn(tester, 'Mes demandes');
      await nav.select();
      await tester.pumpAndSettle();
      return nav;
    }

    testWidgets(
        'un téléviseur a la nouvelle interface : les deux vues et le '
        'bandeau des demandes en cours', (tester) async {
      await pump(tester);

      expect(find.text('Demandes'), findsWidgets);
      expect(find.text('Découvrir'), findsOneWidget);
      expect(find.text('Mes demandes'), findsOneWidget);
      expect(find.byType(RequestsInFlightStrip), findsOneWidget);
      expect(find.text('Vos demandes en cours'), findsOneWidget);
      // L'ancien en-tête : le titre « Demander » et sa phrase.
      expect(find.text('Demander'), findsNothing);
      expect(
        find.text('Recherchez et demandez de nouveaux films et séries'),
        findsNothing,
      );
    });

    // Bas depuis l'onglet affiché entre dans la page par son en-tête, sur la
    // vue montrée, et non sur une carte plus bas. Sous dpad, la page n'est
    // pas une zone : on entre par la cible la plus proche sous l'onglet,
    // comme sur l'accueil.
    final entry = engine == TvNavEngine.dpad ? 'Inception' : 'Découvrir';

    final discover = <_Step>[
      (from: 'Demandes', direction: _down, to: entry),
      (from: 'Découvrir', direction: _up, to: 'Demandes'),
      // L'en-tête : le sélecteur de vue, puis la recherche.
      (from: 'Découvrir', direction: _right, to: 'Mes demandes'),
      (from: 'Mes demandes', direction: _left, to: 'Découvrir'),
      (from: 'Mes demandes', direction: _right, to: _search),
      (from: _search, direction: _left, to: 'Mes demandes'),
      // Le bandeau des demandes en cours, la plus avancée d'abord.
      (from: 'Découvrir', direction: _down, to: 'Matrix'),
      (from: 'Matrix', direction: _up, to: 'Découvrir'),
      (from: 'Matrix', direction: _right, to: 'Inception'),
      (from: 'Inception', direction: _left, to: 'Matrix'),
      // Puis la barre du catalogue et la grille.
      (from: 'Matrix', direction: _down, to: 'Tout'),
      (from: 'Tout', direction: _up, to: 'Matrix'),
      (from: 'Tout', direction: _right, to: 'Films'),
      (from: 'Séries', direction: _right, to: 'Filtres avancés'),
      (from: 'Filtres avancés', direction: _left, to: 'Séries'),
      (from: 'Tout', direction: _down, to: 'Film 0'),
      (from: 'Film 0', direction: _up, to: 'Tout'),
      (from: 'Film 0', direction: _right, to: 'Film 1'),
    ];

    for (final step in discover) {
      testWidgets(
          'Découvrir : depuis « ${step.from} », ${step.direction.name} → '
          '« ${step.to} »', (tester) async {
        final nav = await pump(tester);
        await _focusOn(tester, step.from);
        await nav.press(step.direction);
        await tester.pumpAndSettle();
        expect(_focused(), step.to);
      });
    }

    testWidgets(
        'OK sur « Mes demandes » montre la vue sans perdre le focus, '
        'et OK sur « Découvrir » en revient', (tester) async {
      final nav = await pumpMine(tester);

      expect(find.byType(RequestCounters), findsOneWidget);
      expect(find.byType(RequestsInFlightStrip), findsNothing);
      // Le focus n'est pas parti avec l'en-tête du catalogue : sans cela, le
      // garde-fou le renvoyait en haut de l'écran, sur la barre.
      expect(_focused(), 'Mes demandes');

      await nav.press(_left);
      expect(_focused(), 'Découvrir');
      await nav.select();
      await tester.pumpAndSettle();

      expect(find.byType(RequestsInFlightStrip), findsOneWidget);
      expect(_focused(), 'Découvrir');

      // De retour au catalogue, l'en-tête est de nouveau l'entrée de la page.
      await nav.press(_up);
      expect(_focused(), 'Demandes');
      await nav.press(_down);
      await tester.pumpAndSettle();
      expect(_focused(), entry);
    });

    // L'en-tête n'a alors que sa recherche, à l'autre bout de l'écran : la
    // page garde son entrée ordinaire, en haut à gauche.
    testWidgets(
        'sans demandes du compte, pas de sélecteur : Bas depuis la barre '
        'arrive sur « Tout »', (tester) async {
      final nav = await pump(tester, supported: false);

      expect(find.text('Découvrir'), findsNothing);
      expect(find.byType(RequestsInFlightStrip), findsNothing);
      await _focusOn(tester, 'Demandes');
      await nav.press(_down);
      await tester.pumpAndSettle();
      expect(_focused(), 'Tout');
      // Sous dpad, la page n'est pas une zone : c'est l'affiche la plus proche
      // sous l'onglet.
    }, skip: engine == TvNavEngine.dpad);

    final mine = <_Step>[
      // De l'en-tête aux compteurs, puis aux demandes.
      (from: 'Découvrir', direction: _down, to: 'compteur Toutes'),
      (from: 'compteur Toutes', direction: _up, to: 'Découvrir'),
      (from: 'compteur Toutes', direction: _right, to: 'compteur En attente'),
      (from: 'compteur En attente', direction: _left, to: 'compteur Toutes'),
      (from: 'compteur Toutes', direction: _down, to: 'demande Matrix'),
      (from: 'demande Matrix', direction: _up, to: 'compteur Toutes'),
      (from: 'demande Matrix', direction: _down, to: 'demande Inception'),
      (from: 'demande Inception', direction: _up, to: 'demande Matrix'),
      // La décision d'une carte s'atteint par la droite, depuis la carte.
      (from: 'demande Matrix', direction: _right, to: 'Supprimer Matrix'),
    ];

    for (final step in mine) {
      testWidgets(
          'Mes demandes : depuis « ${step.from} », ${step.direction.name} → '
          '« ${step.to} »', (tester) async {
        final nav = await pumpMine(tester);
        await _focusOn(tester, step.from);
        await nav.press(step.direction);
        await tester.pumpAndSettle();
        expect(_focused(), step.to);
      });
    }

    // Haut depuis une demande tombait sur « Supprimer » de celle du dessus :
    // les boutons d'une carte sont hors du parcours, et ne s'atteignent que
    // par elle.
    testWidgets(
        'le bouton d’une demande : gauche revient à sa carte, bas passe à la '
        'demande suivante', (tester) async {
      final nav = await pumpMine(tester);
      await _focusOn(tester, 'demande Matrix');

      await nav.press(_right);
      expect(_focused(), 'Supprimer Matrix');
      // Au bord de la carte, droite ne file pas ailleurs.
      await nav.press(_right);
      expect(_focused(), 'Supprimer Matrix');
      await nav.press(_left);
      expect(_focused(), 'demande Matrix');

      await nav.press(_right);
      await nav.press(_down);
      await tester.pumpAndSettle();
      expect(_focused(), 'demande Inception');
    });

    // Dans « Mes demandes », l'en-tête n'est pas l'entrée de la page : la
    // mémoire de l'onglet rend la demande qu'on avait quittée. Sous dpad, la
    // page n'est pas une zone et n'a pas cette mémoire (`TvRegion.page`).
    testWidgets('redescendre de la barre ramène à la demande quittée',
        (tester) async {
      final nav = await pumpMine(tester);
      await _focusOn(tester, 'demande Inception');
      await _focusOn(tester, 'Demandes');
      await nav.press(_down);
      await tester.pumpAndSettle();
      expect(_focused(), 'demande Inception');
    }, skip: engine == TvNavEngine.dpad);

    // Une carte de Material n'a pour focus qu'un voile : vu sur une Apple TV,
    // on ne savait pas quelle demande était visée.
    testWidgets(
        'la carte visée porte l’anneau de focus : bandeau, compteur, '
        'demande', (tester) async {
      bool ringed(String text) => tester
          .widget<TvFocusRing>(find
              .ancestor(of: find.text(text), matching: find.byType(TvFocusRing))
              .first)
          .visible;

      final nav = await pump(tester);
      expect(ringed('Matrix'), isFalse);
      await _focusOn(tester, 'Matrix');
      expect(ringed('Matrix'), isTrue);

      await _focusOn(tester, 'Mes demandes');
      await nav.select();
      await tester.pumpAndSettle();
      await _focusOn(tester, 'compteur En attente');
      expect(ringed('En attente'), isTrue);
      await _focusOn(tester, 'demande Inception');
      expect(ringed('Inception'), isTrue);
      expect(ringed('Matrix'), isFalse);
    });
  });
}
