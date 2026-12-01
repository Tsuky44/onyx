import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_delete.dart';
import 'package:onyx/screens/settings/storage/storage_filters.dart';
import 'package:onyx/screens/settings/storage/storage_texts.dart';
import 'package:onyx/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_doubles.dart';

// Le gestionnaire de stockage de l'administration (ADR-0115) : ce que le
// serveur envoie, ce que l'app lui demande, et ce qu'elle en écrit.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('la liste', () {
    test('se lit avec ses demandes et ses lectures en cours', () {
      final list = StorageList.fromJson({
        'requests_available': true,
        'tracking_choice': true,
        'items': [
          {
            'id': 4,
            'type': 'show',
            'title': 'Dark',
            'size': 3000,
            'episode_count': 2,
            'poster_url': '/p.jpg',
            'added_at': '2026-01-01T10:00:00Z',
            'playing_by': ['lea', 'max'],
            'requests': [
              {
                'requester': 'max',
                'status': 'partial',
                'requested_at': '2026-02-01T10:00:00Z',
                'seasons': [1, 2],
              },
              {
                'requester': 'lea',
                'status': 'pending',
                'requested_at': '2026-05-01T10:00:00Z',
              },
              {'requester': 'max', 'status': 'declined'},
            ],
          },
        ],
      });
      final dark = list.items.single;
      expect(list.requestsAvailable, isTrue);
      expect(list.trackingChoice, isTrue);
      expect(dark.isShow, isTrue);
      expect(dark.lastPlayedAt, isNull);
      expect(dark.requests.first.seasons, [1, 2]);
      expect(dark.requestedAt, DateTime.utc(2026, 5, 1, 10).toLocal(),
          reason: 'la date « Demandé » est la plus récente des demandes');
      expect(dark.requesters, ['max', 'lea']);
      expect(dark.isPlaying, isTrue);
    });

    test('d’un serveur plus ancien se lit sans les champs ajoutés', () {
      final list = StorageList.fromJson({
        'items': [
          {'id': 1, 'type': 'movie', 'title': 'Heat', 'size': 1},
        ],
      });
      expect(list.trackingChoice, isFalse);
      expect(list.items.single.isPlaying, isFalse);
      expect(list.items.single.requestedAt, isNull);
    });
  });

  test('le détail se lit avec la fiche et l’avancement par saison', () {
    final details = StorageDetails.fromJson({
      'id': 4,
      'type': 'show',
      'title': 'Dark',
      'overview': 'Un enfant disparaît.',
      'release_date': '2017-12-01',
      'duration': 3600,
      'path': '/media/Dark',
      'seasons': [
        {'id': 9, 'number': 1, 'title': '', 'size': 10, 'episode_count': 10},
      ],
      'viewers': [
        {
          'user_id': 2,
          'username': 'lea',
          'finished': false,
          'watched_episodes': 5,
          'total_episodes': 20,
          'seasons': [
            {'number': 1, 'total': 10, 'watched': 5},
            {'number': 2, 'total': 0, 'watched': 0},
          ],
        },
      ],
    });
    expect(details.overview, 'Un enfant disparaît.');
    expect(details.releaseDate, '2017-12-01');
    expect(details.durationSeconds, 3600);
    expect(storageSeasonName(details.seasons.single), 'Saison 1');

    final lea = details.viewers.single;
    expect(lea.fraction, 0.25);
    expect(lea.seasons.first.fraction, 0.5);
    expect(lea.seasons.last.fraction, 0, reason: 'une saison sans épisode');
  });

  test('un titre vu est plein, où que sa lecture se soit arrêtée', () {
    const viewer = StorageViewer(
      userId: 1,
      username: 'max',
      finished: true,
      positionSeconds: 10,
      durationSeconds: 7200,
    );
    expect(viewer.fraction, 1);
  });

  group('la suppression', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<RequestOptions> delete({required bool stopTracking}) async {
      late RequestOptions sent;
      final api = ApiClient(
        httpClient: Dio()
          ..httpClientAdapter = Adapter((options) {
            sent = options;
            return ResponseBody.fromString(
              jsonEncode({'files_removed': 1, 'bytes_freed': 2}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }),
      );
      await api.deleteAdminStorage(7, stopTracking: stopTracking);
      return sent;
    }

    test('arrête le suivi sans rien ajouter à l’adresse', () async {
      final sent = await delete(stopTracking: true);
      expect(sent.method, 'DELETE');
      expect(sent.uri.path, '/api/admin/storage/7');
      expect(sent.uri.query, isEmpty);
    });

    test('garde le suivi quand la case est décochée', () async {
      final sent = await delete(stopTracking: false);
      expect(sent.uri.query, 'stop_tracking=false');
    });

    test('laisse 90 s au serveur, que l’intercepteur ne lui reprend pas',
        () async {
      final sent = await delete(stopTracking: true);
      expect(sent.receiveTimeout, const Duration(seconds: 90));
    });
  });

  group('les textes', () {
    final now = DateTime(2026, 11, 12, 12);

    test('une date relative se lit comme dans MediaHub', () {
      String ago(Duration elapsed) =>
          storageAgo(now.subtract(elapsed), now: now);
      expect(ago(const Duration(seconds: 59)), 'à l’instant');
      expect(ago(const Duration(minutes: 5)), 'il y a 5 min');
      expect(ago(const Duration(hours: 3)), 'il y a 3 h');
      expect(ago(const Duration(days: 1)), 'hier');
      expect(ago(const Duration(days: 29)), 'il y a 29 jours');
      expect(ago(const Duration(days: 30)), 'il y a 1 mois');
      expect(ago(const Duration(days: 359)), 'il y a 11 mois');
      expect(ago(const Duration(days: 362)), 'il y a 1 an');
      expect(ago(const Duration(days: 800)), 'il y a 2 ans');
    });

    test('une ligne dit jamais, ou depuis quand et par qui', () {
      const bare = StorageItem(id: 1, isShow: false, title: 'Heat', size: 1);
      expect(storageWatchedText(bare), 'Jamais');
      expect(storageRequestedText(bare), '—');
      expect(storageRequestedSentence(bare), 'Jamais demandé');

      final asked = StorageItem(
        id: 1,
        isShow: false,
        title: 'Heat',
        size: 1,
        requests: [
          StorageRequest(
            requester: 'max',
            status: 'available',
            requestedAt: now.subtract(const Duration(days: 1)),
          ),
        ],
      );
      expect(storageRequestedSentence(asked, now: now), 'Demandé hier par max');
    });

    test('un titre en lecture nomme qui le regarde', () {
      StorageItem playing(List<String> names) => StorageItem(
          id: 1, isShow: false, title: 'Heat', size: 1, playingBy: names);
      expect(storagePlayingText(playing(const [])), isEmpty);
      expect(storagePlayingText(playing(['Léa'])),
          'Léa regarde ce contenu en ce moment');
      expect(storagePlayingText(playing(['Léa', 'Max'])),
          'Léa, Max regardent ce contenu en ce moment');
    });

    test('un compte sur une série dit à quel épisode il en est', () {
      final viewer = StorageViewer.fromJson({
        'user_id': 2,
        'username': 'lea',
        'finished': false,
        'watched_episodes': 7,
        'total_episodes': 20,
        'current_episode': {
          'season': 2,
          'episode': 4,
          'position_seconds': 720,
          'duration_seconds': 3000,
          'finished': false,
        },
      });
      expect(storageViewerText(viewer, show: true),
          'S2 · E4 à 12 min sur 50 min · 7/20 épisodes vus');
    });

    test('la suppression dit ce que MediaHub a retiré', () {
      final report = StorageDeleteReport.fromJson({
        'files_removed': 3,
        'bytes_freed': 0,
        'mediahub': {
          'manager': 'sorraa',
          'managerRemoved': true,
          'requestsRemoved': 2,
        },
      });
      expect(storageDeletedText(report),
          endsWith('libérés · retiré de sorraa · 2 demande(s) supprimée(s).'));
      expect(
          storageDeletedText(StorageDeleteReport.fromJson(
              {'files_removed': 1, 'bytes_freed': 0})),
          isNot(contains('sorraa')),
          reason: 'sans MediaHub, rien à annoncer de son côté');
    });

    test('un échec dit le message du serveur, sinon ce que l’app en sait', () {
      DioException failure(DioExceptionType type, {Object? body}) {
        final options = RequestOptions(path: '/api/admin/storage/1');
        return DioException(
          requestOptions: options,
          type: type,
          response: body == null
              ? null
              : Response<Object?>(
                  requestOptions: options, statusCode: 409, data: body),
        );
      }

      expect(
        storageDeleteError(failure(DioExceptionType.badResponse,
            body: {'error': 'Léa regarde ce contenu en ce moment'})),
        'Léa regarde ce contenu en ce moment',
      );
      expect(storageDeleteError(failure(DioExceptionType.receiveTimeout)),
          contains('se termine peut-être encore'));
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.unknown,
      ]) {
        expect(storageDeleteError(failure(type)),
            contains('se termine peut-être encore'),
            reason: 'coupée après l’envoi, la suppression a pu partir');
      }
      expect(storageDeleteError(failure(DioExceptionType.connectionTimeout)),
          'Le serveur ne répond pas.');
      expect(storageDeleteUncertain(failure(DioExceptionType.receiveTimeout)),
          isTrue);
      expect(storageDeleteUncertain(failure(DioExceptionType.connectionTimeout)),
          isFalse,
          reason: 'rien n’est parti');
      expect(
        storageDeleteUncertain(failure(DioExceptionType.badResponse,
            body: {'error': 'Sonarr ne répond pas.'})),
        isFalse,
        reason: 'le serveur a répondu : la suite peut partir',
      );
      expect(storageDeleteError(const StorageServerChanged()),
          contains('Le serveur actif a changé'));
      expect(storageDeleteError(StateError('x')), 'La suppression a échoué.');
    });

    test('« Ajouté » n’explique que les modes qu’il propose', () {
      expect(storageAddedHint(StorageDateMode.olderThan, 6),
          'Ajouté au serveur il y a plus de 6 mois');
      expect(storageAddedHint(StorageDateMode.within, 1),
          'Ajouté au cours des 1 derniers mois');
    });
  });
}
