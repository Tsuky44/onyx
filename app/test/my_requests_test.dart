import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_transfer.dart';
import 'package:onyx/screens/requests/my_requests_screen.dart';
import 'package:onyx/screens/requests/request_stage.dart';
import 'package:onyx/screens/requests/request_transfer_words.dart';
import 'package:onyx/screens/requests/widgets/my_request_card.dart';
import 'package:onyx/screens/requests/widgets/request_stepper.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/empty_state.dart';
import 'package:onyx/widgets/global/onyx_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';

/// « Mes demandes » montre ce que le compte a demandé et où ça en est, en
/// lots rendus par le serveur depuis MediaHub ou OnyxHub (ADR-0073, ADR-0089).

class _Api extends ApiClient {
  _Api(this.requests,
      {this.all = const [],
      this.access = RequestAccess.basic,
      this.withdraw = false});
  final List<MyRequest> requests;
  final List<MyRequest> all;
  final RequestAccess access;
  final bool withdraw;
  final moderated = <(List<int>, RequestModeration, String?)>[];
  final withdrawn = <List<int>>[];

  @override
  Future<bool> supportsRequestWithdraw() async => withdraw;

  @override
  Future<void> withdrawRequests(List<int> requestIds) async {
    withdrawn.add(requestIds);
  }

  @override
  Future<List<MyRequest>> getMyRequests() async => [
        for (final request in requests)
          if (!request.requestIds.any(_gone.contains)) request
      ];

  /// Les lignes retirées : la relecture d'après ne les rend plus.
  Set<int> get _gone => {for (final ids in withdrawn) ...ids};

  @override
  Future<List<MyRequest>> getAllRequests() async => all;

  @override
  Future<RequestAccess> getRequestAccess() async => access;

  @override
  Future<void> moderateRequests(List<int> requestIds, RequestModeration action,
      {String? reason}) async {
    moderated.add((requestIds, action, reason));
  }
}

