import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/my_stats/stats_deck.dart';
import 'package:onyx/screens/settings/my_stats/stats_geometry.dart';
import 'package:onyx/screens/settings/my_stats/stats_highlights.dart';
import 'package:onyx/screens/settings/my_stats/stats_tally.dart';
import 'package:onyx/screens/settings/widgets/my_stats/my_stats_insights.dart';

import 'my_stats_samples.dart';

/// Le moteur de « Mes stats » : filtres croisés, couleurs, records. Sans écran.

/// Une semaine, du lundi 21 au dimanche 27 septembre 2026, et une lecture de la
/// semaine d'avant. Titres : 0 série, 1 film, 2 série.
StatsDeck _week() {
  Map<String, Object?> play(int title, String at, int seconds,
          {int media = 1, int device = 0}) =>
      {
        'title': title,
        'device': device,
        'media': media,
        'at': at,
        'watched_seconds': seconds,
      };
  final stats = PlaybackStats.fromJson({
    'days': 7,
    'daily': [
      for (var d = 21; d <= 27; d++)
        {'date': '2026-09-$d', 'plays': 0, 'watched_seconds': 0},
    ],
    'personal': {
      'sessions': {
        'titles': [
          {
            'id': 4,
            'title': 'Severance',
            'genres': [18, 878],
            'year': 2022,
            'episodes_seen': 7,
            'episodes_total': 8,
          },
          {
            'id': 9,
            'title': 'Dune',
            'movie': true,
            'genres': [878],
            'year': 2021,
          },
          {'title': 'Un titre effacé', 'year': 1994},
        ],
        'devices': [
          {'name': 'Salon', 'client': 'Android TV'},
          {'name': 'PC', 'client': 'Windows'},
        ],
        'plays': [
          play(0, '2026-09-15T21:00:00', 1000),
          play(0, '2026-09-21T21:10:00', 3000, media: 1),
          play(0, '2026-09-21T22:05:00', 3000, media: 2),
          play(1, '2026-09-23T14:00:00', 9000, device: 1),
          play(2, '2026-09-27T01:30:00', 600),
        ],
      },
    },
  });
  return StatsDeck.from(stats, stats.personal!.sessions!);
}

StatsTally _tally(StatsDeck deck,
        {StatsFilter pins = StatsFilter.none,
        StatsFilter? light,
        StatsMetric metric = StatsMetric.time,
        int? until}) =>
    StatsTally.of(deck, metric: metric, pins: pins, light: light, until: until);

