import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../models/play_sessions.dart';
import '../../../models/server_activity.dart';
import '../../../theme/app_motion.dart';
import 'stats_highlights.dart';
import 'stats_deck.dart';
import 'stats_tally.dart';

/// Les onglets de la carte « Mes goûts ».
enum StatsTaste { genres, decades, devices, records }

/// Ce que montre l'infobulle, et où (en coordonnées de l'écran).
typedef StatsPointer = ({
  String name,
  StatsFacts facts,
  Offset at,
  bool titled
});

/// L'état de « Mes stats » : la mesure, les filtres posés, ce que le survol
/// éclaire, « Rejouer ». Les cartes ne font que le dessiner.
///
/// Voir l'ADR 2027-01-02-fytroz-mes-stats-en-mosaique.
class MyStatsController extends ChangeNotifier {
  MyStatsController(PlaybackStats stats, PlaySessions sessions)
      : _stats = stats,
        _deck = StatsDeck.from(stats, sessions);

  PlaybackStats _stats;
  StatsDeck _deck;
  StatsMetric _metric = StatsMetric.time;
  StatsFilter _pins = StatsFilter.none;
  StatsFilter? _light;
  int? _replayBin;
  Timer? _replay;
  bool _weekView = false;
  bool _listView = false;
  bool _table = false;
  StatsTaste _taste = StatsTaste.genres;
  bool _selecting = false;

  StatsTally? _tally;
  StatsHighlights? _highlights;

  /// À part du reste : elle suit la souris, et la page n'a pas à se refaire à
  /// chaque pixel.
  final ValueNotifier<StatsPointer?> pointer = ValueNotifier(null);

  PlaybackStats get stats => _stats;
  PersonalStats get personal => _stats.personal!;
  StatsDeck get deck => _deck;
  StatsMetric get metric => _metric;
  StatsFilter get pins => _pins;
  StatsFilter? get light => _light;

  /// La barre où « Rejouer » en est ; nul hors lecture.
  int? get replayBin => _replayBin;
  bool get replaying => _replayBin != null;
  bool get weekView => _weekView;
  bool get listView => _listView;
  bool get table => _table;
  StatsTaste get taste => _taste;

  StatsTally get tally => _tally ??= StatsTally.of(
        _deck,
        metric: _metric,
        pins: _pins,
        light: _light,
        until: _replayBin == null ? null : _deck.bins[_replayBin!].last,
      );

  StatsHighlights get highlights =>
      _highlights ??= StatsHighlights.of(_deck, _pins);

  /// Une autre période arrive. Les filtres suivent, sauf les jours ; un titre
  /// ou un appareil que la nouvelle période ne connaît pas s'en va.
  void show(PlaybackStats stats, PlaySessions sessions) {
    final before = _deck;
    _stats = stats;
    _deck = StatsDeck.from(stats, sessions);
    Set<int> follow(StatsAxis axis, Iterable<int> candidates,
        Object Function(StatsDeck deck, int index) identify) {
      final wanted = {for (final i in _pins[axis]!) identify(before, i)};
      return {
        for (final i in candidates)
          if (wanted.contains(identify(_deck, i))) i,
      };
    }

    Object titleOf(StatsDeck deck, int i) =>
        (deck.titles[i].title, deck.titles[i].isMovie, deck.titles[i].year);
    Object deviceOf(StatsDeck deck, int i) => (
          deck.devices[i].name,
          deck.devices[i].name.isEmpty ? deck.devices[i].client : ''
        );
    _pins = StatsFilter({
      for (final axis in _pins.axes)
        if (axis != StatsAxis.day)
          axis: switch (axis) {
            StatsAxis.title => follow(axis, _deck.ranked, titleOf),
            StatsAxis.device =>
              follow(axis, Iterable.generate(_deck.devices.length), deviceOf),
            _ => _pins[axis]!,
          },
    });
    _stopReplay();
    _changed(highlights: true);
  }

  void count(StatsMetric metric) {
    if (metric == _metric) return;
    _metric = metric;
    _changed();
  }