const _moderator = RequestAccess(
  service: 'mediahub',
  linked: true,
  canRequest: true,
  canReadAll: true,
  canModerate: true,
  canDelete: false,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUp(NoticeBench.reset);

  test('lit une demande au format d’OnyxHub', () {
    final request = MyRequest.fromJson({
      'tmdbId': 1399,
      'mediaType': 'tv',
      'title': 'Game of Thrones',
      'posterPath': '/got.jpg',
      'seasons': [1, 2],
      'status': 'processing',
      'requestedAt': '2026-10-20T10:00:00.000Z',
      'progress': 42.5,
    });
    expect(request.mediaType, RequestMediaType.tv);
    expect(request.seasons, [1, 2]);
    expect(request.status, MyRequestStatus.processing);
    expect(request.progress, 42.5);
    expect(request.posterUrl, 'https://image.tmdb.org/t/p/w185/got.jpg');
    // Toucher la demande ouvre sa fiche, rechargée depuis TMDB par son id.
    expect(request.toRequestItem().id, 1399);
    expect(request.toRequestItem().status, RequestMediaStatus.processing);
  });

  test('une affiche en adresse complète n’est pas préfixée une seconde fois',
      () {
    const full = 'https://artworks.thetvdb.com/banners/got.jpg';
    final request = MyRequest.fromJson({'tmdbId': 1399, 'posterPath': full});
    expect(request.posterUrl, full);
    expect(request.toRequestItem().posterUrl, full);
    expect(MyRequest.fromJson({'posterPath': ''}).posterUrl, isNull);
    expect(MyRequest.fromJson({'posterPath': null}).posterUrl, isNull);
  });

  test(
      'un statut inconnu d’OnyxHub se lit « en attente », pas comme une erreur',
      () {
    expect(MyRequest.fromJson({'status': 'bientôt'}).status,
        MyRequestStatus.pending);
  });

  testWidgets(
      'chaque demande dit son statut, et sa progression pendant le téléchargement',
      (tester) async {
    const downloading = MyRequest(
      tmdbId: 603,
      mediaType: RequestMediaType.movie,
      title: 'Matrix',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.processing,
      requestedAt: null,
      progress: 40,
    );
    const done = MyRequest(
      tmdbId: 1399,
      mediaType: RequestMediaType.tv,
      title: 'Game of Thrones',
      posterPath: null,
      seasons: [1],
      status: MyRequestStatus.available,
      requestedAt: null,
      progress: null,
    );
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api([downloading, done]),
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Matrix'), findsOneWidget);
    // Une demande en route montre son parcours, pas une pastille : l'étape
    // où elle en est, et la progression chiffrée du téléchargement.
    expect(find.byType(RequestStepper), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : Téléchargement'), findsOneWidget);
    expect(find.text('40 %'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    // Une demande arrivée garde sa pastille, en capitales comme chez OnyxHub.
    expect(find.text('Saison 1'), findsOneWidget);
    expect(find.text('DISPONIBLE'), findsOneWidget);
  });

  test('le parcours d’une demande se lit de son statut', () {
    List<RequestStepState> states(MyRequestStatus status) =>
        [for (final step in RequestTimeline.steps(status)) step.state];
    const done = RequestStepState.done;
    const todo = RequestStepState.todo;

    // Demandé, téléchargement, import, disponible : les mêmes quatre étapes
    // que dans MediaHub et sorraa.
    expect([
      for (final step in RequestTimeline.steps(MyRequestStatus.processing))
        step.label
    ], [
      'Demandé',
      'Téléchargement',
      'Import',
      'Disponible'
    ]);
    // En attente d'une décision, la demande n'a pas encore passé la première.
    expect(states(MyRequestStatus.pending),
        [RequestStepState.waiting, todo, todo, todo]);
    // Approuvée : aucune release n'est encore à télécharger. Le parcours
    // s'arrête entre « Demandé » et « Téléchargement », sans allumer ce
    // dernier : rien ne se télécharge.
    expect(states(MyRequestStatus.approved),
        [done, RequestStepState.awaited, todo, todo]);
    expect(states(MyRequestStatus.processing),
        [done, RequestStepState.active, todo, todo]);
    expect(states(MyRequestStatus.available), [done, done, done, done]);
    // Une raison d'attente du compagnon l'arrête au même endroit, quel que
    // soit le statut.
    expect([
      for (final step
          in RequestTimeline.steps(MyRequestStatus.processing, waiting: true))
        step.state
    ], [
      done,
      RequestStepState.awaited,
      todo,
      todo
    ]);
  });

  test(
      'le parcours suit l’étape que le compagnon donne : téléchargement, import',
      () {
    List<RequestStepState> states(RequestTransferSummary transfer) => [
          for (final step in RequestTimeline.steps(MyRequestStatus.processing,
              transfer: transfer))
            step.state
        ];
    const done = RequestStepState.done;
    const todo = RequestStepState.todo;

    // Le téléchargement est fini, la copie dans la bibliothèque tourne.
    expect(
        states(const RequestTransferSummary(
          step: RequestTransferStep.importing,
          state: RequestTransferState.active,
          progress: 37.5,
        )),
        [done, done, RequestStepState.active, todo]);
    // Un téléchargement sans source est bloqué, pas « en cours ».
    expect(
        states(const RequestTransferSummary(
          step: RequestTransferStep.downloading,
          state: RequestTransferState.stuck,
          progress: 12,
        )),
        [done, RequestStepState.stuck, todo, todo]);
    expect(
        states(const RequestTransferSummary(
          step: RequestTransferStep.importing,
          state: RequestTransferState.failed,
          progress: 0,
        )),
        [done, done, RequestStepState.failed, todo]);

    // La barre chiffre l'étape en cours : ici l'import, pas le téléchargement.
    const importing = MyRequest(
      tmdbId: 603,
      mediaType: RequestMediaType.movie,
      title: 'Matrix',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.processing,
      requestedAt: null,
      progress: 100,
      transfer: RequestTransferSummary(
        step: RequestTransferStep.importing,
        state: RequestTransferState.active,
        progress: 37.5,
      ),
    );
    expect(RequestTimeline.stepProgress(importing), 0.375);
    expect(RequestTimeline.shortLabel(importing), '38 %');
    expect(RequestTimeline.sentence(importing), 'Import dans la bibliothèque');
  });

  test('un titre pas encore sorti dit sa date de sortie dans le bandeau', () {
    MyRequest awaiting(String date, {String status = 'approved'}) =>
        MyRequest.fromJson({
          'tmdbId': 438631,
          'mediaType': 'movie',
          'status': status,
          'waiting': {
            'message': 'Pas encore sorti, le téléchargement démarrera après '
                'sa sortie ($date).',
            'releaseDate': '${date}T00:00:00Z',
          },
        });
    final now = DateTime(2026, 12, 4, 23, 30);
    expect(RequestTimeline.upcomingRelease(awaiting('2026-12-18'), now),
        DateTime(2026, 12, 18));
    // Le jour même, la date tient encore ; la veille passée, plus rien.
    expect(RequestTimeline.upcomingRelease(awaiting('2026-12-04'), now),
        DateTime(2026, 12, 4));
    expect(
        RequestTimeline.upcomingRelease(awaiting('2026-12-03'), now), isNull);
    // Arrivé ou refusé : il n'attend plus sa sortie.
    expect(
        RequestTimeline.upcomingRelease(
            awaiting('2026-12-18', status: 'available'), now),
        isNull);

    // MediaHub avec sorraa ne donne pas de date : celle de TMDB, posée par
    // Onyx, la remplace. Celle du serveur passe devant celle du compagnon :
    // c'est le jour dont parle la raison d'attente.
    final fromTmdb = MyRequest.fromJson({
      'tmdbId': 1,
      'mediaType': 'tv',
      'status': 'approved',
      'releaseDate': '2026-12-20',
      'waiting': {'message': 'Release non disponible'},
    });
    expect(RequestTimeline.upcomingRelease(fromTmdb, now),
        DateTime(2026, 12, 20));
    expect(
        MyRequest.fromJson({
          'status': 'approved',
          'releaseDate': '2026-12-20',
          'waiting': {
            'message': 'Pas encore sorti',
            'releaseDate': '2027-01-05T00:00:00Z'
          },
        }).releaseDate,
        DateTime(2026, 12, 20));

    // La date reste dans l'étiquette même quand la raison est précise.
    final future = awaiting('2099-12-18');
    expect(RequestTimeline.shortLabel(future), startsWith('Sortie le 18'));
    expect(RequestTimeline.sentence(future), startsWith('Pas encore sorti'));
    final silent = MyRequest.fromJson({
      'tmdbId': 2,
      'mediaType': 'movie',
      'status': 'pending',
      'releaseDate': '2099-12-18',
    });
    expect(RequestTimeline.shortLabel(silent), startsWith('Sortie le 18'));
    expect(RequestTimeline.sentence(silent),
        'Le téléchargement partira à sa sortie.');
  });

  test('la date ne se répète pas quand la raison la dit déjà', () {
    MyRequest inTheaters({required bool said}) => MyRequest.fromJson({
          'tmdbId': 3,
          'mediaType': 'movie',
          'status': 'approved',
          'releaseDate': '2099-01-20',
          'releaseInReason': said,
          'waiting': {
            'message': said
                ? 'Au cinéma depuis le 18 novembre, sortie numérique le '
                    '20 janvier 2099 : aucune release avant.'
                : 'Cette demande n’est pas encore partie au téléchargement.',
          },
        });
    final said = inTheaters(said: true);
    expect(RequestTimeline.shortLabel(said), 'En attente');
    expect(RequestTimeline.sentence(said),
        startsWith('Au cinéma depuis le 18 novembre'));
    // Une raison qui ne parle pas de la sortie laisse la date à l'étiquette.
    final unsaid = inTheaters(said: false);
    expect(RequestTimeline.shortLabel(unsaid), startsWith('Sortie le 20'));
    expect(RequestTimeline.sentence(unsaid), startsWith('Cette demande'));
  });

  test('une demande lit son parcours dans « transfer », absent sans sorraa',
      () {
    final request = MyRequest.fromJson({
      'tmdbId': 1399,
      'mediaType': 'tv',
      'status': 'processing',
      'progress': 80.8,
      'transfer': {
        'step': 'download',
        'state': 'active',
        'progress': 80.8,
        'count': 2
      },
    });
    expect(request.transfer?.step, RequestTransferStep.downloading);
    expect(request.transfer?.state, RequestTransferState.active);
    expect(request.transfer?.count, 2);
    expect(RequestTimeline.sentence(request), '2 téléchargements en cours');
    expect(MyRequest.fromJson({'status': 'processing'}).transfer, isNull);
  });

  test('une demande arrivée lit ce qui vient d’arriver et le temps mis', () {
    final request = MyRequest.fromJson({
      'tmdbId': 603,
      'mediaType': 'movie',
      'status': 'available',
      'arrived': {
        'count': 1,
        'importedAt': '2026-11-30T20:06:46.000Z',
        'recap': {
          'waitSeconds': 12,
          'downloadSeconds': 92,
          'importSeconds': 14,
          'transferSeconds': 106,
          'totalSeconds': 118,
        },
      },
    });
    expect(request.justArrived, isTrue);
    expect(request.arrived?.count, 1);
    expect(request.arrived?.importedAt, DateTime.utc(2026, 11, 30, 20, 6, 46));
    expect(RequestTransferWords.recapOf(request.arrived!.recap), [
      'Attente 12 s',
      'Téléchargement 1 min 32 s',
      'Import 14 s',
      'Total 1 min 58 s',
    ]);
    // Sans « arrived » (hors sorraa, ou arrivée depuis plus de dix heures),
    // la carte n'a que son statut ; une demande encore en route ne dit pas
    // d'arrivée, même si le compagnon en glissait une.
    expect(MyRequest.fromJson({'status': 'available'}).justArrived, isFalse);
    expect(
        MyRequest.fromJson({
          'status': 'processing',
          'arrived': {'count': 1}
        }).justArrived,
        isFalse);
  });

  test('plusieurs releases arrivées se disent ensemble, sans séparer les étapes',
      () {
    final arrived = RequestArrival(
      count: 3,
      importedAt: DateTime(2026, 11, 30, 20, 10),
      recap: const RequestTransferRecap(
          waitSeconds: 12, transferSeconds: 300, totalSeconds: 312),
    );
    expect(
        RequestTransferWords.arrival(arrived,
            now: DateTime(2026, 11, 30, 21)),
        [
          'Arrivé à 20:10',
          '3 releases',
          'Attente 12 s',
          'Téléchargement et import 5 min',
          'Total 5 min 12 s',
        ]);
    // Minuit est passé depuis : l'heure seule tromperait.
    expect(
        RequestTransferWords.arrival(arrived, now: DateTime(2026, 12, 1, 1))
            .first,
        'Arrivé hier à 20:10');
    // Un récap vide ne s'écrit pas « Total 0 s ».
    expect(RequestTransferWords.arrival(const RequestArrival()), isEmpty);
  });

  testWidgets(
      'une demande arrivée depuis peu garde son parcours et le temps mis, en tête des terminées',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const old = MyRequest(
      tmdbId: 1399,
      mediaType: RequestMediaType.movie,
      title: 'Ancien',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.available,
      requestedAt: null,
      progress: null,
    );
    final arrived = MyRequest(
      tmdbId: 603,
      mediaType: RequestMediaType.movie,
      title: 'Matrix',
      posterPath: null,
      seasons: const [],
      status: MyRequestStatus.available,
      requestedAt: null,
      progress: null,
      arrived: RequestArrival(
        importedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        recap: const RequestTransferRecap(
          waitSeconds: 12,
          downloadSeconds: 92,
          importSeconds: 14,
          transferSeconds: 106,
          totalSeconds: 118,
        ),
      ),
    );
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api([old, arrived]),
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();

    // Le parcours reste, ses quatre étapes franchies, avec le récap dessous.
    expect(find.byType(RequestStepper), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : Disponible'), findsOneWidget);
    expect(
        find.textContaining('Attente 12 s • Téléchargement 1 min 32 s • '
            'Import 14 s • Total 1 min 58 s'),
        findsOneWidget);
    // La demande arrivée depuis longtemps n'a que sa pastille.
    expect(find.text('DISPONIBLE'), findsOneWidget);
    // Ce qui vient d'arriver passe devant, même demandé avant.
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Matrix'), lessThan(top('Ancien')));
  });

  group('compteurs, familles et recherche', () {
    MyRequest request(String title, MyRequestStatus status) => MyRequest(
          tmdbId: title.hashCode,
          mediaType: RequestMediaType.movie,
          title: title,
          posterPath: null,
          seasons: const [],
          status: status,
          requestedAt: null,
          progress: null,
        );

    Future<void> pump(WidgetTester tester, List<MyRequest> requests) async {
      // Assez haut pour que la liste, construite à la demande, monte les
      // trois familles.
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: _Api(requests),
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'les demandes sont rangées par famille, celles en route d’abord',
        (tester) async {
      await pump(tester, [
        request('Arrivé', MyRequestStatus.available),
        request('En attente', MyRequestStatus.pending),
        request('En route', MyRequestStatus.processing),
      ]);

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('EN COURS'), lessThan(top('En route')));
      expect(top('En route'), lessThan(top('EN ATTENTE D’APPROBATION')));
      expect(top('EN ATTENTE D’APPROBATION'), lessThan(top('TERMINÉES')));
      expect(top('TERMINÉES'), lessThan(top('Arrivé')));
    });

    testWidgets('un compteur ne garde que sa famille, « Toutes » rend la liste',
        (tester) async {
      await pump(tester, [
        request('Arrivé', MyRequestStatus.available),
        request('Refusé', MyRequestStatus.declined),
        request('En route', MyRequestStatus.processing),
      ]);
      // Une famille vide n'a pas de compteur.
      expect(find.bySemanticsLabel('En attente : 0'), findsNothing);
      expect(find.bySemanticsLabel('Toutes : 3'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Refusées : 1'));
      await tester.pumpAndSettle();
      expect(find.text('Refusé'), findsOneWidget);
      expect(find.text('Arrivé'), findsNothing);
      expect(find.text('En route'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Toutes : 3'));
      await tester.pumpAndSettle();
      expect(find.text('Arrivé'), findsOneWidget);
      expect(find.text('En route'), findsOneWidget);
    });

    testWidgets('la recherche filtre par titre, et dit quand rien ne répond',
        (tester) async {
      await pump(tester, [
        request('Dune', MyRequestStatus.available),
        request('Matrix', MyRequestStatus.processing),
      ]);

      await tester.enterText(find.byType(TextField), 'dun');
      await tester.pumpAndSettle();
      expect(find.text('Dune'), findsOneWidget);
      expect(find.text('Matrix'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Aucune demande ne porte ce titre.'), findsOneWidget);
      // Les compteurs restent : ils comptent tout, pas la recherche.
      expect(find.bySemanticsLabel('Toutes : 2'), findsOneWidget);
    });

    testWidgets('les demandes terminées se replient au-delà de cinq',
        (tester) async {
      await pump(tester, [
        for (var i = 0; i < 8; i++)
          request('Film $i', MyRequestStatus.available),
      ]);
      expect(find.text('Film 4'), findsOneWidget);
      expect(find.text('Film 5'), findsNothing);

      await tester.tap(find.text('Afficher les 8'));
      await tester.pumpAndSettle();
      expect(find.text('Film 7'), findsOneWidget);
    });
  });

  testWidgets('sans demande, l’écran dit où elles apparaîtront',
      (tester) async {
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api(const []),
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aucune demande'), findsOneWidget);
  });

  testWidgets(
      'un compte sans homonyme n’est prévenu que si MediaHub ne lui rend pas '
      'ses demandes', (tester) async {
    Future<void> open({required bool byName}) async {
      await tester.pumpWidget(Provider<ApiClient>.value(
        key: ValueKey(byName),
        value: _Api(const [],
            access: RequestAccess(
              service: 'mediahub',
              linked: false,
              requestsByName: byName,
              canRequest: true,
              canReadAll: false,
              canModerate: false,
              canDelete: false,
            )),
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();
    }

    final notice = find.textContaining('ne se retrouvent pas ici');
    await open(byName: false);
    expect(notice, findsOneWidget);
    await open(byName: true);
    expect(notice, findsNothing);
    expect(find.text('Aucune demande'), findsOneWidget);
  });

  test('lit un lot de MediaHub : saisons, refus et raison d’attente', () {
    final request = MyRequest.fromJson({
      'requestIds': [41, 42],
      'tmdbId': 1399,
      'mediaType': 'tv',
      'title': 'Game of Thrones',
      'posterPath': null,
      'seasons': [1, 2],
      'status': 'partial',
      'seasonStatuses': [
        {'seasonNumber': 1, 'status': 'available'},
        {'seasonNumber': 2, 'status': 'declined'},
      ],
      'requestedAt': '2026-10-29T10:00:00.000Z',
      'updatedAt': '2026-10-29T11:30:00.000Z',
      'progress': null,
      'waiting': {
        'message': 'Pas encore sorti',
        'releaseDate': '2026-12-01T00:00:00Z',
      },
      'note': 'Doublon',
      'requester': 'lea',
    });
    expect(request.requestIds, [41, 42]);
    expect(request.seasonStatuses.last.status, MyRequestStatus.declined);
    expect(request.hasMixedSeasons, isTrue);
    expect(request.waitingMessage, 'Pas encore sorti');
    expect(request.releaseDate, DateTime.utc(2026, 12, 1));
    expect(request.note, 'Doublon');
    expect(request.requester, 'lea');
    // Une demande refusée se rouvre comme un titre qu'on peut redemander.
    expect(MyRequest.fromJson({'status': 'declined'}).toRequestItem().status,
        RequestMediaStatus.unknown);
  });

  testWidgets('une demande refusée dit pourquoi, une demande en attente aussi',
      (tester) async {
    const declined = MyRequest(
      tmdbId: 603,
      mediaType: RequestMediaType.movie,
      title: 'Matrix',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.declined,
      requestedAt: null,
      progress: null,
      note: 'Doublon',
    );
    const waiting = MyRequest(
      tmdbId: 604,
      mediaType: RequestMediaType.movie,
      title: 'Dune 3',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.approved,
      requestedAt: null,
      progress: null,
      waitingMessage: 'Pas encore sorti.',
    );
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api([declined, waiting]),
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Refusée : Doublon'), findsOneWidget);
    expect(find.text('Pas encore sorti.'), findsOneWidget);
    // Sans le droit de tout lire, pas de bascule vers les autres comptes.
    expect(find.text('Tous les comptes'), findsNothing);
  });

  // La taille de la carte, les plages et le « +N » : voir
  // my_request_card_seasons_test.dart.
  testWidgets(
      'une série aux saisons inégales dit où en sont ses saisons, avec le '
      'parcours des autres demandes', (tester) async {
    const lot = MyRequest(
      tmdbId: 1399,
      mediaType: RequestMediaType.tv,
      title: 'Game of Thrones',
      posterPath: null,
      seasons: [1, 2],
      status: MyRequestStatus.partial,
      requestedAt: null,
      progress: null,
      seasonStatuses: [
        MyRequestSeason(number: 1, status: MyRequestStatus.available),
        MyRequestSeason(number: 2, status: MyRequestStatus.approved),
      ],
    );
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: _Api([lot]),
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('S1 · DISPONIBLE').hitTestable(), findsOneWidget);
    expect(find.text('S2 · APPROUVÉE').hitTestable(), findsOneWidget);
    expect(find.byType(RequestStepper), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : En attente'), findsOneWidget);
  });

  testWidgets('qui modère voit les demandes de tous et approuve un lot entier',
      (tester) async {
    const pending = MyRequest(
      requestIds: [41, 42],
      tmdbId: 1399,
      mediaType: RequestMediaType.tv,
      title: 'Game of Thrones',
      posterPath: null,
      seasons: [1, 2],
      status: MyRequestStatus.pending,
      requestedAt: null,
      progress: null,
      requester: 'hugo',
    );
    final api = _Api(const [], all: const [pending], access: _moderator);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();
    // Ses propres demandes d'abord : la modération n'y apparaît pas.
    expect(find.text('Approuver'), findsNothing);

    await tester.tap(find.text('Tous les comptes'));
    await tester.pumpAndSettle();
    expect(find.text('Demandé par hugo'), findsOneWidget);

    await tester.tap(find.text('Approuver'));
    await tester.pumpAndSettle();
    expect(api.moderated.single.$1, [41, 42]);
    expect(api.moderated.single.$2, RequestModeration.approve);
    // Pas de suppression sans le droit delete de MediaHub.
    expect(find.text('Supprimer'), findsNothing);
  });

  testWidgets('refuser demande un motif, et l’envoie', (tester) async {
    const pending = MyRequest(
      requestIds: [40],
      tmdbId: 603,
      mediaType: RequestMediaType.movie,
      title: 'Matrix',
      posterPath: null,
      seasons: [],
      status: MyRequestStatus.pending,
      requestedAt: null,
      progress: null,
      requester: 'lea',
    );
    final api = _Api(const [], all: const [pending], access: _moderator);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: const MaterialApp(home: MyRequestsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tous les comptes'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Refuser'));
    await tester.pumpAndSettle();
    // Le champ du motif, pas la recherche de la page.
    await tester.enterText(
        find.descendant(
            of: find.byType(OnyxDialog), matching: find.byType(TextField)),
        'Doublon');
    await tester.tap(find.descendant(
        of: find.byType(OnyxDialog), matching: find.text('Refuser')));
    await tester.pumpAndSettle();
    expect(api.moderated.single.$2, RequestModeration.decline);
    expect(api.moderated.single.$3, 'Doublon');
  });

  group('chacun supprime ses propres demandes', () {
    const mine = MyRequest(
      requestIds: [40, 41],
      tmdbId: 1399,
      mediaType: RequestMediaType.tv,
      title: 'Game of Thrones',
      posterPath: null,
      seasons: [1, 2],
      status: MyRequestStatus.processing,
      requestedAt: null,
      progress: null,
    );

    testWidgets(
        'sans le droit de modérer, « Supprimer » retire le lot entier, '
        'après confirmation', (tester) async {
      final api = _Api(const [mine], withdraw: true);
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.withdrawn, isEmpty, reason: 'rien ne part sans confirmation');
      await tester.tap(find.descendant(
          of: find.byType(OnyxDialog), matching: find.text('Supprimer')));
      await tester.pumpAndSettle();

      expect(api.withdrawn.single, [40, 41]);
      // Ce n'est pas une décision de modération.
      expect(api.moderated, isEmpty);
      expect(NoticeBench.message, 'Demande supprimée.');
    });

    // Sur un bureau, la liste repartait de son début à chaque suppression :
    // le rechargement la remplaçait par l'attente, puis la reconstruisait.
    testWidgets('supprimer une demande garde la liste à sa place',
        (tester) async {
      final api = _Api([
        for (var i = 0; i < 30; i++)
          MyRequest(
            requestIds: [100 + i],
            tmdbId: 100 + i,
            mediaType: RequestMediaType.movie,
            title: 'Film $i',
            posterPath: null,
            seasons: const [],
            status: MyRequestStatus.processing,
            requestedAt: null,
            progress: null,
          ),
      ], withdraw: true);
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();

      // Le champ de recherche de la page a lui aussi son défilement.
      final list = find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(find.text('Film 20'), 300,
          scrollable: list);
      await tester.pumpAndSettle();
      final before = tester.state<ScrollableState>(list).position.pixels;
      expect(before, greaterThan(0));

      await tester.tap(find.descendant(
          of: find.ancestor(
              of: find.text('Film 20'), matching: find.byType(MyRequestCard)),
          matching: find.text('Supprimer')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byType(OnyxDialog), matching: find.text('Supprimer')));
      // Pas d'écran d'attente entre la décision et la liste relue.
      await tester.pump();
      expect(find.byType(LoadingView), findsNothing);
      await tester.pumpAndSettle();

      expect(api.withdrawn.single, [120]);
      expect(find.text('Film 20'), findsNothing);
      expect(tester.state<ScrollableState>(list).position.pixels, before);
    });

    testWidgets('un serveur qui ne sait pas retirer ne propose rien',
        (tester) async {
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: _Api(const [mine]),
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer'), findsNothing);
    });

    testWidgets('une demande sans ligne chez le compagnon (OnyxHub) non plus',
        (tester) async {
      const legacy = MyRequest(
        tmdbId: 603,
        mediaType: RequestMediaType.movie,
        title: 'Matrix',
        posterPath: null,
        seasons: [],
        status: MyRequestStatus.processing,
        requestedAt: null,
        progress: null,
      );
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: _Api(const [legacy], withdraw: true),
        child: const MaterialApp(home: MyRequestsScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer'), findsNothing);
    });
  });

  // L'onglet Demandes reste monté sous les autres : une demande partie d'une
  // fiche ouverte ailleurs doit s'y retrouver sans rouvrir la vue.
  testWidgets('une demande partie ailleurs dans l’app relit la liste',
      (tester) async {
    final api = _MutableApi();
    Widget host(int sent) => Provider<ApiClient>.value(
          value: api,
          child: MaterialApp(home: MyRequestsScreen(sent: sent)),
        );
    await tester.pumpWidget(host(0));
    await tester.pumpAndSettle();
    expect(find.text('Aucune demande'), findsOneWidget);

    api.requests = const [
      MyRequest(
        tmdbId: 603,
        mediaType: RequestMediaType.movie,
        title: 'Matrix',
        posterPath: null,
        seasons: [],
        status: MyRequestStatus.approved,
        requestedAt: null,
        progress: null,
      ),
    ];
    await tester.pumpWidget(host(1));
    await tester.pump();
    await tester.pump();

    expect(find.text('Matrix'), findsOneWidget);
    expect(find.text('Aucune demande'), findsNothing);
    // La liste suit une demande en route : on arrête sa minuterie.
    await tester.pumpWidget(const SizedBox());
  });
}

class _MutableApi extends ApiClient {
  List<MyRequest> requests = const [];

  @override
  Future<bool> supportsRequestWithdraw() async => false;

  @override
  Future<List<MyRequest>> getMyRequests() async => requests;

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;
}
