import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/calendar.dart';
import 'package:onyx/screens/calendar/widgets/calendar_shared.dart';

CalendarEntry _entry(
  String id, {
  String showId = 'show:1',
  String? episodeName,
  int episode = 8,
}) {
  return CalendarEntry(
    id: id,
    showId: showId,
    title: 'CIA',
    kind: CalendarEntryKind.show,
    date: DateTime(2026, 11, 30),
    subtitle: 'S2 · É$episode',
    episodeName: episodeName,
    source: CalendarSource.watching,
    hue: 210,
  );
}

void main() {
  test('le nom générique « Épisode N » de TMDB ne double pas le code', () {
    expect(_entry('a', episodeName: 'Épisode 8').programSubtitle, 'S2 · É8');
    expect(_entry('b', episodeName: 'Episode 8').programSubtitle, 'S2 · É8');
    expect(_entry('c', episodeName: 'épisode 12').programSubtitle, 'S2 · É8');
    expect(
      _entry('d', episodeName: 'Épisode final').programSubtitle,
      'S2 · É8 · Épisode final',
    );
    expect(
      _entry('e', episodeName: 'Le signal').programSubtitle,
      'S2 · É8 · Le signal',
    );
  });

  test('les sorties d’une journée se regroupent par œuvre, dans l’ordre', () {
    final groups = groupCalendarEntriesByShow([
      _entry('a1', showId: 'show:a', episode: 1),
      _entry('b1', showId: 'show:b', episode: 1),
      _entry('a2', showId: 'show:a', episode: 2),
      _entry('a3', showId: 'show:a', episode: 3),
    ]);
    expect(
      groups.map((g) => g.map((e) => e.id).toList()).toList(),
      [
        ['a1', 'a2', 'a3'],
        ['b1'],
      ],
    );
  });
}