void main() {
  group('les filtres', () {
    final monday = StatsFilter({
      StatsAxis.day: [0],
    });

    test('deux valeurs d’un axe s’ajoutent, deux axes se cumulent', () {
      final deck = _week();
      final both = StatsFilter.none
          .toggle(StatsAxis.title, {0}).toggle(StatsAxis.title, {1});
      expect(_tally(deck, pins: both).total, 15000);
      expect(_tally(deck, pins: both.pin(monday)).total, 6000);
      expect(both.toggle(StatsAxis.title, {0})[StatsAxis.title], {1});
      expect(both.toggle(StatsAxis.title, {0, 1}).isEmpty, isTrue);
    });

    test('le même choix exact le retire, un autre le remplace', () {
      final tuesday = StatsFilter({
        StatsAxis.day: [1],
      });
      expect(StatsFilter.none.pin(monday).pin(monday), StatsFilter.none);
      expect(StatsFilter.none.pin(monday).pin(tuesday), tuesday);
    });

    test('un graphique garde ses autres valeurs quand il filtre la page', () {
      final tally = _tally(_week(), pins: monday);
      expect(tally.bins.base[2], 9000, reason: 'mercredi reste visible');
      expect(tally.bins.lit[2], 0, reason: 'mais éteint');
      expect(tally.total, 6000);
      expect(tally.slots.base, [0, 6000, 0],
          reason: 'Dune, le plus regardé, n’a rien ce jour-là');
      expect(tally.hours.total, 6000);
    });
  });

  group('les chiffres', () {
    test('la période d’avant ne compte que dans la comparaison', () {
      final tally = _tally(_week());
      expect(tally.total, 15600);
      expect(tally.previous, 1000);
      expect(
          _tally(_week(),
              pins: StatsFilter({
                StatsAxis.title: [1],
              })).previous,
          0);
      expect(tally.plays, 4);
      expect(tally.movies, hasLength(1));
      expect(tally.episodes, hasLength(3));
      expect(tally.genres[878]!.base, 15000);
      expect(tally.decades.keys, unorderedEquals([2020, 1990]));
    });

    test('compter des lectures ne change pas l’ordre des titres', () {
      final deck = _week();
      expect(deck.ranked, [1, 0, 2]);
      expect(_tally(deck, metric: StatsMetric.plays).slots.base, [1, 2, 1]);
    });

    test('chaque barre se découpe en titres, sans rien perdre', () {
      final deck =
          StatsDeck.from(sampleStats(), sampleStats().personal!.sessions!);
      final tally = _tally(deck);
      for (var bin = 0; bin < deck.bins.length; bin++) {
        final slots = tally.binSlots
            .skip(bin * deck.slotCount)
            .take(deck.slotCount)
            .fold<int>(0, (s, v) => s + v);
        expect(slots, tally.bins.base[bin]);
      }
      expect(tally.total, sampleStats().watchedSeconds);
      expect(tally.total, tally.hours.total);
      expect(tally.total, tally.week.total);
      expect(tally.total, tally.slots.total);
    });

    test('le survol éclaire une part, sans changer les totaux', () {
      final tally = _tally(_week(),
          light: StatsFilter({
            StatsAxis.title: [1],
          }));
      expect(tally.total, 15600);
      expect(tally.bins.lit, [0, 0, 9000, 0, 0, 0, 0]);
      expect(tally.bins.base[0], 6000);
    });

    test('« Rejouer » s’arrête au jour joué et garde l’échelle', () {
      final tally = _tally(_week(), until: 1);
      expect(tally.total, 6000);
      expect(tally.bins.base[2], 0);
      expect(tally.fullBins[2], 9000);
    });

    test('l’infobulle donne la part parmi les autres valeurs', () {
      final facts = StatsFacts.of(
        _week(),
        StatsFilter({
          StatsAxis.day: [0],
        }),
        metric: StatsMetric.time,
        pins: StatsFilter({
          StatsAxis.day: [2],
        }),
        own: const [StatsAxis.day],
      );
      expect(facts.seconds, 6000);
      expect(facts.total, 15600);
      expect(facts.topTitle, 0);
    });
  });

  group('les barres', () {
    StatsDeck deck(int days) {
      final stats = sampleStats(days: days, allTime: true);
      return StatsDeck.from(stats, stats.personal!.sessions!);
    }

    test('par jour, puis par semaine, puis par mois', () {
      expect(deck(30).bins, hasLength(30));
      final weeks = deck(365);
      expect(weeks.step, StatsStep.week);
      expect(weeks.bins, hasLength(53));
      expect(weeks.bins.last, (first: 358, last: 364));
      expect(weeks.bins.first, (first: 0, last: 0));
      final months = deck(800);
      expect(months.step, StatsStep.month);
      // Du 21 juillet 2024 au 28 septembre 2026.
      expect(months.bins, hasLength(27));
      expect(months.dateOf(months.bins[1].first), DateTime(2024, 8, 1));
      expect(months.bins.last.last, 799);
    });

    test('au-delà de dix titres, les suivants se partagent une case', () {
      final d = deck(30);
      expect(d.ranked, hasLength(12));
      expect(d.slotCount, 11);
      expect(d.titlesOf(10), d.ranked.skip(10).toSet());
    });
  });

  group('les records', () {
    test('jour, séance, marathon, créneau et après minuit', () {
      final h = StatsHighlights.of(_week(), StatsFilter.none);
      expect(h.recordDay, (day: 2, seconds: 9000));
      expect(h.longest!.title, 1);
      expect(h.marathon, (day: 0, title: 0, episodes: 2));
      expect(h.favorite, (
        weekday: 2,
        part: DayPart.afternoon,
        seconds: 9000,
      ));
      expect(h.lateSeconds, 600);
    });

    test('rien à dire d’une sélection vide', () {
      final h = StatsHighlights.of(
          _week(),
          StatsFilter({
            StatsAxis.day: [4],
          }));
      expect(h.recordDay, isNull);
      expect(h.marathon, isNull);
      expect(h.favorite, isNull);
    });

    test('« Où j’en suis » commence par ce qui est presque fini', () {
      final stats = sampleStats();
      final d = StatsDeck.from(stats, stats.personal!.sessions!);
      final names = [
        for (final t in titlesInProgress(d)) d.titles[t].title,
      ];
      expect(names.first, 'VisionQuest');
      expect(names.last, 'Bluey', reason: 'pas encore commencée');
      expect(names.indexOf('Arcane'), greaterThan(names.indexOf('Greenland')),
          reason: 'une série terminée passe après ce qui reste à finir');
      expect(nearlyFinished(d)!.remaining, 1);
    });
  });

  group('la mise en place', () {
    test('la mosaïque remplit son cadre, chaque surface à sa part', () {
      const bounds = Rect.fromLTWH(0, 0, 400, 300);
      final tiles = mosaic([60, 30, 10, 0], bounds);
      expect(tiles[0].width * tiles[0].height, closeTo(72000, 1));
      expect(tiles[2].width * tiles[2].height, closeTo(12000, 1));
      expect(tiles[3].isEmpty, isTrue);
      for (final tile in tiles.take(3)) {
        expect(tile.right, lessThanOrEqualTo(400.01));
        expect(tile.bottom, lessThanOrEqualTo(300.01));
      }
      expect(mosaic([0, 0], bounds).every((t) => t.isEmpty), isTrue);
    });

    test('les rangées remplissent la page, jamais sous leur minimum', () {
      expect(fitRows(1000, [(min: 100, flex: 1), (min: 100, flex: 3)]),
          [250, 750]);
      expect(
          fitRows(500, [(min: 200, flex: 1), (min: 100, flex: 4)]), [200, 300]);
      expect(
          fitRows(100, [(min: 200, flex: 1), (min: 150, flex: 1)]), [200, 150]);
    });
  });
}
