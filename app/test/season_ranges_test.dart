import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/screens/requests/season_ranges.dart';

/// Les saisons d'une demande se disent en plages : vingt-trois saisons ne font
/// ni vingt-trois pastilles ni une liste de vingt-trois nombres.
void main() {
  List<MyRequestSeason> seasons(Map<int, MyRequestStatus> statuses) => [
        for (final entry in statuses.entries)
          MyRequestSeason(number: entry.key, status: entry.value),
      ];

  group('plages', () {
    test('des saisons d’affilée font une plage, un trou en fait deux', () {
      expect(SeasonRanges.of([1]), [(from: 1, to: 1)]);
      expect(SeasonRanges.of([1, 2, 3]), [(from: 1, to: 3)]);
      expect(SeasonRanges.of([1, 2, 3, 5]), [
        (from: 1, to: 3),
        (from: 5, to: 5),
      ]);
      expect(SeasonRanges.of(const []), isEmpty);
    });

    test('le désordre et les doublons ne changent rien', () {
      expect(SeasonRanges.of([3, 1, 2, 2]), [(from: 1, to: 3)]);
    });

    test('la saison 0 ne prolonge pas la première', () {
      expect(SeasonRanges.of([0, 1, 2, 3]), [(from: 1, to: 3)]);
      expect(SeasonRanges.of([0]), isEmpty);
    });
  });

  group('en toutes lettres', () {
    test('une saison, une suite, une liste à trous', () {
      expect(SeasonRanges.label([4]), 'Saison 4');
      expect(SeasonRanges.label([1, 2, 3, 4, 5, 6, 7, 8]), 'Saisons 1 à 8');
      expect(SeasonRanges.label([1, 2, 3, 5]), 'Saisons 1 à 3, 5');
      expect(SeasonRanges.label([1, 3, 5]), 'Saisons 1, 3, 5');
    });

    test('deux saisons d’affilée se nomment, elles ne se bornent pas', () {
      expect(SeasonRanges.label([1, 2]), 'Saisons 1, 2');
      expect(SeasonRanges.label([1, 2, 7, 8, 9]), 'Saisons 1, 2, 7 à 9');
    });

    test('la saison 0 se dit par son nom, en dernier', () {
      expect(SeasonRanges.label([0]), 'Épisodes spéciaux');
      expect(SeasonRanges.label([0, 1]), 'Saison 1, épisodes spéciaux');
      expect(SeasonRanges.label([0, 1, 2, 3]),
          'Saisons 1 à 3, épisodes spéciaux');
    });

    test('aucune saison ne dit rien', () {
      expect(SeasonRanges.label(const []), '');
    });
  });

  test('une pastille dit les mêmes plages, en court', () {
    expect(SeasonRanges.short([1]), 'S1');
    expect(SeasonRanges.short([1, 2]), 'S1, S2');
    expect(SeasonRanges.short([3, 4, 5]), 'S3 à S5');
    expect(SeasonRanges.short([1, 2, 3, 5]), 'S1 à S3, S5');
    expect(SeasonRanges.short([0, 1, 2, 3]), 'S1 à S3, S0');
    expect(SeasonRanges.short([0]), 'S0');
  });

  group('groupes par état', () {
    test('une pastille par état, le plus avancé d’abord', () {
      final groups = SeasonRanges.groups(seasons({
        1: MyRequestStatus.partial,
        2: MyRequestStatus.processing,
        for (var n = 3; n <= 23; n++) n: MyRequestStatus.approved,
      }));
      expect(groups.map(SeasonRanges.pill), [
        'S1 · Partielle',
        'S2 · En cours',
        'S3 à S23 · Approuvées',
      ]);
      expect(groups.map(SeasonRanges.detail), [
        'Saison 1 : Partielle',
        'Saison 2 : En cours',
        'Saisons 3 à 23 : Approuvées',
      ]);
    });

    test('des états mêlés se regroupent, même à trous', () {
      final groups = SeasonRanges.groups(seasons({
        1: MyRequestStatus.declined,
        2: MyRequestStatus.available,
        3: MyRequestStatus.pending,
        4: MyRequestStatus.available,
        5: MyRequestStatus.declined,
        6: MyRequestStatus.pending,
      }));
      expect(groups.map(SeasonRanges.pill), [
        'S2, S4 · Disponibles',
        'S3, S6 · En attente',
        'S1, S5 · Refusées',
      ]);
    });

    test('les épisodes spéciaux gardent leur place à côté des saisons', () {
      final groups = SeasonRanges.groups(seasons({
        0: MyRequestStatus.approved,
        1: MyRequestStatus.available,
      }));
      expect(groups.map(SeasonRanges.pill),
          ['S1 · Disponible', 'S0 · Approuvée']);
      expect(groups.map(SeasonRanges.detail),
          ['Saison 1 : Disponible', 'Saison 0 : Approuvée']);
    });

    test('une saison refusée puis redemandée ne compte qu’une fois', () {
      final groups = SeasonRanges.groups(const [
        MyRequestSeason(number: 1, status: MyRequestStatus.available),
        MyRequestSeason(number: 2, status: MyRequestStatus.declined),
        MyRequestSeason(number: 2, status: MyRequestStatus.approved),
      ]);
      expect(groups.map(SeasonRanges.pill),
          ['S1 · Disponible', 'S2 · Approuvée']);
    });

    test('« +N » compte les saisons, pas les pastilles', () {
      final groups = SeasonRanges.groups(seasons({
        1: MyRequestStatus.partial,
        2: MyRequestStatus.processing,
        for (var n = 3; n <= 23; n++) n: MyRequestStatus.approved,
      }));
      expect(SeasonRanges.countFrom(groups, 1), 22);
      expect(SeasonRanges.countFrom(groups, 2), 21);
      expect(SeasonRanges.countFrom(groups, 3), 0);
    });

    test('sans saison, aucun groupe', () {
      expect(SeasonRanges.groups(const []), isEmpty);
    });
  });
}
