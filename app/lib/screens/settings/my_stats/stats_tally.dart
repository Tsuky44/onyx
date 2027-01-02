import 'stats_deck.dart';

/// Ce que la page compte : du temps, ou des lectures.
enum StatsMetric { time, plays }

/// Une série de barres : ce qui passe les filtres, et la part éclairée par le
/// survol. Sans survol, les deux sont égales.
class StatsSeries {
  StatsSeries(int length)
      : base = List.filled(length, 0),
        lit = List.filled(length, 0);

  final List<int> base;
  final List<int> lit;

  int get max => base.fold(0, (m, v) => v > m ? v : m);
  int get total => base.fold(0, (s, v) => s + v);

  void _add(int i, int value, bool isLit) {
    base[i] += value;
    if (isLit) lit[i] += value;
  }
}

/// Une valeur d'un axe ouvert (un genre, une décennie, un appareil).
class StatsEntry {
  StatsEntry(this.key);
  final int key;
  int base = 0;
  int lit = 0;
  final Set<int> titles = {};
}

/// Tous les chiffres de la page pour un filtre donné, en un seul passage.
///
/// Un graphique n'est pas filtré par son propre axe : avec « mardi » choisi,
/// la semaine garde ses sept jours et c'est le reste de la page qui se
/// restreint. Sans cela, on ne pourrait plus en choisir un second.
class StatsTally {
  StatsTally._(StatsDeck deck)
      : bins = StatsSeries(deck.bins.length),
        fullBins = List.filled(deck.bins.length, 0),
        binSlots = List.filled(deck.bins.length * deck.slotCount, 0),
        hours = StatsSeries(24),
        hourSlots = List.filled(24 * deck.slotCount, 0),
        week = StatsSeries(7 * 24),
        weekSlots = List.filled(7 * 24 * deck.slotCount, 0),
        slots = StatsSeries(deck.slotCount),
        fullSlots = List.filled(deck.slotCount, 0),
        slotPlays = List.filled(deck.slotCount, 0),
        slotSeconds = List.filled(deck.slotCount, 0);

  /// [pins] sont les filtres posés ; [light], ce que le survol met en
  /// lumière ; [until], le dernier jour joué pendant « Rejouer ».
  factory StatsTally.of(
    StatsDeck deck, {
    required StatsMetric metric,
    StatsFilter pins = StatsFilter.none,
    StatsFilter? light,
    int? until,
  }) {
    final t = StatsTally._(deck);
    final n = deck.slotCount;
    final own = (
      day: StatsAxis.day.bit,
      hour: StatsAxis.hour.bit,
      week: StatsAxis.mask(const [StatsAxis.hour, StatsAxis.weekday]),
      title: StatsAxis.title.bit,
      genre: StatsAxis.genre.bit,
      device: StatsAxis.device.bit,
      decade: StatsAxis.decade.bit,
    );
    for (final play in deck.plays) {
      final value = metric == StatsMetric.time ? play.seconds : 1;
      final missed = pins.missedBy(play);
      if (play.day < 0) {
        if (missed & ~own.day == 0) t.previous += value;
        continue;
      }
      bool sees(int axes) => missed & ~axes == 0;
      final bin = deck.binOfDay[play.day];
      if (sees(own.day)) t.fullBins[bin] += value;
      if (sees(own.title)) t.fullSlots[play.slot] += value;
      if (until != null && play.day > until) continue;

      final lit = missed == 0 && (light == null || light.accepts(play));
      if (sees(own.day)) {
        t.bins._add(bin, value, lit);
        if (lit) t.binSlots[bin * n + play.slot] += value;
      }
      if (sees(own.hour)) {
        t.hours._add(play.hour, value, lit);
        if (lit) t.hourSlots[play.hour * n + play.slot] += value;
      }
      if (sees(own.week)) {
        final cell = play.weekday * 24 + play.hour;
        t.week._add(cell, value, lit);
        if (lit) t.weekSlots[cell * n + play.slot] += value;
      }
      if (sees(own.title)) {
        t.slots._add(play.slot, value, lit);
        t.slotPlays[play.slot]++;
        t.slotSeconds[play.slot] += play.seconds;
      }
      if (sees(own.device)) _note(t.devices, play.device, play, value, lit);
      if (sees(own.decade) && play.decade > 0) {
        _note(t.decades, play.decade, play, value, lit);
      }
      if (sees(own.genre)) {
        for (final genre in play.genres) {
          _note(t.genres, genre, play, value, lit);
        }
      }

      if (missed != 0) continue;
      t.total += value;
      t.plays++;
      t.seconds += play.seconds;
      if (play.isMovie) {
        t.moviePlays++;
        t.movies.add((play.title, play.media));
      } else {
        t.episodes.add((play.title, play.media));
        t.shows.add(play.title);
      }
    }
    return t;
  }

