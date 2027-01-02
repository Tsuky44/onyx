import 'dart:math' as math;

import '../../../models/server_activity.dart';
import '../../../models/play_sessions.dart';
import 'stats_filter.dart';

export 'stats_filter.dart';

/// Une barre du graphique : un jour, une semaine ou un mois, en jours de la
/// période (bornes comprises).
typedef StatsBin = ({int first, int last});

enum StatsStep { day, week, month }

/// Les séances d'une période, prêtes à être filtrées : chaque lecture rangée
/// sur ses axes, les titres classés, les jours regroupés en barres. Ne change
/// pas quand on filtre, donc une couleur reste celle de son titre.
class StatsDeck {
  StatsDeck._({
    required this.titles,
    required this.devices,
    required this.plays,
    required this.firstDay,
    required this.days,
    required this.ranked,
    required this.shown,
    required this.step,
    required this.bins,
    required this.binOfDay,
  });

  /// Les titres qui ont leur propre case ; les suivants se partagent la
  /// dernière.
  static const int maxShown = 10;

  /// Une barre par jour jusque-là ; puis par semaine ; puis par mois.
  static const int maxDailyBars = 60;
  static const int maxWeeklyDays = 400;

  factory StatsDeck.from(PlaybackStats stats, PlaySessions sessions) {
    final days = math.max(1, stats.daily.length);
    final firstDay = stats.daily.isEmpty
        ? DateTime.utc(1970)
        : _utcDay(stats.daily.first.date);
    final firstNumber = _dayNumber(firstDay);

    final seconds = List.filled(sessions.titles.length, 0);
    for (final play in sessions.plays) {
      if (_dayNumber(play.at) >= firstNumber) {
        seconds[play.title] += play.watchedSeconds;
      }
    }
    final ranked = [
      for (var i = 0; i < seconds.length; i++)
        if (seconds[i] > 0) i,
    ]..sort((a, b) {
        final byTime = seconds[b].compareTo(seconds[a]);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    // Un seul titre ne fait pas un groupe « Autres titres ».
    final shown = ranked.length == maxShown + 1 ? ranked.length : maxShown;
    final slots = List.filled(sessions.titles.length, 0);
    for (final (rank, title) in ranked.indexed) {
      slots[title] = math.min(rank, shown);
    }

    final step = days <= maxDailyBars
        ? StatsStep.day
        : days <= maxWeeklyDays
            ? StatsStep.week
            : StatsStep.month;
    final bins = _bins(firstDay, days, step);
    final binOfDay = List.filled(days, 0);
    for (final (i, bin) in bins.indexed) {
      for (var d = bin.first; d <= bin.last; d++) {
        binOfDay[d] = i;
      }
    }

    return StatsDeck._(
      titles: sessions.titles,
      devices: sessions.devices,
      plays: [
        for (final play in sessions.plays)
          // Une lecture commencée pendant que la réponse se préparait, après
          // minuit, n'a pas de barre où aller.
          if (_dayNumber(play.at) - firstNumber < days)
            StatsPlay(
              title: play.title,
              slot: slots[play.title],
              genres: sessions.titles[play.title].genres,
              device: play.device,
              decade: sessions.titles[play.title].year ~/ 10 * 10,
              day: _dayNumber(play.at) - firstNumber,
              hour: play.at.hour,
              weekday: play.at.weekday - 1,
              media: play.media,
              isMovie: sessions.titles[play.title].isMovie,
              seconds: play.watchedSeconds,
            ),
      ],
      firstDay: firstDay,
      days: days,
      ranked: ranked,
      shown: math.min(shown, ranked.length),
      step: step,
      bins: bins,
      binOfDay: binOfDay,
    );
  }

  final List<SessionTitle> titles;
  final List<SessionDevice> devices;
  final List<StatsPlay> plays;
  final DateTime firstDay;
  final int days;

  /// Les titres de la période, du plus regardé au moins regardé. Au temps,
  /// même quand la page compte des lectures : changer de mesure ne repeint
  /// rien.
  final List<int> ranked;

  /// Combien de titres ont leur propre case.
  final int shown;
  final StatsStep step;
  final List<StatsBin> bins;
  final List<int> binOfDay;

  bool get hasOthers => ranked.length > shown;

  /// Les cases : un titre chacune, plus « Autres titres » s'il en reste.
  int get slotCount => shown + (hasOthers ? 1 : 0);
  bool isOthers(int slot) => slot >= shown;

  /// Les titres d'une case.
  Set<int> titlesOf(int slot) =>
      isOthers(slot) ? ranked.skip(shown).toSet() : {ranked[slot]};

  DateTime dateOf(int day) =>
      DateTime(firstDay.year, firstDay.month, firstDay.day + day);

  Set<int> daysOf(int firstBin, int lastBin) => {
        for (var d = bins[firstBin].first; d <= bins[lastBin].last; d++) d,
      };

  /// La première lecture d'une période d'avant que le serveur a envoyée.
  bool get hasPrevious => plays.any((play) => play.day < 0);

  static List<StatsBin> _bins(DateTime firstDay, int days, StatsStep step) {
    switch (step) {
      case StatsStep.day:
        return [for (var d = 0; d < days; d++) (first: d, last: d)];
      case StatsStep.week:
        // Calées sur aujourd'hui : la dernière semaine est pleine, c'est la
        // première, la plus lointaine, qui peut être écourtée.
        return [
          for (var end = (days - 1) % 7; end < days; end += 7)
            (first: math.max(0, end - 6), last: end),
        ];
      case StatsStep.month:
        final bins = <StatsBin>[];
        var start = 0;
        for (var d = 1; d <= days; d++) {
          final day = firstDay.add(Duration(days: d));
          if (d == days || day.day == 1) {
            bins.add((first: start, last: d - 1));
            start = d;
          }
        }
        return bins;
    }
  }

  static DateTime _utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// En jours du calendrier : une journée de 23 h en est une entière.
  static int _dayNumber(DateTime d) =>
      _utcDay(d).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}
