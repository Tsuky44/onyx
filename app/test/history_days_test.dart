import 'package:flutter_test/flutter_test.dart';

import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/widgets/admin/history_days.dart';
import 'package:onyx/screens/settings/widgets/admin/history_labels.dart';

PlaybackHistoryEntry _play(
  int id, {
  int userId = 1,
  String device = 'Salon',
  String title = '',
  String show = '',
  String code = '',
  DateTime? at,
  int watched = 600,
  int position = 300,
  int duration = 1000,
  bool active = false,
  bool hasError = false,
  int? buffering,
}) {
  final start = at ?? DateTime(2027, 1, 1, 12, 0);
  return PlaybackHistoryEntry(
    id: id,
    userId: userId,
    username: 'compte $userId',
    mediaId: id,
    mediaType: show.isEmpty ? 'movie' : 'episode',
    title: title.isEmpty ? 'Titre $id' : title,
    subtitle: code,
    showTitle: show,
    posterUrl: '',
    deviceName: device,
    client: '',
    playMethod: PlayMethod.direct,
    startedAt: start,
    endedAt: start.add(Duration(seconds: watched)),
    watchedSeconds: watched,
    positionSeconds: position,
    durationSeconds: duration,
    active: active,
    hasError: hasError,
    bufferingEvents: buffering,
  );
}

/// Ce que montre une journée : l'identifiant d'une lecture, ou la liste de
/// ceux d'une suite.
List<Object> _shape(HistoryDay day) => [
      for (final item in day.items)
        switch (item) {
          HistoryPlay(:final entry) => entry.id,
          HistoryRun(:final entries) => [for (final e in entries) e.id],
        },
    ];

void main() {
  test('trois épisodes d’affilée tiennent sur une ligne, pas deux', () {
    final days = groupHistoryByDay([
      _play(9, show: 'Bluey'),
      _play(8, show: 'Bluey'),
      _play(7, show: 'Bluey'),
      _play(6),
      _play(5, show: 'Severance'),
      _play(4, show: 'Severance'),
    ]);

    expect(_shape(days.single), [
      [9, 8, 7],
      6,
      5,
      4,
    ]);
  });

  test('une autre personne au même moment ne coupe pas la suite', () {
    final days = groupHistoryByDay([
      _play(9, show: 'Bluey'),
      _play(8, userId: 2, show: 'Severance'),
      _play(7, show: 'Bluey'),
      _play(6, userId: 2, show: 'Severance'),
      _play(5, show: 'Bluey'),
    ]);

    expect(_shape(days.single), [
      [9, 7, 5],
      8,
      6,
    ]);
  });

  test('un autre titre sur le même appareil coupe la suite', () {
    final days = groupHistoryByDay([
      _play(9, show: 'Bluey'),
      _play(8, show: 'Bluey'),
      _play(7),
      _play(6, show: 'Bluey'),
    ]);

    expect(_shape(days.single), [9, 8, 7, 6]);
  });

  test('un épisode repris compte des lectures, pas des épisodes', () {
    final run = HistoryRun([
      for (var id = 3; id > 0; id--) _play(id, show: 'Bluey', title: 'Plage'),
    ]);
    expect(run.label, '3 lectures d’affilée');
  });

  test('le dernier jour d’une page reste sans total tant qu’il en manque', () {
    final entries = [
      _play(3, at: DateTime(2027, 1, 2, 9)),
      _play(2, userId: 2, at: DateTime(2027, 1, 1, 22)),
      _play(1, at: DateTime(2027, 1, 1, 21)),
    ];

    expect(groupHistoryByDay(entries, hasMore: true).map((d) => d.complete),
        [true, false]);
    final last = groupHistoryByDay(entries).last;
    expect(last.complete, isTrue);
    expect(last.users, 2);
    expect(last.watchedSeconds, 1200);
  });

  test('hier reste hier au passage à l’heure d’été', () {
    expect(
        historyDayLabel(DateTime(2027, 3, 28), now: DateTime(2027, 3, 29, 8)),
        'Hier');
    expect(historyDayLabel(DateTime(2027, 1, 1), now: DateTime(2027, 1, 1, 8)),
        'Aujourd’hui');
  });

  test('une lecture dit comment elle a fini', () {
    expect(playOutcomeLabel(_play(1, position: 620)), 'Arrêté à 62 %');
    expect(playOutcomeLabel(_play(1, position: 950)), 'Terminé');
    expect(playOutcomeLabel(_play(1, active: true)), 'En cours');
    expect(playOutcomeLabel(_play(1, watched: 4, hasError: true)), 'Échec');
    expect(playOutcomeLabel(_play(1, duration: 0)), isNull);
  });

  test('pas mesuré ne se dit pas fluide', () {
    expect(playQuality(_play(1)), isNull);
    expect(playQuality(_play(1, buffering: 0))!.label, 'Lecture fluide');
    expect(playQuality(_play(1, buffering: 1))!.label, '1 mise en tampon');
    expect(playQuality(_play(1, buffering: 3))!.label, '3 mises en tampon');
    expect(playQuality(_play(1, buffering: 3, hasError: true))!.label,
        'Erreur');
  });

  test('les filtres deviennent les paramètres du serveur', () {
    final now = DateTime(2027, 1, 7, 15);
    expect(const HistoryFilter(period: HistoryPeriod.all).toQuery(now: now),
        isEmpty);
    expect(
      const HistoryFilter(
        userId: 3,
        device: 'Salon',
        method: PlayMethod.transcode,
        query: ' dune ',
        issues: true,
      ).toQuery(now: now),
      {
        'user_id': 3,
        // Aujourd'hui compte dans les sept jours.
        'since': DateTime(2027, 1, 1).toUtc().toIso8601String(),
        'device': 'Salon',
        'method': 'transcode',
        'q': 'dune',
        'issues': 1,
      },
    );
  });
}
