import '../../../models/play_sessions.dart';
import '../widgets/my_stats/my_stats_insights.dart';
import 'stats_deck.dart';

/// Les records d'une sélection. Chacun garde le filtre qui le montre dans la
/// page : on clique sur un record pour voir de quoi il est fait.
class StatsHighlights {
  const StatsHighlights({
    required this.recordDay,
    required this.longest,
    required this.marathon,
    required this.favorite,
    required this.lateSeconds,
    required this.seconds,
  });

  factory StatsHighlights.of(StatsDeck deck, StatsFilter pins) {
    final byDay = <int, int>{};
    final bySlot = <(int, DayPart), int>{};
    final episodes = <(int, int), Set<int>>{};
    StatsPlay? longest;
    var late = 0, seconds = 0;
    for (final play in deck.plays) {
      if (play.day < 0 || !pins.accepts(play)) continue;
      seconds += play.seconds;
      byDay[play.day] = (byDay[play.day] ?? 0) + play.seconds;
      final part = dayPartOf(play.hour);
      bySlot[(play.weekday, part)] =
          (bySlot[(play.weekday, part)] ?? 0) + play.seconds;
      if (part == DayPart.night) late += play.seconds;
      if (play.seconds > (longest?.seconds ?? 0)) longest = play;
      if (!play.isMovie) {
        (episodes[(play.day, play.title)] ??= {}).add(play.media);
      }
    }
    final day = _top(byDay, (v) => v);
    final slot = _top(bySlot, (v) => v);
    final run = _top(episodes, (v) => v.length);
    return StatsHighlights(
      recordDay: day == null ? null : (day: day.key, seconds: day.value),
      longest: longest,
      // Un seul épisode n'est pas un marathon.
      marathon: run == null || run.value.length < 2
          ? null
          : (day: run.key.$1, title: run.key.$2, episodes: run.value.length),
      favorite: slot == null
          ? null
          : (weekday: slot.key.$1, part: slot.key.$2, seconds: slot.value),
      lateSeconds: late,
      seconds: seconds,
    );
  }

  static MapEntry<K, V>? _top<K, V>(Map<K, V> map, int Function(V) weigh) {
    MapEntry<K, V>? best;
    for (final entry in map.entries) {
      if (best == null || weigh(entry.value) > weigh(best.value)) best = entry;
    }
    return best;
  }

  final ({int day, int seconds})? recordDay;
  final StatsPlay? longest;
  final ({int day, int title, int episodes})? marathon;
  final ({int weekday, DayPart part, int seconds})? favorite;
  final int lateSeconds;
  final int seconds;
}

/// Les heures d'un moment de la journée.
List<int> hoursOf(DayPart part) => [
      for (var h = 0; h < 24; h++)
        if (dayPartOf(h) == part) h
    ];

/// « Où j'en suis » : les séries et les films de la période qui ont un
/// avancement. Le plus près de la fin d'abord, puis ce qui est fini, puis ce
/// qui n'est pas commencé.
List<int> titlesInProgress(StatsDeck deck) {
  int group(SessionTitle t) => t.finished ? 1 : (progressOf(t) == 0 ? 2 : 0);
  return [
    for (final title in deck.ranked)
      if (deck.titles[title].episodesTotal > 0 ||
          deck.titles[title].percent > 0)
        title,
  ]..sort((a, b) {
      final ta = deck.titles[a], tb = deck.titles[b];
      final byGroup = group(ta).compareTo(group(tb));
      if (byGroup != 0) return byGroup;
      final byProgress = progressOf(tb).compareTo(progressOf(ta));
      if (byProgress != 0) return byProgress;
      return deck.ranked.indexOf(a).compareTo(deck.ranked.indexOf(b));
    });
}

/// De 0 à 1.
double progressOf(SessionTitle title) => title.episodesTotal > 0
    ? (title.episodesSeen / title.episodesTotal).clamp(0, 1).toDouble()
    : title.percent / 100;

/// La série qu'un ou quelques épisodes suffisent à finir, pour la phrase du
/// haut.
({int title, int remaining})? nearlyFinished(StatsDeck deck, {int within = 3}) {
  ({int title, int remaining})? best;
  for (final title in deck.ranked) {
    final t = deck.titles[title];
    final remaining = t.episodesTotal - t.episodesSeen;
    if (t.episodesSeen == 0 || remaining < 1 || remaining > within) continue;
    if (best == null || remaining < best.remaining) {
      best = (title: title, remaining: remaining);
    }
  }
  return best;
}
