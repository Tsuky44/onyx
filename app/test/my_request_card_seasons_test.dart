import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_transfer.dart';
import 'package:onyx/screens/requests/request_stage.dart';
import 'package:onyx/screens/requests/widgets/my_request_card.dart';
import 'package:onyx/screens/requests/widgets/request_season_pills.dart';
import 'package:onyx/screens/requests/widgets/request_stepper.dart';
import 'package:onyx/widgets/global/app_network_image.dart';

/// Une série aux saisons inégales a la même carte que les autres demandes : la
/// même hauteur, la même affiche, une ligne de pastilles et le parcours à
/// quatre étapes. One Piece en avait vingt-trois sur six lignes, une affiche
/// recadrée et une barre « 0 % » nue.

const _partial = MyRequestStatus.partial;
const _processing = MyRequestStatus.processing;
const _approved = MyRequestStatus.approved;
const _pending = MyRequestStatus.pending;
const _available = MyRequestStatus.available;
const _declined = MyRequestStatus.declined;

MyRequest _lot(
  Map<int, MyRequestStatus> seasons, {
  required MyRequestStatus status,
  double? progress,
  RequestTransferSummary? transfer,
}) =>
    MyRequest(
      tmdbId: 37854,
      mediaType: RequestMediaType.tv,
      title: 'One Piece',
      posterPath: null,
      seasons: seasons.keys.toList(),
      status: status,
      requestedAt: DateTime(2026, 11, 29),
      progress: progress,
      transfer: transfer,
      requester: 'Tom',
      seasonStatuses: [
        for (final entry in seasons.entries)
          MyRequestSeason(number: entry.key, status: entry.value),
      ],
    );

/// Le lot de la capture : une saison partielle, une « en cours » sans rien en
/// route, vingt et une approuvées, et une progression à zéro.
MyRequest _onePiece({RequestTransferSummary? transfer, double progress = 0}) =>
    _lot(
      {
        1: _partial,
        2: _processing,
        for (var n = 3; n <= 23; n++) n: _approved,
      },
      status: _partial,
      progress: progress,
      transfer: transfer,
    );

final _film = MyRequest(
  tmdbId: 603,
  mediaType: RequestMediaType.movie,
  title: 'Moulin',
  posterPath: null,
  seasons: const [],
  status: _approved,
  requestedAt: DateTime(2026, 11, 28),
  progress: null,
  waitingMessage: 'release non disponible au téléchargement',
  requester: 'Vico',
);

final _sameSeasons = _lot(
  {for (var n = 1; n <= 8; n++) n: _approved},
  status: _approved,
);

/// Monte les cartes dans une page de [width] : chaque carte a [width] - 32.
Future<void> _pump(
  WidgetTester tester,
  List<MyRequest> requests, {
  required double width,
  double textScale = 1,
  MyRequestActions actions = const MyRequestActions(),
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final request in requests)
            MyRequestCard(
              request: request,
              onTap: () {},
              showRequester: true,
              actions: actions,
            ),
        ],
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Une pastille que la ligne montre : celles qu'elle cache sont dans l'arbre,
/// mais ni peintes ni touchables.
Finder _shown(String text) => find.text(text).hitTestable();

