import '../../../models/calendar.dart';
import 'calendar_shared.dart';

/// Règles de déplacement de la vue Mois, sans widget : quel jour les flèches
/// du panneau visent, ce que « Ensuite » liste, et où atterrit la sélection
/// quand on change de mois.

/// Jour le plus proche avant (ou après, si [forward]) [from] qui a au moins
/// une sortie dans [entries], ou null s'il n'y en a pas.
///
/// Les flèches du panneau sautent les jours vides : sur un mois creux, passer
/// de jour en jour faisait défiler des panneaux « Rien de prévu ».
DateTime? adjacentReleaseDay(
  List<CalendarEntry> entries,
  DateTime from, {
  required bool forward,
}) {
  final origin = DateTime(from.year, from.month, from.day);
  DateTime? best;
  for (final entry in entries) {
    final day = entry.date;
    if (forward) {
      if (!day.isAfter(origin)) continue;
      if (best == null || day.isBefore(best)) best = day;
    } else {
      if (!day.isBefore(origin)) continue;
      if (best == null || day.isAfter(best)) best = day;
    }
  }
  return best;
}

/// Les prochaines œuvres qui sortent après [day], dans l'ordre des dates,
/// regroupées par œuvre et par jour comme dans la grille (une saison sortie
/// d'un coup reste une seule ligne), au plus [limit].
List<List<CalendarEntry>> upcomingGroupsAfter(
  List<CalendarEntry> entries,
  DateTime day, {
  int limit = 4,
}) {
  final origin = DateTime(day.year, day.month, day.day);
  final later = entries.where((e) => e.date.isAfter(origin)).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  final groups = <List<CalendarEntry>>[];
  var index = 0;
  while (index < later.length && groups.length < limit) {
    final date = later[index].date;
    final sameDay = <CalendarEntry>[];
    while (index < later.length && later[index].date == date) {
      sameDay.add(later[index]);
      index++;
    }
    for (final group in groupCalendarEntriesByShow(sameDay)) {
      if (groups.length == limit) break;
      groups.add(group);
    }
  }
  return groups;
}

/// Jour sélectionné après un changement de mois de [delta] : aujourd'hui
/// quand le mois visé le contient, sinon son 1er. La sélection restait
/// sinon dans l'ancien mois et le panneau parlait d'un jour hors de la grille.
DateTime monthJumpTarget(DateTime focusedMonth, int delta, DateTime today) {
  final target = DateTime(focusedMonth.year, focusedMonth.month + delta);
  if (today.year == target.year && today.month == target.month) {
    return DateTime(today.year, today.month, today.day);
  }
  return target;
}
