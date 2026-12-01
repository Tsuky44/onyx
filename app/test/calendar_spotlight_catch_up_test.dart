import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/calendar.dart';
import 'package:onyx/models/episode_navigation.dart';
import 'package:onyx/models/media.dart';
import 'package:onyx/screens/calendar/widgets/calendar_program_strip.dart';
import 'package:onyx/screens/calendar/widgets/calendar_spotlight_actions.dart';

CalendarEntry _upcoming({int season = 2, int episode = 8, String? type}) {
  return CalendarEntry(
    id: 'e',
    showId: 'show:1',
    title: 'CIA',
    kind: CalendarEntryKind.show,
    date: DateTime(2026, 11, 30),
    subtitle: 'S$season · É$episode',
    episodeType: type,
    source: CalendarSource.watching,
    hue: 210,
    mediaId: 42,
    seasonNumber: season,
    episodeNumber: episode,
  );
}

ShowResumeResponse _resumeAt(int season, int episode, {int position = 0}) {
  return ShowResumeResponse(
    hasEpisode: true,
    episode: HomeMediaItem(
      media: Media(
        id: 100 + episode,
        type: MediaType.episode,
        title: 'Épisode $episode',
        duration: 2400,
        seasonNumber: season,
        episodeNumber: episode,
        createdAt: DateTime(2026),
      ),
      currentPositionSeconds: position,
      duration: 2400,
      isFinished: false,
    ),
  );
}

void main() {
  group('bandeau « Prochaine sortie »', () {
    test('saison 1 pas finie : propose l’épisode à voir, pas de revoir', () {
      final action = spotlightCatchUpFor(_upcoming(), _resumeAt(1, 4));
      expect(action, isA<SpotlightResume>());
      final resume = action! as SpotlightResume;
      expect(resume.seasonNumber, 1);
      expect(resume.episodeNumber, 4);
      expect(resume.started, isFalse);
    });

    test('épisode entamé : « Reprendre »', () {
      final action = spotlightCatchUpFor(
        _upcoming(),
        _resumeAt(2, 7, position: 600),
      );
      expect((action! as SpotlightResume).started, isTrue);
    });

    test('tout vu avant une nouvelle saison : revoir la précédente', () {
      final action = spotlightCatchUpFor(
        _upcoming(season: 3, episode: 1, type: 'premiere'),
        ShowResumeResponse(hasEpisode: false),
      );
      expect(action, isA<SpotlightRewatch>());
      expect((action! as SpotlightRewatch).seasonNumber, 2);
    });

    test('tout vu en pleine saison : ni reprise ni revoir', () {
      expect(
        spotlightCatchUpFor(_upcoming(), ShowResumeResponse(hasEpisode: false)),
        isNull,
      );
    });

    test('sans réponse du serveur : aucun bouton qui pourrait mentir', () {
      expect(spotlightCatchUpFor(_upcoming(), null), isNull);
    });
  });

  test('la frise avance par pages de 14 jours depuis aujourd’hui', () {
    final today = DateTime(2026, 11, 30);
    expect(programStripPageStart(today, today), today);
    expect(programStripPageStart(DateTime(2026, 12, 13), today), today);
    expect(
      programStripPageStart(DateTime(2026, 12, 14), today),
      DateTime(2026, 12, 14),
    );
    expect(
      programStripPageStart(DateTime(2027, 1, 20), today),
      DateTime(2027, 1, 11),
    );
  });
}
