import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_catalog_filters.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/requests_screen.dart';
import 'package:onyx/screens/requests/widgets/request_filter_bar.dart';
import 'package:onyx/screens/requests/widgets/request_filters_fab.dart';
import 'package:onyx/screens/requests/widgets/request_filters_side_panel.dart';
import 'package:onyx/screens/requests/widgets/request_status_dot.dart';
import 'package:onyx/screens/requests/widgets/request_type_switch.dart';
import 'package:onyx/screens/requests/widgets/requests_in_flight_strip.dart';
import 'package:onyx/screens/requests/widgets/requests_view_switch.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/drop_entrance.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'onglet Demandes a deux vues, « Découvrir » et « Mes demandes », sous le
/// même en-tête : on voit qu'une demande avance sans quitter le catalogue.

class _Api extends ApiClient {
  _Api({this.mine = const [], this.supported = true, this.extra = 0});

  final List<MyRequest> mine;
  final bool supported;

  /// Des affiches de plus, pour une grille plus haute que l'écran.
  final int extra;

  @override
  Future<RequestCatalogPage> getRequestCatalog({
    required int page,
    required String type,
    String? query,
    RequestCatalogFilters filters = RequestCatalogFilters.defaults,
  }) async =>
      RequestCatalogPage(page: 1, totalPages: 1, results: [
        for (var i = 0; i < extra; i++)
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
        const RequestMediaItem(
          id: 603,
          mediaType: RequestMediaType.movie,
          title: 'Matrix',
          overview: '',
          posterPath: null,
          backdropPath: null,
          releaseDate: '1999-03-31',
          rating: 8,
          status: RequestMediaStatus.processing,
        ),
        const RequestMediaItem(
          id: 438631,
          mediaType: RequestMediaType.movie,
          title: 'Dune',
          overview: '',
          posterPath: null,
          backdropPath: null,
          releaseDate: '2021-09-15',
          rating: 8,
          status: RequestMediaStatus.available,
        ),
      ]);

  @override
  Future<bool> supportsMyRequests() async => supported;

  @override
  Future<List<MyRequest>> getMyRequests() async => mine;

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;
}

const _downloading = MyRequest(
  tmdbId: 603,
  mediaType: RequestMediaType.movie,
  title: 'Matrix',
  posterPath: null,
  seasons: [],
  status: MyRequestStatus.processing,
  requestedAt: null,
  progress: 62,
);

const _pending = MyRequest(
  tmdbId: 1399,
  mediaType: RequestMediaType.tv,
  title: 'Game of Thrones',
  posterPath: null,
  seasons: [2],
  status: MyRequestStatus.pending,
  requestedAt: null,
  progress: null,
);

const _arrived = MyRequest(
  tmdbId: 438631,
  mediaType: RequestMediaType.movie,
  title: 'Dune',
  posterPath: null,
  seasons: [],
  status: MyRequestStatus.available,
  requestedAt: null,
  progress: null,
);

Future<void> _pump(WidgetTester tester, _Api api,
    {Size size = const Size(1400, 900), bool reduceMotion = true}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
    ],
    // Sans animations : la pastille « en cours » d'une affiche respire sans
    // fin, et pumpAndSettle ne rendrait jamais la main.
    child: MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data:
              MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: const RequestsScreen(),
        ),
      ),
    ),
  ));
  // La pastille « en cours » respire sans fin quand les animations jouent :
  // on laisse passer le temps au lieu d'attendre qu'elle se taise.
  if (reduceMotion) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// Laisse jouer [DropEntrance] jusqu'au bout, image par image, sans attendre
