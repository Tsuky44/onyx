import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_progress.dart';
import 'package:onyx/models/request_transfer.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/requests/request_detail_screen.dart';
import 'package:onyx/screens/requests/widgets/request_journey_track.dart';
import 'package:onyx/screens/requests/widgets/request_progress_panel.dart';
import 'package:onyx/screens/requests/widgets/request_status_badge.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/empty_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La fiche d'une demande suit sa demande sur place (Porco Rosso, vu le
/// 2026-12-08) : « Demander » la vidait et la reconstruisait, d'où une
/// saccade ; un MediaHub lent la disait « inconnue », ce qui retirait la
/// carte de suivi ; un sondage raté effaçait la carte d'une release en route.

RequestMediaDetails _movie(
  RequestMediaStatus status, {
  bool companionUnreachable = false,
}) =>
    RequestMediaDetails(
      id: 11621,
      mediaType: RequestMediaType.movie,
      title: 'Porco Rosso',
      overview: 'Un pilote de légende.',
      posterPath: null,
      backdropPath: null,
      releaseDate: '1992-07-18',
      rating: 7.8,
      status: status,
      runtime: 93,
      genres: const ['Animation'],
      seasons: const [],
      companionUnreachable: companionUnreachable,
    );

RequestTransfer _transfer(int id) => RequestTransfer.fromJson({
      'id': id,
      'releaseName': 'Porco.Rosso.1992.1080p',
      'stage': 'downloading',
      'step': 'download',
      'state': 'active',
      'progress': 40,
    });

class _Api extends ApiClient {
  /// Les fiches rendues, une par lecture ; la dernière se répète.
  final details = <RequestMediaDetails>[];

  /// Les suivis rendus, un par sondage ; null lève une panne passagère. Le
  /// dernier se répète.
  final progress = <RequestProgress? Function()>[];

  int detailReads = 0;
  int progressReads = 0;
  int requests = 0;

  @override
  Future<RequestMediaDetails> getRequestMediaDetails(
      int id, RequestMediaType type) async {
    final index = detailReads++;
    return details[index < details.length ? index : details.length - 1];
  }

  @override
  Future<void> requestMedia(RequestMediaItem media,
      {List<int>? seasons}) async {
    requests++;
  }

  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;

  @override
  Future<List<MyRequest>> getMyRequests() async => const [];

  @override
  Future<RequestProgress?> getRequestProgress(
      int tmdbId, RequestMediaType type) async {
    if (progress.isEmpty) return null;
    final index = progressReads++;
    return progress[index < progress.length ? index : progress.length - 1]();
  }
}

RequestProgress? _failing() => throw DioException(
      requestOptions: RequestOptions(path: '/api/requests/progress'),
      type: DioExceptionType.receiveTimeout,
    );

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
      ChangeNotifierProvider(create: (_) => WatchListsProvider(api)),
    ],
    child: MaterialApp(
      home: RequestDetailScreen(item: _movie(RequestMediaStatus.unknown)),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

RequestMediaStatus? _badge(WidgetTester tester) {
  final badges =
      tester.widgetList<RequestAvailabilityBadge>(
          find.byType(RequestAvailabilityBadge));
  return badges.isEmpty ? null : badges.first.status;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('demander relit la fiche sur place, sans repasser par l’attente',
      (tester) async {
    final api = _Api()
      ..details.addAll([
        _movie(RequestMediaStatus.unknown),
        _movie(RequestMediaStatus.processing),
      ]);
    await _pump(tester, api);
    expect(find.byType(RequestProgressPanel), findsNothing);

    await tester.tap(find.text('Demander'));
    // Chaque image jusqu'à la réponse : jamais l'écran d'attente.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(LoadingView), findsNothing);
    }

    expect(api.requests, 1);
    expect(api.detailReads, 2);
    expect(_badge(tester), RequestMediaStatus.processing);
    expect(find.byType(RequestProgressPanel), findsOneWidget);
  });

  testWidgets(
      'un MediaHub muet après une demande garde la carte de suivi à l’écran',
      (tester) async {
    final api = _Api()
      ..details.addAll([
        _movie(RequestMediaStatus.unknown),
        _movie(RequestMediaStatus.unknown, companionUnreachable: true),
      ]);
    await _pump(tester, api);

    await tester.tap(find.text('Demander'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(api.detailReads, 2);
    expect(find.byType(RequestProgressPanel), findsOneWidget);
  });

  testWidgets('un MediaHub muet ne fait pas perdre son statut à la fiche',
      (tester) async {
    final api = _Api()
      ..details.addAll([
        _movie(RequestMediaStatus.processing),
        _movie(RequestMediaStatus.unknown, companionUnreachable: true),
      ])
      ..progress.addAll([
        () => RequestProgress(transfers: [_transfer(1)]),
        // Une autre release : le suivi demande à la fiche de se relire.
        () => RequestProgress(transfers: [_transfer(2)]),
      ]);
    await _pump(tester, api);
    expect(_badge(tester), RequestMediaStatus.processing);

    // Le pas du sondage tant qu'une release est en route.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await tester.pump();

    expect(api.detailReads, 2, reason: 'la fiche a été relue');
    expect(_badge(tester), RequestMediaStatus.processing);
    expect(find.byType(RequestJourneyTrack), findsOneWidget);
  });

  testWidgets('un sondage raté garde la carte de la release en route',
      (tester) async {
    final api = _Api()
      ..details.add(_movie(RequestMediaStatus.processing))
      ..progress.addAll([
        () => RequestProgress(transfers: [_transfer(1)]),
        _failing,
      ]);
    await _pump(tester, api);
    expect(find.byType(RequestJourneyTrack), findsOneWidget);

    const pace = Duration(seconds: 3);
    await tester.pump(pace);
    await tester.pump();
    expect(api.progressReads, 2);
    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.text('Porco.Rosso.1992.1080p'), findsOneWidget);

    // Le sondage continue après la panne.
    await tester.pump(pace);
    await tester.pump();
    expect(api.progressReads, 3);
  });
}
