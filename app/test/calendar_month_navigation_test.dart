import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/calendar.dart';
import 'package:onyx/screens/calendar/widgets/calendar_month_navigation.dart';

CalendarEntry _entry(String id, String showId, DateTime date) {
  return CalendarEntry(
    id: id,
    showId: showId,
    title: showId,
    kind: CalendarEntryKind.show,
    date: date,
    subtitle: 'S1 · É1',
    source: CalendarSource.followed,
    hue: 200,
  );
}

void main() {
  final entries = [
    _entry('a', 'veilleurs', DateTime(2026, 12, 3)),
    _entry('b', 'ligue', DateTime(2026, 12, 4)),
    _entry('c', 'orbite', DateTime(2026, 12, 4)),
    _entry('d1', 'vega', DateTime(2026, 12, 12)),
    _entry('d2', 'vega', DateTime(2026, 12, 12)),
    _entry('d3', 'vega', DateTime(2026, 12, 12)),
    _entry('e', 'kestrel', DateTime(2026, 12, 16)),
  ];

  group('adjacentReleaseDay', () {
    test('les flèches du panneau sautent les jours sans sortie', () {
      expect(
        adjacentReleaseDay(entries, DateTime(2026, 12, 5), forward: true),
        DateTime(2026, 12, 12),
      );
      expect(
        adjacentReleaseDay(entries, DateTime(2026, 12, 5), forward: false),
        DateTime(2026, 12, 4),
      );
    });

    test('il n’y a plus de jour au-delà de la première et de la dernière sortie',
        () {
      expect(
        adjacentReleaseDay(entries, DateTime(2026, 12, 3), forward: false),
        isNull,
      );
      expect(
        adjacentReleaseDay(entries, DateTime(2026, 12, 16), forward: true),
        isNull,
      );
    });
  });

  group('upcomingGroupsAfter', () {
    test('« Ensuite » ne reprend pas le jour sélectionné et suit les dates', () {
      final groups = upcomingGroupsAfter(entries, DateTime(2026, 12, 3));
      expect(
        groups.map((g) => g.first.showId),
        ['ligue', 'orbite', 'vega', 'kestrel'],
      );
    });

    test('une saison sortie d’un coup ne compte que pour une ligne', () {
      final groups =
          upcomingGroupsAfter(entries, DateTime(2026, 12, 10), limit: 4);
      expect(groups, hasLength(2));
      expect(groups.first, hasLength(3));
    });

    test('la liste s’arrête à la limite', () {
      expect(
        upcomingGroupsAfter(entries, DateTime(2026, 12, 1), limit: 2),
        hasLength(2),
      );
    });
  });

  group('monthJumpTarget', () {
    final today = DateTime(2026, 12, 1);

    test('changer de mois sélectionne le 1er du mois visé', () {
      expect(
        monthJumpTarget(DateTime(2026, 12), 1, today),
        DateTime(2027, 1, 1),
      );
    });

    test('revenir sur le mois d’aujourd’hui sélectionne aujourd’hui', () {
      expect(
        monthJumpTarget(DateTime(2027, 1), -1, today),
        today,
      );
    });
  });
}
