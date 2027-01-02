import '../../../../l10n/tr.dart';
import '../../../../models/server_activity.dart';
import '../settings_ui.dart';

/// Une ligne de l'historique : une lecture, ou plusieurs épisodes d'affilée.
sealed class HistoryItem {
  const HistoryItem();
}

class HistoryPlay extends HistoryItem {
  const HistoryPlay(this.entry);

  final PlaybackHistoryEntry entry;
}

/// Des épisodes d'une même série, lus l'un après l'autre par la même personne
/// sur le même appareil : trente-huit Bluey tiennent sur une ligne.
class HistoryRun extends HistoryItem {
  const HistoryRun(this.entries);

  /// Du plus récent au plus ancien.
  final List<PlaybackHistoryEntry> entries;

  /// En dessous, replier coûte un clic sans rien gagner.
  static const int minLength = 3;

  /// La lecture la plus récente nomme la série d'affilée : la page suivante
  /// n'y ajoute que des lectures plus anciennes.
  int get id => entries.first.id;

  int get watchedSeconds => entries.fold(0, (sum, e) => sum + e.watchedSeconds);

  int get issues => entries.where((e) => e.hasIssue).length;

  String get label {
    // Un épisode repris trois fois compte trois lectures, pas trois épisodes.
    final episodes = {for (final e in entries) '${e.subtitle}/${e.title}'};
    return episodes.length == entries.length
        ? tr('{0} épisodes d’affilée', [entries.length])
        : tr('{0} lectures d’affilée', [entries.length]);
  }
}

class HistoryDay {
  const HistoryDay({
    required this.day,
    required this.entries,
    required this.items,
    required this.complete,
  });

  final DateTime day;
  final List<PlaybackHistoryEntry> entries;
  final List<HistoryItem> items;

  /// Toutes les lectures du jour sont chargées. Le dernier jour d'une page
  /// continue peut-être sur la suivante : ses totaux seraient faux.
  final bool complete;

  int get watchedSeconds => entries.fold(0, (sum, e) => sum + e.watchedSeconds);

  int get users => {for (final e in entries) e.userId}.length;
}

/// « Aujourd'hui », « Hier », « Lundi 30 novembre ».
String historyDayLabel(DateTime day, {DateTime? now}) {
  final today = now ?? DateTime.now();
  if (day == DateTime(today.year, today.month, today.day)) {
    return tr('Aujourd’hui');
  }
  // Par le calendrier : le jour du passage à l'heure d'été ne fait que 23 h.
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return tr('Hier');
  }
  return formatDay(day, capitalize: true);
}

/// Range par jour local des lectures déjà triées, de la plus récente à la plus
/// ancienne. [hasMore] : il en reste à charger. [runs] faux laisse chaque
/// épisode sur sa ligne.
List<HistoryDay> groupHistoryByDay(
  List<PlaybackHistoryEntry> entries, {
  bool hasMore = false,
  bool runs = true,
}) {
  final byDay = <DateTime, List<PlaybackHistoryEntry>>{};
  for (final entry in entries) {
    final at = entry.startedAt;
    byDay
        .putIfAbsent(DateTime(at.year, at.month, at.day), () => [])
        .add(entry);
  }
  return [
    for (final MapEntry(key: day, value: plays) in byDay.entries)
      HistoryDay(
        day: day,
        entries: plays,
        items: runs ? _withRuns(plays) : [for (final e in plays) HistoryPlay(e)],
        complete: !hasMore || day != byDay.keys.last,
      ),
  ];
}

List<HistoryItem> _withRuns(List<PlaybackHistoryEntry> plays) {
  // Chaque appareil a sa suite : deux personnes qui regardent en même temps
  // entremêlent leurs lectures, sans interrompre celle de l'autre.
  final suites = <List<PlaybackHistoryEntry>>[];
  final current = <(int, String), List<PlaybackHistoryEntry>>{};
  for (final entry in plays) {
    final who = (entry.userId, entry.deviceName);
    final suite = current[who];
    if (suite != null &&
        entry.isEpisode &&
        suite.last.showTitle == entry.showTitle &&
        suite.last.showId == entry.showId) {
      suite.add(entry);
    } else {
      suites.add(current[who] = [entry]);
    }
  }
  final runOf = {
    for (final suite in suites)
      if (suite.length >= HistoryRun.minLength)
        for (final entry in suite) entry.id: suite,
  };
  return [
    for (final entry in plays)
      if (runOf[entry.id] case final suite?) ...[
        if (suite.first.id == entry.id) HistoryRun(suite),
      ] else
        HistoryPlay(entry),
  ];
}