/// les boucles : la mesure de la barre attend la fin d'une image, et le
/// geste part à la suivante.
Future<void> _settleDrop(WidgetTester tester) async {
  const frame = Duration(milliseconds: 16);
  for (var elapsed = Duration.zero;
      elapsed < DropEntrance.enter + const Duration(milliseconds: 100);
      elapsed += frame) {
    await tester.pump(frame);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      '« Mes demandes » est une vue de l’onglet, et compte les demandes en route',
      (tester) async {
    await _pump(tester, _Api(mine: const [_downloading, _pending, _arrived]));

    expect(find.byType(RequestsViewSwitch), findsOneWidget);
    // Deux en route sur trois : celle qui est arrivée ne se compte pas.
    expect(find.bySemanticsLabel('Mes demandes, 2 en cours'), findsOneWidget);

    await tester.tap(find.text('Mes demandes'));
    await tester.pumpAndSettle();
    // La vue remplace le catalogue sous le même en-tête : pas de nouvelle
    // page, et ses compteurs sont là.
    expect(find.byType(RequestsViewSwitch), findsOneWidget);
    expect(find.byType(RequestTypeSwitch), findsNothing);
    expect(find.bySemanticsLabel('Toutes : 3'), findsOneWidget);

    await tester.tap(find.text('Découvrir'));
    await tester.pumpAndSettle();
    expect(find.byType(RequestTypeSwitch), findsOneWidget);
  });

  testWidgets('un serveur sans « Mes demandes » n’a qu’une vue, sans sélecteur',
      (tester) async {
    await _pump(tester, _Api(supported: false));

    expect(find.byType(RequestsViewSwitch), findsNothing);
    expect(find.byType(RequestsInFlightStrip), findsNothing);
    expect(find.text('Demandes'), findsOneWidget);
  });

  testWidgets(
      'le bandeau montre les demandes en route, la plus avancée d’abord, '
      'et « Tout voir » ouvre la vue', (tester) async {
    await _pump(tester, _Api(mine: const [_pending, _downloading, _arrived]));

    final strip = find.byType(RequestsInFlightStrip);
    expect(strip, findsOneWidget);
    Finder inStrip(String text) =>
        find.descendant(of: strip, matching: find.text(text));
    expect(inStrip('Dune'), findsNothing, reason: 'arrivée : plus à suivre');
    expect(tester.getTopLeft(inStrip('Matrix')).dx,
        lessThan(tester.getTopLeft(inStrip('Game of Thrones')).dx),
        reason: 'le téléchargement à 62 % passe avant la demande en attente');
    expect(inStrip('62 %'), findsOneWidget);
    expect(inStrip('En attente d’approbation'), findsOneWidget);

    await tester.tap(inStrip('Tout voir'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Toutes : 3'), findsOneWidget);
  });

  testWidgets('sans demande en route, pas de bandeau', (tester) async {
    await _pump(tester, _Api(mine: const [_arrived]));
    expect(find.byType(RequestsInFlightStrip), findsNothing);
  });

  // Le bandeau se relit toutes les quelques secondes tant qu'une demande est
  // en route : une relecture qui ne change rien ne redessine pas l'onglet.
  test('relire des demandes inchangées ne prévient pas les écrans', () async {
    final provider = MediaRequestsProvider(_Api(mine: const [_downloading]));
    var notified = 0;
    provider.addListener(() => notified++);

    await provider.refreshMine();
    await provider.refreshMine();

    expect(provider.inFlight, hasLength(1));
    expect(notified, 1);
  });

  testWidgets(
      'le type, les filtres et le tri tiennent sur une barre, et la pastille '
      'd’une affiche dit son statut', (tester) async {
    await _pump(tester, _Api(mine: const [_downloading]));

    // Le sélecteur de type est dans la barre des capsules, plus au-dessus.
    expect(
        find.descendant(
            of: find.byType(RequestFilterBar),
            matching: find.byType(RequestTypeSwitch)),
        findsOneWidget);

    // Une pastille nommée par affiche : le titre que le compte télécharge
    // dit son avancement, l'autre son statut.
    final tags = tester
        .widgetList<RequestStatusDot>(find.byType(RequestStatusDot))
        .toList();
    expect(tags.every((tag) => tag.labelled), isTrue);
    expect(
        find.descendant(
            of: find.byType(RequestStatusDot), matching: find.text('62 %')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(RequestStatusDot),
            matching: find.text('Disponible')),
        findsOneWidget);
  });

  testWidgets(
      'dans « Mes demandes », la recherche de l’en-tête filtre les demandes',
      (tester) async {
    await _pump(tester, _Api(mine: const [_downloading, _arrived]));
    await tester.tap(find.text('Mes demandes'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'dun');
    await tester.pumpAndSettle();
    expect(find.text('Dune'), findsOneWidget);
    expect(find.text('Matrix'), findsNothing);
  });

  for (final (name, size) in [
    ('sur grand écran', const Size(1400, 900)),
    ('sur téléphone', const Size(390, 844)),
  ]) {
    testWidgets(
        '$name, l’en-tête reste en haut quand la grille défile, '
        'le bandeau et la barre partent', (tester) async {
      await _pump(tester, _Api(mine: const [_downloading], extra: 60),
          size: size);
      final search = find.byType(TextField);
      final views = find.byType(RequestsViewSwitch);
      final searchAtRest = tester.getTopLeft(search).dy;

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2500));
      await tester.pumpAndSettle();
      final searchTop = tester.getTopLeft(search).dy;
      final viewsTop = tester.getTopLeft(views).dy;
      // Sur téléphone, le titre est parti et l'en-tête est monté d'autant ;
      // sur grand écran, rien n'a bougé.
      expect(searchTop, lessThanOrEqualTo(searchAtRest));
      expect(viewsTop, greaterThanOrEqualTo(0));

      // Plus bas encore, l'en-tête ne bouge plus, et se touche toujours.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(search).dy, searchTop);
      expect(tester.getTopLeft(views).dy, viewsTop);
      await tester.tap(find.text('Mes demandes'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Toutes : 1'), findsOneWidget);
    });
  }

  group('le bouton flottant des filtres', () {
    Finder fab() => find.byType(RequestFiltersFab).hitTestable();

    testWidgets(
        'sur grand écran, il attend dehors tant que la barre des filtres se '
        'voit, entre quand elle passe sous l’en-tête et ressort à son retour',
        (tester) async {
      await _pump(tester, _Api(extra: 60), reduceMotion: false);
      expect(fab(), findsNothing);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      // En route, il arrive du bord droit : il n'est pas encore à sa place.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final enRoute = tester
          .getTopLeft(find.byType(RequestFiltersFab, skipOffstage: false))
          .dx;
      await _settleDrop(tester);
      final atRest = tester.getTopLeft(fab()).dx;
      expect(enRoute, greaterThan(atRest));

      await tester.tap(fab());
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RequestFiltersSidePanel), findsOneWidget);
      // Le panneau ouvert a sa croix : le bouton repart.
      await _settleDrop(tester);
      expect(fab(), findsNothing);
      await tester.tap(find.byTooltip('Fermer les filtres'));
      await tester.pump(const Duration(seconds: 1));
      await _settleDrop(tester);
      expect(fab(), findsOneWidget);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
      await _settleDrop(tester);
      expect(fab(), findsNothing);
      expect(find.byType(RequestFiltersFab), findsNothing,
          reason: 'reparti, il ne se peint plus');
    });

    testWidgets('sur téléphone en portrait, seule entrée des filtres, il reste',
        (tester) async {
      await _pump(tester, _Api(extra: 60), size: const Size(390, 844));
      expect(fab(), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(fab(), findsOneWidget);
    });

    testWidgets(
        'sur téléphone en paysage, les capsules sont en haut : il suit la '
        'règle du grand écran', (tester) async {
      await _pump(tester, _Api(extra: 60), size: const Size(844, 390));
      expect(find.byType(RequestFilterBar), findsOneWidget);
      expect(fab(), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(fab(), findsOneWidget);
    });

    testWidgets('sous « réduire les animations », il entre en fondu, sur place',
        (tester) async {
      await _pump(tester, _Api(extra: 60));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final enRoute = tester
          .getTopLeft(find.byType(RequestFiltersFab, skipOffstage: false))
          .dx;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(fab()).dx, enRoute);
    });
  });

  testWidgets('le bandeau et la barre défilent sous l’en-tête épinglé',
      (tester) async {
    await _pump(tester, _Api(mine: const [_downloading], extra: 60));
    final strip = find.byType(RequestsInFlightStrip);
    final stripTop = tester.getTopLeft(strip).dy;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(strip).dy, lessThan(stripTop));
  });

  testWidgets('sur téléphone, l’en-tête s’empile et le bandeau résume',
      (tester) async {
    await _pump(tester, _Api(mine: const [_pending, _downloading]),
        size: const Size(390, 844));

    expect(tester.takeException(), isNull);
    expect(find.byType(RequestsViewSwitch), findsOneWidget);
    // Une seule carte : la plus avancée, et le compte des autres.
    final strip = find.byType(RequestsInFlightStrip);
    expect(find.descendant(of: strip, matching: find.text('Matrix')),
        findsOneWidget);
    expect(
        find.descendant(
            of: strip, matching: find.text('+ 1 autre demande en cours')),
        findsOneWidget);
    // Les capsules restent dans le bouton flottant (ADR-0132).
    expect(find.byType(RequestFilterBar), findsNothing);
  });
}
