import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/library/saga_journey.dart';

import 'support/search_catalog_fakes.dart';

/// Le parcours d'une saga (ADR 2026-12-30-fytroz-le-parcours-d-une-saga) : ce
/// que dit chaque étape, et le film que lance la page.
CatalogItem _part(int rank, {bool owned = true}) => CatalogItem(
      tmdbId: 9000 + rank,
      title: 'Volet $rank',
      localId: owned ? rank : null,
      mediaType: MediaType.movie,
    );

SagaJourney _journey(
  List<CatalogItem> parts,
  List<HomeMediaItem> movies, {
  List<HomeMediaItem> row = const [],
}) =>
    SagaJourney.of(
      parts: parts,
      library: SagaLibrary(movies: movies, shows: const [], titles: parts),
      continueWatching: row,
    );

List<SagaStepState> _states(SagaJourney journey) =>
    [for (final step in journey.steps) step.state];

void main() {
  final parts = [_part(1), _part(2), _part(3), _part(4, owned: false)];

  test('chaque film dit s’il est vu, en cours, à suivre ou absent', () {
    final journey = _journey(parts, [
      libraryMovie(1, 'Volet 1', finished: true),
      libraryMovie(2, 'Volet 2', watchedSeconds: 3000),
      libraryMovie(3, 'Volet 3'),
    ]);
    expect(_states(journey), [
      SagaStepState.watched,
      SagaStepState.inProgress,
      SagaStepState.toWatch,
      SagaStepState.missing,
    ]);
    expect(journey.steps[1].progress, 0.5);
    expect(journey.watchedCount, 1);
    expect(journey.resume?.media.id, 2);
  });

  test('sans film commencé, la suite du dernier vu est à suivre', () {
    final journey = _journey(parts, [
      libraryMovie(1, 'Volet 1', finished: true),
      libraryMovie(2, 'Volet 2'),
      libraryMovie(3, 'Volet 3'),
    ]);
    expect(journey.steps[1].state, SagaStepState.next);
    expect(journey.resume?.media.id, 2);
  });

  test('une saga jamais commencée ne met aucun film en avant', () {
    final journey = _journey(parts, [
      libraryMovie(1, 'Volet 1'),
      libraryMovie(2, 'Volet 2'),
      libraryMovie(3, 'Volet 3'),
    ]);
    expect(journey.steps.any((step) => step.isCurrent), isFalse);
    expect(journey.resume?.media.id, 1);
  });

  test('« Reprendre » du serveur décide du film à lancer', () {
    final third = libraryMovie(3, 'Volet 3', watchedSeconds: 3000);
    final journey = _journey(
      parts,
      [
        libraryMovie(1, 'Volet 1', finished: true),
        libraryMovie(2, 'Volet 2', watchedSeconds: 600),
        third,
      ],
      row: [third],
    );
    expect(journey.resume?.media.id, 3);
  });

  test('tout vu : rien à lancer', () {
    final journey = _journey(parts, [
      for (var i = 1; i <= 3; i++) libraryMovie(i, 'Volet $i', finished: true),
    ]);
    expect(journey.watchedCount, 3);
    expect(journey.resume, isNull);
  });

  test('un film en deux copies est vu dès que l’une l’est', () {
    // La saga nomme la copie 1, la bibliothèque présente la copie 41.
    final movie = HomeMediaItem(
      media: Media(
        id: 41,
        type: MediaType.movie,
        title: 'Volet 1',
        duration: 6000,
        tmdbId: 9001,
        createdAt: DateTime(2026),
        versions: [
          MediaVersion(item: libraryMovie(41, 'Volet 1'), label: '4K'),
          MediaVersion(
              item: libraryMovie(1, 'Volet 1', finished: true), label: 'HD'),
        ],
      ),
      currentPositionSeconds: 0,
      duration: 6000,
      isFinished: false,
    );
    expect(_states(_journey([_part(1)], [movie])), [SagaStepState.watched]);
  });

  test('avant la bibliothèque, la page n’affirme rien', () {
    final journey = _journey(parts, const []);
    expect(journey.steps.first.state, SagaStepState.unknown);
    expect(journey.hasProgress, isFalse);
    expect(journey.resume, isNull);
  });
}
