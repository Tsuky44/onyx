import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/widgets/request_season_list.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/watch_badge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// La fiche d'une demande dit où le compte en est de la série : le tour de la
/// bulle d'une saison se remplit de ce qu'il a vu, l'en-tête de la saison le
/// compte, et chaque épisode fini porte sa coche. C'est le serveur qui dit
/// « vu », d'après la bibliothèque.

class _Api extends ApiClient {
  @override
  Future<RequestAccess> getRequestAccess() async => RequestAccess.basic;

  @override
  Future<List<RequestEpisode>> getRequestSeasonEpisodes(
    int tmdbId,
    int seasonNumber,
  ) async =>
      const [
        RequestEpisode(
          id: 1,
          number: 1,
          name: 'La fin de l’aventure',
          overview: '',
          stillPath: '/e1.jpg',
          airDate: null,
          runtime: 0,
          rating: 0,
          watched: true,
        ),
        RequestEpisode(
          id: 2,
          number: 2,
          name: 'Magie ou pas, peu importe',
          overview: '',
          stillPath: null,
          airDate: null,
          runtime: 0,
          rating: 0,
          watched: true,
        ),
        RequestEpisode(
          id: 3,
          number: 3,
          name: 'Pas encore vu',
          overview: '',
          stillPath: null,
          airDate: null,
          runtime: 0,
          rating: 0,
        ),
      ];
}

const _show = RequestMediaItem(
  id: 1,
  mediaType: RequestMediaType.tv,
  title: 'Frieren',
  overview: '',
  posterPath: null,
  backdropPath: null,
  releaseDate: null,
  rating: 0,
  status: RequestMediaStatus.partial,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('le serveur dit ce qui est vu, saison par saison et épisode par épisode',
      () {
    final season = RequestSeason.fromJson({
      'number': 1,
      'name': 'Saison 1',
      'episodeCount': 38,
      'status': 'partial',
      'watchedEpisodes': 19,
    });
    expect(season.watchedEpisodes, 19);
    expect(season.watchedFraction, 0.5);
    // Un serveur d'avant ce champ : rien de vu, pas d'erreur.
    final older = RequestSeason.fromJson(
        {'number': 2, 'episodeCount': 0, 'status': 'unknown'});
    expect(older.watchedEpisodes, 0);
    expect(older.watchedFraction, 0);

    expect(RequestEpisode.fromJson({'number': 1, 'watched': true}).watched,
        isTrue);
    expect(RequestEpisode.fromJson({'number': 2}).watched, isFalse);
  });

  testWidgets(
      'la saison ouverte compte ses épisodes vus et coche chacun d’eux',
      (tester) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => MediaRequestsProvider(_Api()),
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RequestSeasonList(
              tmdbId: 1,
              showItem: _show,
              seasons: [
                RequestSeason(
                  number: 1,
                  name: 'Saison 1',
                  episodeCount: 38,
                  posterPath: null,
                  status: RequestMediaStatus.partial,
                  availableEpisodes: 28,
                  watchedEpisodes: 2,
                ),
                RequestSeason(
                  number: 2,
                  name: 'Saison 2',
                  episodeCount: 10,
                  posterPath: null,
                  status: RequestMediaStatus.unknown,
                ),
              ],
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();

    expect(find.text('2/38 épisodes vus'), findsOneWidget);
    // Avec une capture, la pastille « vu » des affiches ; sans, une coche
    // près du numéro. L'épisode pas encore vu n'a ni l'une ni l'autre.
    expect(find.byType(WatchBadge), findsOneWidget);
    expect(find.bySemanticsLabel('Vu'), findsNWidgets(2));

    // Une saison dont rien n'est vu ne dit rien.
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('épisodes vus'), findsNothing);
  });
}