  static void _note(
      Map<int, StatsEntry> into, int key, StatsPlay play, int value, bool lit) {
    final entry = into.putIfAbsent(key, () => StatsEntry(key));
    entry.base += value;
    if (lit) entry.lit += value;
    entry.titles.add(play.title);
  }

  /// Par barre ; [fullBins] ignore « Rejouer », pour que l'échelle, la moyenne
  /// et le record ne bougent pas pendant que la période défile.
  final StatsSeries bins;
  final List<int> fullBins;

  /// La part éclairée de chaque case de titre, barre après barre.
  final List<int> binSlots;
  final StatsSeries hours;
  final List<int> hourSlots;

  /// 7 jours (lundi d'abord) de 24 heures.
  final StatsSeries week;
  final List<int> weekSlots;
  final StatsSeries slots;
  final List<int> fullSlots;
  final List<int> slotPlays;
  final List<int> slotSeconds;
  final Map<int, StatsEntry> genres = {};
  final Map<int, StatsEntry> devices = {};
  final Map<int, StatsEntry> decades = {};

  int total = 0;
  int previous = 0;
  int plays = 0;
  int seconds = 0;
  int moviePlays = 0;
  final Set<(int, int)> movies = {};
  final Set<(int, int)> episodes = {};
  final Set<int> shows = {};

  /// Les valeurs d'un axe, la plus forte d'abord.
  static List<StatsEntry> ranked(Map<int, StatsEntry> entries) =>
      entries.values.toList()
        ..sort((a, b) {
          final byValue = b.base.compareTo(a.base);
          return byValue != 0 ? byValue : a.key.compareTo(b.key);
        });
}

/// Ce que dit l'infobulle d'un élément : son temps, ses lectures, sa part, et
/// le titre qui y pèse le plus.
class StatsFacts {
  const StatsFacts({
    required this.seconds,
    required this.plays,
    required this.value,
    required this.total,
    required this.topTitle,
    required this.titleCount,
  });

  /// [own] sont les axes que l'élément montre lui-même : leur filtre ne
  /// s'applique pas à lui.
  factory StatsFacts.of(
    StatsDeck deck,
    StatsFilter element, {
    required StatsMetric metric,
    required StatsFilter pins,
    required Iterable<StatsAxis> own,
  }) {
    final around = pins.without(own);
    var seconds = 0, plays = 0, total = 0;
    final byTitle = <int, int>{};
    for (final play in deck.plays) {
      if (play.day < 0 || !around.accepts(play)) continue;
      final value = metric == StatsMetric.time ? play.seconds : 1;
      total += value;
      if (!element.accepts(play)) continue;
      seconds += play.seconds;
      plays++;
      byTitle[play.title] = (byTitle[play.title] ?? 0) + value;
    }
    int? top;
    for (final MapEntry(:key, :value) in byTitle.entries) {
      if (top == null || value > byTitle[top]!) top = key;
    }
    return StatsFacts(
      seconds: seconds,
      plays: plays,
      value: metric == StatsMetric.time ? seconds : plays,
      total: total,
      topTitle: top,
      titleCount: byTitle.length,
    );
  }

  final int seconds;
  final int plays;
  final int value;
  final int total;
  final int? topTitle;
  final int titleCount;
}
