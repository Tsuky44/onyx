import 'package:flutter/foundation.dart';

/// Ce sur quoi « Mes stats » se filtre. Chaque graphique en porte un ou deux.
enum StatsAxis {
  title,
  genre,
  device,
  decade,
  day,
  hour,
  weekday;

  int get bit => 1 << index;

  /// Plusieurs axes en un seul entier : ce qu'une carte montre elle-même.
  static int mask(Iterable<StatsAxis> axes) =>
      axes.fold(0, (bits, axis) => bits | axis.bit);
}

/// Une lecture, rangée une fois pour toutes sur chaque axe.
class StatsPlay {
  const StatsPlay({
    required this.title,
    required this.slot,
    required this.genres,
    required this.device,
    required this.decade,
    required this.day,
    required this.hour,
    required this.weekday,
    required this.media,
    required this.isMovie,
    required this.seconds,
  });

  final int title;

  /// Le rang du titre dans la période, qui lui donne sa couleur ; les titres
  /// au-delà partagent le dernier (voir `StatsDeck.slotCount`).
  final int slot;
  final List<int> genres;
  final int device;

  /// 0 quand l'année de sortie est inconnue.
  final int decade;

  /// 0 pour le premier jour de la période, négatif pour la période d'avant.
  final int day;
  final int hour;

  /// 0 pour lundi.
  final int weekday;
  final int media;
  final bool isMovie;
  final int seconds;
}

/// Une sélection : pour chaque axe retenu, les valeurs acceptées. Les axes se
/// cumulent (ce titre ET ces jours), les valeurs d'un axe s'ajoutent (ce titre
/// OU celui-là).
@immutable
class StatsFilter {
  const StatsFilter._(this._values);

  static const StatsFilter none = StatsFilter._({});

  factory StatsFilter(Map<StatsAxis, Iterable<int>> values) => StatsFilter._({
        for (final MapEntry(:key, :value) in values.entries)
          if (value.isNotEmpty) key: Set.unmodifiable(value),
      });

  final Map<StatsAxis, Set<int>> _values;

  bool get isEmpty => _values.isEmpty;
  bool get isNotEmpty => _values.isNotEmpty;
  Iterable<StatsAxis> get axes => _values.keys;
  Set<int>? operator [](StatsAxis axis) => _values[axis];

  /// Cette valeur est-elle choisie, sur un axe qui filtre ?
  bool picks(StatsAxis axis, int value) =>
      _values[axis]?.contains(value) ?? false;

  /// Cette valeur est-elle écartée par son propre axe ?
  bool drops(StatsAxis axis, int value) =>
      !(_values[axis]?.contains(value) ?? true);

  /// Les axes que la lecture ne respecte pas, en bits ; 0 si elle passe.
  int missedBy(StatsPlay play) {
    var missed = 0;
    for (final MapEntry(key: axis, value: accepted) in _values.entries) {
      final ok = switch (axis) {
        StatsAxis.title => accepted.contains(play.title),
        StatsAxis.genre => play.genres.any(accepted.contains),
        StatsAxis.device => accepted.contains(play.device),
        StatsAxis.decade => accepted.contains(play.decade),
        StatsAxis.day => accepted.contains(play.day),
        StatsAxis.hour => accepted.contains(play.hour),
        StatsAxis.weekday => accepted.contains(play.weekday),
      };
      if (!ok) missed |= axis.bit;
    }
    return missed;
  }

  bool accepts(StatsPlay play) => missedBy(play) == 0;

  /// Ajoute ces valeurs à leur axe, ou les en retire si elles y sont toutes :
  /// titres, genres, appareils et décennies s'additionnent.
  StatsFilter toggle(StatsAxis axis, Set<int> values) {
    final current = _values[axis] ?? const <int>{};
    final next = current.containsAll(values)
        ? current.difference(values)
        : current.union(values);
    return StatsFilter({..._values, axis: next});
  }

  /// Pose un choix exact (un jour, un créneau) ; le même choix le retire.
  StatsFilter pin(StatsFilter exact) {
    final same = exact._values.entries
        .every((entry) => setEquals(_values[entry.key], entry.value));
    return StatsFilter({
      for (final MapEntry(:key, :value) in _values.entries)
        if (!exact._values.containsKey(key)) key: value,
      if (!same) ...exact._values,
    });
  }

  StatsFilter without(Iterable<StatsAxis> axes) => StatsFilter({
        for (final MapEntry(:key, :value) in _values.entries)
          if (!axes.contains(key)) key: value,
      });

  @override
  bool operator ==(Object other) =>
      other is StatsFilter &&
      other._values.length == _values.length &&
      _values.entries
          .every((entry) => setEquals(other._values[entry.key], entry.value));

  @override
  int get hashCode => Object.hashAllUnordered([
        for (final MapEntry(:key, :value) in _values.entries)
          Object.hash(key, Object.hashAllUnordered(value)),
      ]);
}