  void showWeek(bool week) {
    _weekView = week;
    _changed();
  }

  void showList(bool list) {
    _listView = list;
    _changed();
  }

  void showTaste(StatsTaste taste) {
    _taste = taste;
    _changed();
  }

  void toggleTable() {
    _table = !_table;
    _stopReplay();
    _changed();
  }

  /// Ajoute ou retire un titre, un genre, un appareil, une décennie.
  void toggle(StatsAxis axis, Set<int> values) =>
      _filter(_pins.toggle(axis, values));

  /// Pose un choix exact, ou le retire s'il y est déjà.
  void pin(StatsFilter exact) => _filter(_pins.pin(exact));

  void drop(Iterable<StatsAxis> axes) => _filter(_pins.without(axes));

  void clear() => _filter(StatsFilter.none);

  void _filter(StatsFilter pins) {
    _pins = pins;
    _changed(highlights: true);
  }

  /// Met en lumière un élément et dit ce qu'il pèse. Sans effet pendant
  /// « Rejouer » et pendant une sélection à la souris, qui a la sienne.
  void point(StatsFilter element,
      {required Iterable<StatsAxis> own,
      required String name,
      required Offset at}) {
    if (replaying || _selecting) return;
    _point(element, own: own, name: name, at: at);
  }

  void _point(StatsFilter element,
      {required Iterable<StatsAxis> own,
      required String name,
      required Offset at}) {
    final same = element == _light;
    pointer.value = (
      name: name,
      facts: same && pointer.value != null
          ? pointer.value!.facts
          : StatsFacts.of(_deck, element,
              metric: _metric, pins: _pins, own: own),
      at: at,
      titled: element[StatsAxis.title] != null,
    );
    // Un jour sans lecture a son infobulle, mais n'éteint pas la page.
    final next = pointer.value!.facts.plays == 0 ? null : element;
    if (next == _light) return;
    _light = next;
    _tally = null;
    notifyListeners();
  }

  void unpoint() {
    if (_selecting || (_light == null && pointer.value == null)) return;
    _changed();
  }

  /// La plage de jours en train d'être tracée, de barre à barre.
  ({int from, int to})? _range;
  ({int from, int to})? get range => _range;

  /// Là où le tracé a commencé : ce bout-là ne bouge pas.
  int _anchor = 0;

  void select(int bin,
      {bool start = false,
      required String Function(int from, int to) name,
      required Offset at}) {
    if (replaying) return;
    _selecting = true;
    if (start) _anchor = bin;
    final from = bin < _anchor ? bin : _anchor;
    final to = bin < _anchor ? _anchor : bin;
    _range = (from: from, to: to);
    _point(StatsFilter({StatsAxis.day: _deck.daysOf(from, to)}),
        own: const [StatsAxis.day], name: name(from, to), at: at);
  }

  void endSelection({bool keep = true}) {
    final range = _range;
    _selecting = false;
    _range = null;
    if (range == null || !keep) return _changed();
    pin(StatsFilter({StatsAxis.day: _deck.daysOf(range.from, range.to)}));
  }

  void toggleReplay() {
    if (replaying) {
      _stopReplay();
      return _changed();
    }
    _table = false;
    _replayBin = 0;
    final share = AppMotion.replay ~/ _deck.bins.length;
    _replay = Timer.periodic(
      share > AppMotion.replayStep ? AppMotion.replayStep : share,
      (_) {
        final next = _replayBin! + 1;
        if (next < _deck.bins.length) {
          _replayBin = next;
        } else {
          _stopReplay();
        }
        _changed();
      },
    );
    _changed();
  }

  void _stopReplay() {
    _replay?.cancel();
    _replay = null;
    _replayBin = null;
  }

  void _changed({bool highlights = false}) {
    _light = null;
    _tally = null;
    if (highlights) _highlights = null;
    pointer.value = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _replay?.cancel();
    pointer.dispose();
    super.dispose();
  }
}
