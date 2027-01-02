import 'package:onyx/models/server_activity.dart';

/// Un compte de démonstration pour les tests de « Mes stats » : douze titres,
/// quatre appareils, une lecture ou plus presque chaque jour.

const _day = Duration(days: 1);

String _date(DateTime d) => d.toIso8601String().substring(0, 10);

Map<String, Object?> _title(int id, String title,
        {bool movie = false,
        int year = 2020,
        List<int> genres = const [18],
        int seen = 0,
        int total = 0,
        int percent = 0}) =>
    {
      'id': id,
      'title': title,
      'movie': movie,
      'year': year,
      'genres': genres,
      'episodes_seen': seen,
      'episodes_total': total,
      'percent': percent,
    };

final List<Map<String, Object?>> sampleTitles = [
  _title(1, 'La Diplomate', genres: [18, 10752], seen: 18, total: 30),
  _title(2, 'You', year: 2018, genres: [18, 80, 9648], seen: 19, total: 50),
  _title(3, 'VisionQuest', genres: [18, 878, 14], seen: 7, total: 8),
  _title(4, 'Dune : Deuxième partie',
      movie: true, year: 2024, genres: [878, 12]),
  _title(5, 'Dune', movie: true, year: 2021, genres: [878, 12]),
  _title(6, 'Harry Potter et l’Ordre du Phénix',
      movie: true, year: 2007, genres: [12, 14], percent: 60),
  _title(7, 'Ninho : Le prix à payer', movie: true, genres: [99]),
  _title(8, 'L’Agence', genres: [], seen: 1, total: 1),
  _title(9, 'Greenland', movie: true, genres: [878, 53], percent: 27),
  _title(10, 'Bluey', year: 2018, genres: [16], total: 153),
  _title(11, 'The Bear', year: 2022, genres: [35, 18], seen: 9, total: 28),
  _title(12, 'Arcane', year: 2021, genres: [16, 28], seen: 18, total: 18),
];

/// (titre, jour depuis la fin, heure, minutes, appareil, épisode)
List<(int, int, int, int, int, int)> samplePlays(int days) {
  const pattern = [
    (0, 20, 50, 0),
    (1, 21, 48, 1),
    (2, 13, 24, 0),
    (0, 22, 47, 0),
    (1, 0, 45, 1),
    (3, 20, 140, 1),
    (2, 19, 31, 2),
    (4, 15, 95, 1),
    (5, 17, 80, 3),
    (1, 23, 46, 1),
    (0, 9, 44, 2),
    (6, 14, 70, 0),
    (10, 12, 33, 2),
    (7, 11, 28, 3),
    (8, 18, 30, 1),
    (9, 8, 7, 2),
    (11, 21, 40, 1),
  ];
  return [
    for (var i = 0; i < days * 2; i++)
      if (i ~/ 2 % 7 != 3)
        (
          pattern[i * 5 % 17].$1,
          i ~/ 2,
          pattern[i * 5 % 17].$2,
          pattern[i * 5 % 17].$3 + i % 11,
          pattern[i * 5 % 17].$4,
          i % 9,
        ),
  ];
}

/// La réponse de `GET /api/me/stats` pour [days] jours finissant le
/// 28 septembre 2026. Les séances remontent une période plus tôt, comme celles
/// du serveur.
Map<String, Object?> sampleStatsJson({
  int days = 30,
  bool allTime = false,
  bool withSessions = true,
}) {
  final last = DateTime.utc(2026, 9, 28);
  final plays = samplePlays(allTime ? days : days * 2);
  final period = plays.where((p) => p.$2 < days).toList();
  int seconds(Iterable<(int, int, int, int, int, int)> list) =>
      list.fold(0, (s, p) => s + p.$4 * 60);
  return {
    'days': days,
    'totals': {
      'plays': period.length,
      'watched_seconds': seconds(period),
      'active_users': 1,
      'movies': 5,
      'episodes': 31,
    },
    'daily': [
      for (var d = days - 1; d >= 0; d--)
        {
          'date': _date(last.subtract(_day * d)),
          'plays': period.where((p) => p.$2 == d).length,
          'watched_seconds': seconds(period.where((p) => p.$2 == d)),
        },
    ],
    'hour_of_day': List.filled(24, 0),
    'top_media': const [],
    'clients': const [],
    'play_methods': const [],
    'personal': {
      'all_time': allTime,
      'first_play': '2025-03-02',
      if (!allTime) 'previous': {'plays': 20, 'watched_seconds': 3600},
      'streak': {'current': 5, 'best': 12},
      'weekday_hour': const [],
      'shows_count': 7,
      'shows_finished': 2,
      'shows': const [],
      'unfinished_movies': const [],
      'decades': const [],
      'genres': const [],
      'devices': const [],
      'lifetime': {
        'plays': 400,
        'watched_seconds': 1483200,
        'most_rewatched': {'title': 'Dune', 'times': 4},
      },
      if (withSessions)
        'sessions': {
          'titles': sampleTitles,
          'devices': const [
            {'name': 'FTZ', 'client': 'Windows'},
            {'name': 'Salon', 'client': 'Apple TV'},
            {'name': 'iPhone', 'client': 'iOS'},
            {'name': '', 'client': 'Web'},
          ],
          'plays': [
            for (final p in plays.reversed)
              {
                'title': p.$1,
                'device': p.$5,
                'media': p.$1 * 100 + p.$6,
                'at': '${_date(last.subtract(_day * p.$2))}T'
                    '${'${p.$3}'.padLeft(2, '0')}:10:00',
                'watched_seconds': p.$4 * 60,
              },
          ],
        },
    },
  };
}

PlaybackStats sampleStats({int days = 30, bool allTime = false}) =>
    PlaybackStats.fromJson(sampleStatsJson(days: days, allTime: allTime));
