import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/widgets/global/cast_launch.dart';

/// Ce qui part sur le téléviseur d'une diffusion en cours quand on touche
/// « Lecture » sur une autre fiche.
Media _media(MediaType type, {int id = 8, String title = 'Titre'}) => Media(
      id: id,
      type: type,
      title: title,
      duration: 3000,
      createdAt: DateTime(2026),
    );

void main() {
  test('un film et un épisode se diffusent, une série ou une saison non', () {
    final film = castMediaOf(_media(MediaType.movie, title: 'Dune'))!;
    expect(film.id, 8);
    expect(film.title, 'Dune');
    expect(film.subtitle, isNull);
    expect(film.durationSeconds, 3000);

    expect(castMediaOf(_media(MediaType.show)), isNull);
    expect(castMediaOf(_media(MediaType.season)), isNull);
    expect(castMediaOf('autre chose'), isNull);
  });

  test('un épisode se dit par sa série, puis par son titre', () {
    final episode = castMediaOf(HomeMediaItem(
      media: _media(MediaType.episode, title: 'S01E02'),
      currentPositionSeconds: 60,
      duration: 2900,
      isFinished: false,
      showTitle: 'La Série',
      episodeTitle: 'Le Départ',
    ))!;
    expect(episode.title, 'La Série');
    expect(episode.subtitle, 'Le Départ');
    expect(episode.durationSeconds, 2900);
  });
}