void main() {
  for (final width in [1432.0, 2560.0]) {
    testWidgets(
        'à ${width.toInt()} px, vingt-trois saisons inégales font une carte '
        'de la taille des autres', (tester) async {
      await _pump(tester, [_onePiece(), _film, _sameSeasons], width: width);
      final cards = find.byType(MyRequestCard);
      final height = tester.getSize(cards.at(1)).height;
      expect(tester.getSize(cards.at(0)).height, height);
      // La police des tests n'arrondit pas ses lignes comme celle de l'app :
      // une puce de saisons peut y dépasser l'affiche d'un demi-pixel.
      expect(tester.getSize(cards.at(2)).height, closeTo(height, 1));
      // L'affiche garde son format : elle n'est plus étirée ni recadrée.
      final poster = tester.getSize(find.byType(AppNetworkImage).first);
      expect(poster.width, 96);
      expect(poster.height, closeTo(144, 0.01));
    });
  }

  testWidgets('les boutons de décision ne changent rien à la hauteur',
      (tester) async {
    await _pump(
      tester,
      [_onePiece(), _film],
      width: 1832,
      actions: MyRequestActions(onDelete: () {}),
    );
    final cards = find.byType(MyRequestCard);
    expect(tester.getSize(cards.at(0)).height,
        tester.getSize(cards.at(1)).height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('les saisons se regroupent par état, en plages', (tester) async {
    await _pump(tester, [_onePiece()], width: 1832);
    expect(_shown('S1 · PARTIELLE'), findsOneWidget);
    expect(_shown('S2 · EN COURS'), findsOneWidget);
    expect(_shown('S3 À S23 · APPROUVÉES'), findsOneWidget);
    expect(_shown('+21'), findsNothing);
    expect(_shown('+22'), findsNothing);
  });

  testWidgets('quand la ligne est pleine, « +N » compte les saisons cachées',
      (tester) async {
    await _pump(tester, [_onePiece()], width: 1432);
    expect(_shown('S1 · PARTIELLE'), findsOneWidget);
    expect(_shown('S2 · EN COURS'), findsOneWidget);
    expect(_shown('S3 À S23 · APPROUVÉES'), findsNothing);
    expect(_shown('+21'), findsOneWidget);

    // Moins de place : une pastille de moins, une saison de plus au compte.
    await _pump(tester, [_onePiece()], width: 1132);
    expect(_shown('S1 · PARTIELLE'), findsOneWidget);
    expect(_shown('S2 · EN COURS'), findsNothing);
    expect(_shown('+21'), findsNothing);
    expect(_shown('+22'), findsOneWidget);
  });

  testWidgets('ce que la ligne cache se lit dans l’infobulle et à l’oreille',
      (tester) async {
    await _pump(tester, [_onePiece()], width: 1132);
    expect(
        find.bySemanticsLabel('Saison 1 : Partielle, Saison 2 : En cours, '
            'Saisons 3 à 23 : Approuvées'),
        findsOneWidget);
    final tooltip = tester.widget<Tooltip>(find.descendant(
        of: find.byType(RequestSeasonPills), matching: find.byType(Tooltip)));
    expect(
        tooltip.message,
        'Saison 1 : Partielle\nSaison 2 : En cours\n'
        'Saisons 3 à 23 : Approuvées');
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
        'à 320 px (texte × $textScale), les pastilles restent sur une ligne '
        'sans déborder', (tester) async {
      await _pump(tester, [_onePiece()], width: 320, textScale: textScale);
      expect(tester.takeException(), isNull);
      expect(_shown('+22'), findsOneWidget);
      // L'affiche de 76, les marges et le chevron laissent 150 px sur 288.
      final line = tester.getSize(find.byType(RequestSeasonPills));
      expect(line.width, lessThanOrEqualTo(150));
      final pill = tester.getSize(find.ancestor(
          of: find.text('+22'), matching: find.byType(ClipRRect)));
      expect(line.height, pill.height, reason: 'une seule ligne');
    });
  }

  testWidgets(
      'un lot partiel dont rien ne se télécharge attend, sans barre « 0 % »',
      (tester) async {
    await _pump(tester, [_onePiece()], width: 1432);
    expect(find.byType(RequestStepper), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : En attente'), findsOneWidget);
    expect(find.text('Une partie est là, le reste attend'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('0 %'), findsNothing);
  });

  testWidgets('une release en route : le parcours d’un lot inégal la suit',
      (tester) async {
    await _pump(
      tester,
      [
        _onePiece(
          progress: 40,
          transfer: const RequestTransferSummary(
            step: RequestTransferStep.downloading,
            state: RequestTransferState.active,
            progress: 40,
          ),
        ),
      ],
      width: 1432,
    );
    expect(find.bySemanticsLabel('Étape : Téléchargement'), findsOneWidget);
    expect(find.text('40 %'), findsOneWidget);
    expect(find.text('Une partie est là, le reste attend'), findsNothing);
  });

  testWidgets('des saisons toutes au même point se disent en une plage',
      (tester) async {
    await _pump(tester, [_sameSeasons], width: 1432);
    expect(find.text('Saisons 1 à 8'), findsOneWidget);
    expect(find.byType(RequestSeasonPills), findsNothing);
  });

  group('le parcours d’un lot inégal', () {
    List<RequestStepState> states(MyRequest request) =>
        [for (final step in RequestTimeline.stepsOf(request)) step.state];
    const done = RequestStepState.done;
    const todo = RequestStepState.todo;

    test('partiel sans rien en route : la suite est attendue, pas en cours',
        () {
      final request = _onePiece();
      expect(states(request), [done, RequestStepState.awaited, todo, todo]);
      expect(RequestTimeline.stepProgress(request), isNull);
      expect(RequestTimeline.stepPercent(request), isNull);
      expect(RequestTimeline.shortLabel(request), 'Partielle');
      expect(RequestTimeline.sentence(request),
          'Une partie est là, le reste attend');
    });

    test('un avancement chiffré sans étape dit un téléchargement', () {
      final request = _onePiece(progress: 42);
      expect(states(request), [done, RequestStepState.active, todo, todo]);
      expect(RequestTimeline.stepPercent(request), 42);
      expect(RequestTimeline.sentence(request), 'Téléchargement en cours');
    });

    test('il passe, dans le bandeau, après ce qui se télécharge', () {
      final moving = _lot({1: _processing}, status: _processing, progress: 5);
      expect(RequestTimeline.fraction(_onePiece()),
          lessThan(RequestTimeline.fraction(moving)));
    });

    test('une saison qui attend une décision ne cache pas celle qui arrive',
        () {
      const transfer = RequestTransferSummary(
        step: RequestTransferStep.importing,
        state: RequestTransferState.active,
        progress: 30,
      );
      final mixed = _lot({1: _processing, 2: _pending},
          status: _pending, transfer: transfer);
      expect(states(mixed), [done, done, RequestStepState.active, todo]);
      // Une demande dont rien n'est décidé reste à sa première étape : ce qui
      // est en route est la demande d'un autre compte.
      final undecided =
          _lot({1: _pending}, status: _pending, transfer: transfer);
      expect(
          states(undecided), [RequestStepState.waiting, todo, todo, todo]);
    });

    test('quand le reste a été refusé, plus rien n’est attendu', () {
      final request = _lot({1: _available, 2: _declined}, status: _partial);
      expect(states(request), [done, done, done, done]);
      expect(
          RequestTimeline.sentence(request), 'Une partie est déjà disponible');
    });

    test('une demande en téléchargement garde son zéro', () {
      const request = MyRequest(
        tmdbId: 603,
        mediaType: RequestMediaType.movie,
        title: 'Matrix',
        posterPath: null,
        seasons: [],
        status: _processing,
        requestedAt: null,
        progress: 0,
      );
      expect(RequestTimeline.stepPercent(request), 0);
      expect(states(request), [done, RequestStepState.active, todo, todo]);
    });
  });
}
