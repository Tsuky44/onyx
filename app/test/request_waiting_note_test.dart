import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_progress.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/widgets/my_request_card.dart';
import 'package:onyx/screens/requests/widgets/request_journey_track.dart';
import 'package:onyx/screens/requests/widgets/request_progress_panel.dart';
import 'package:onyx/screens/requests/widgets/request_stepper.dart';
import 'package:onyx/screens/requests/widgets/request_waiting_note.dart';
import 'package:onyx/screens/requests/widgets/requests_in_flight_strip.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/theme/app_colors.dart';
import 'package:onyx/theme/app_icons.dart';
import 'package:onyx/theme/app_type.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pourquoi rien ne se télécharge encore se lit d'un coup d'œil, et de la même
/// façon sur la carte de « Mes demandes », dans le bandeau de l'onglet et sur
/// la fiche.

const _reason = 'release non disponible au téléchargement';
const _shown = 'Release non disponible au téléchargement';

const _waiting = MyRequest(
  tmdbId: 604,
  mediaType: RequestMediaType.movie,
  title: 'Moulin',
  posterPath: null,
  seasons: [],
  status: MyRequestStatus.approved,
  requestedAt: null,
  progress: null,
  waitingMessage: _reason,
);

/// Les trois endroits où la raison s'affiche.
final List<(String, Widget Function())> _places = [
  (
    'la carte de « Mes demandes »',
    () => MyRequestCard(request: _waiting, onTap: () {}),
  ),
  (
    'le bandeau de l’onglet',
    () => RequestsInFlightStrip(
          requests: const [_waiting],
          onOpen: (_) {},
          onSeeAll: () {},
        ),
  ),
  (
    'la fiche',
    () => const RequestProgressPanel(
          tmdbId: 604,
          mediaType: RequestMediaType.movie,
          waitingMessage: _reason,
        ),
  ),
];

class _Api extends ApiClient {
  _Api(this.progress);

  final RequestProgress? progress;

  @override
  Future<RequestProgress?> getRequestProgress(
    int tmdbId,
    RequestMediaType mediaType,
  ) async =>
      progress;

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1200, 900),
  RequestProgress? progress,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Api(progress);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
    ],
    child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  ));
  // La première lecture du suivi part à l'ouverture : on la laisse revenir.
  await tester.pump();
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (math.max(first, second) + 0.05) / (math.min(first, second) + 0.05);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('la raison prend une majuscule, le reste ne change pas', () {
    expect(RequestWaitingNote.sentence(_reason), _shown);
    expect(RequestWaitingNote.sentence('épisode pas encore diffusé'),
        'Épisode pas encore diffusé');
    expect(RequestWaitingNote.sentence('release 4K HDR absente'),
        'Release 4K HDR absente');
    expect(RequestWaitingNote.sentence('Pas encore sorti.'),
        'Pas encore sorti.');
    expect(RequestWaitingNote.sentence(''), '');
  });

  test('la couleur de l’attente se lit sur le fond des cartes', () {
    // 4,5 est le seuil AA d'un texte courant : le gris de la fiche restait
    // dessous.
    for (final ground in [AppColors.surface, AppColors.background]) {
      expect(_contrast(AppColors.warning, ground), greaterThan(4.5));
    }
  });

  for (final (place, build) in _places) {
    testWidgets('$place : la raison est dans la couleur de l’attente',
        (tester) async {
      await _pump(tester, build());

      expect(find.byType(RequestWaitingNote), findsOneWidget);
      final text = tester.widget<Text>(find.text(_shown));
      expect(text.style?.color, AppColors.warning);
      expect(text.style?.fontSize, AppType.subhead);
      expect(text.style?.fontWeight, FontWeight.w600);
      // Pas la couleur seule : l'horloge de « En attente » la précède.
      expect(find.byIcon(AppIcons.schedule), findsOneWidget);
    });

    for (final (screen, size) in [
      ('grand écran', const Size(1200, 900)),
      ('téléphone étroit', const Size(360, 800)),
    ]) {
      testWidgets('$place, $screen : la raison part du premier point',
          (tester) async {
        await _pump(tester, build(), size: size);

        expect(tester.takeException(), isNull);
        // Seul le premier point est coché : « Demandé ».
        expect(
          tester.getCenter(find.byIcon(AppIcons.schedule)).dx,
          moreOrLessEquals(tester.getCenter(find.byIcon(AppIcons.check)).dx,
              epsilon: 0.5),
        );
      });
    }
  }

  testWidgets('le lecteur d’écran lit la raison, pas l’icône', (tester) async {
    await _pump(tester, const RequestWaitingNote(message: _reason));
    expect(tester.getSemantics(find.text(_shown)).label, _shown);
  });

  testWidgets(
      'sur plusieurs lignes et en texte agrandi, l’icône reste en face de la '
      'première', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(
      tester,
      const SizedBox(width: 160, child: RequestWaitingNote(message: _reason)),
    );

    expect(tester.takeException(), isNull);
    final icon = find.byIcon(AppIcons.schedule);
    final text = find.text(_shown);
    expect(tester.getSize(text).height,
        greaterThan(tester.getSize(icon).height * 1.5));
    expect(tester.getTopLeft(icon).dy, tester.getTopLeft(text).dy);
  });

  testWidgets('une raison vide ne laisse pas une icône seule', (tester) async {
    await _pump(tester, const RequestWaitingNote(message: ''));
    expect(find.byIcon(AppIcons.schedule), findsNothing);
  });

  testWidgets('des saisons inégales ont leur parcours : la raison s’aligne sur '
      'son premier point', (tester) async {
    const lot = MyRequest(
      tmdbId: 1399,
      mediaType: RequestMediaType.tv,
      title: 'Versailles',
      posterPath: null,
      seasons: [1, 2],
      status: MyRequestStatus.partial,
      requestedAt: null,
      progress: null,
      seasonStatuses: [
        MyRequestSeason(number: 1, status: MyRequestStatus.available),
        MyRequestSeason(number: 2, status: MyRequestStatus.approved),
      ],
      waitingMessage: _reason,
    );
    await _pump(tester, MyRequestCard(request: lot, onTap: () {}));

    final stepper =
        tester.widget<RequestStepper>(find.byType(RequestStepper));
    final note =
        tester.widget<RequestWaitingNote>(find.byType(RequestWaitingNote));
    expect(note.dotCenter,
        RequestJourneyTrack.firstDotCenter(labels: stepper.labels));
  });

  testWidgets('le motif d’un refus reste rouge, et n’est pas une attente',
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
      waitingMessage: _reason,
      note: 'Doublon',
    );
    await _pump(tester, MyRequestCard(request: declined, onTap: () {}));

    expect(find.byType(RequestWaitingNote), findsNothing);
    expect(tester.widget<Text>(find.text('Refusée : Doublon')).style?.color,
        AppColors.error);
  });

  testWidgets('l’échec d’un import garde sa note rouge', (tester) async {
    await _pump(
      tester,
      const RequestProgressPanel(
        tmdbId: 604,
        mediaType: RequestMediaType.movie,
        waitingMessage: _reason,
      ),
      progress: RequestProgress.fromJson({
        'transfers': [
          {
            'id': 812,
            'releaseName': 'Moulin.2026.1080p',
            'stage': 'import_failed',
            'step': 'import',
            'state': 'failed',
            'progress': 0,
            'message': 'the import failed',
          },
        ],
      }),
    );

    expect(find.byType(RequestWaitingNote), findsNothing);
    expect(tester.widget<Text>(find.text('the import failed')).style?.color,
        AppColors.error);
  });
}
