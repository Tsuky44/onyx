import '../../l10n/tr.dart';
import '../../models/my_request.dart';

/// Des saisons d'affilée, bornes comprises.
typedef SeasonRange = ({int from, int to});

/// Les saisons d'un lot qui en sont au même point, dans l'ordre.
typedef SeasonGroup = ({MyRequestStatus status, List<int> seasons});

/// Les saisons d'une demande, dites en plages : « Saisons 1 à 8 », « S3 à
/// S23 · Approuvées ».
///
/// Une pastille par saison donnait à One Piece vingt-trois pastilles sur six
/// lignes, une carte deux fois plus haute que ses voisines et une affiche
/// recadrée pour la remplir ; et « Saisons 1, 2, 3, 4, 5, 6, 7, 8 » ne disait
/// rien de plus que ses deux bornes. Des fonctions pures : la carte et son
/// infobulle racontent la même chose.
abstract final class SeasonRanges {
  /// L'état le plus avancé d'abord, comme le parcours se lit. Un refus vient
  /// en dernier : plus rien n'en est attendu.
  static const _order = [
    MyRequestStatus.available,
    MyRequestStatus.partial,
    MyRequestStatus.processing,
    MyRequestStatus.approved,
    MyRequestStatus.pending,
    MyRequestStatus.declined,
  ];

  /// Les plages de [seasons], triées et sans doublon. La saison 0 n'y est
  /// pas : les épisodes spéciaux ne sont pas la saison d'avant la première,
  /// et « Saisons 0 à 3 » en ferait une suite.
  static List<SeasonRange> of(Iterable<int> seasons) {
    final sorted = seasons.toSet().toList()..sort();
    final ranges = <SeasonRange>[];
    for (final season in sorted) {
      if (season == 0) continue;
      if (ranges.isNotEmpty && season == ranges.last.to + 1) {
        ranges.last = (from: ranges.last.from, to: season);
      } else {
        ranges.add((from: season, to: season));
      }
    }
    return ranges;
  }

  /// Les saisons en toutes lettres : « Saison 1 », « Saisons 1 à 3, 5 »,
  /// « Épisodes spéciaux ».
  static String label(Iterable<int> seasons) {
    final ranges = of(seasons);
    final specials = seasons.contains(0);
    if (ranges.isEmpty) return specials ? tr('Épisodes spéciaux') : '';
    final single = ranges.length == 1 && ranges.first.from == ranges.first.to;
    return [
      single
          ? tr('Saison {0}', ['${ranges.first.from}'])
          : tr('Saisons {0}', [_join(ranges, (season) => '$season')]),
      if (specials) tr('Épisodes spéciaux').toLowerCase(),
    ].join(', ');
  }

  /// Les mêmes, courtes, pour une pastille : « S1 », « S1 à S3, S5 ».
  static String short(Iterable<int> seasons) {
    String name(int season) => tr('S{0}', ['$season']);
    final ranges = of(seasons);
    return [
      if (ranges.isNotEmpty) _join(ranges, name),
      if (seasons.contains(0)) name(0),
    ].join(', ');
  }

  static String _join(List<SeasonRange> ranges, String Function(int) name) =>
      ranges.map((range) => _bounds(range, name)).join(', ');

  /// Deux saisons d'affilée se nomment, trois et plus se bornent : « 1 à 2 »
  /// n'est pas plus court que « 1, 2 ».
  static String _bounds(SeasonRange range, String Function(int) name) =>
      switch (range.to - range.from) {
        0 => name(range.from),
        1 => '${name(range.from)}, ${name(range.to)}',
        _ => tr('{0} à {1}', [name(range.from), name(range.to)]),
      };

  /// Les saisons rangées par état, le plus avancé d'abord. Une saison
  /// refusée puis redemandée a deux lignes chez le compagnon : seule la plus
  /// avancée compte.
  static List<SeasonGroup> groups(Iterable<MyRequestSeason> seasons) {
    final best = <int, MyRequestStatus>{};
    for (final season in seasons) {
      final known = best[season.number];
      if (known == null ||
          _order.indexOf(season.status) < _order.indexOf(known)) {
        best[season.number] = season.status;
      }
    }
    final groups = <SeasonGroup>[];
    for (final status in _order) {
      final numbers = [
        for (final entry in best.entries)
          if (entry.value == status) entry.key,
      ]..sort();
      if (numbers.isNotEmpty) groups.add((status: status, seasons: numbers));
    }
    return groups;
  }

  /// Le texte de la pastille d'un groupe : « S3 à S23 · Approuvées ».
  static String pill(SeasonGroup group) =>
      '${short(group.seasons)} · ${_state(group)}';

  /// Le même en toutes lettres, pour l'infobulle et les lecteurs d'écran :
  /// « Saisons 3 à 23 : Approuvées ».
  static String detail(SeasonGroup group) {
    final specialsOnly = group.seasons.length == 1 && group.seasons.first == 0;
    return tr('{0} : {1}', [
      // « Épisodes spéciaux : Approuvée » ne s'accorderait pas.
      specialsOnly ? tr('Saison {0}', ['0']) : label(group.seasons),
      _state(group),
    ]);
  }

  /// Les saisons que [groups] compte à partir du rang [first] : celles que la
  /// pastille « +N » remplace quand la ligne est pleine.
  static int countFrom(List<SeasonGroup> groups, int first) =>
      groups.skip(first).fold(0, (sum, group) => sum + group.seasons.length);

  static String _state(SeasonGroup group) {
    final many = group.seasons.length > 1;
    return switch (group.status) {
      MyRequestStatus.available => many ? tr('Disponibles') : tr('Disponible'),
      MyRequestStatus.partial => many ? tr('Partielles') : tr('Partielle'),
      MyRequestStatus.processing => tr('En cours'),
      MyRequestStatus.approved => many ? tr('Approuvées') : tr('Approuvée'),
      MyRequestStatus.pending => tr('En attente'),
      MyRequestStatus.declined => many ? tr('Refusées') : tr('Refusée'),
    };
  }
}
