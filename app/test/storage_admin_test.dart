import 'dart:convert';
import 'dart:io' show File;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_browser.dart';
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

  // Les fichiers de contract/ sont ce que le serveur écrit vraiment
  // (server/handlers/contract_test.go) : une clé renommée d'un côté se voit ici.
  group('le contrat avec le serveur', () {
    Map<String, dynamic> contract(String name) =>
        jsonDecode(File('../contract/$name.json').readAsStringSync())
            as Map<String, dynamic>;

    test('la liste', () {
      final list = StorageList.fromJson(contract('admin_storage'));
      expect(list.requestsAvailable, isTrue);
      expect(list.trackingChoice, isTrue);
      expect(list.deletionBlocked, 'deletion_blocked-value');
      final item = list.items.single;
      expect(item.id, greaterThan(0));
      expect(item.isShow, isTrue);
      expect(item.title, 'title-value');
      expect(item.tmdbId, greaterThan(0));
      expect(item.path, 'path-value');
      expect(item.size, greaterThan(0));
      expect(item.episodeCount, greaterThan(0));
      expect(item.posterUrl, 'poster_url-value');
      expect(item.addedAt, DateTime.utc(2026, 1, 2, 3, 4, 5).toLocal());
      expect(item.lastPlayedAt, DateTime.utc(2026, 1, 3, 3, 4, 5).toLocal());
      expect(item.playingBy, ['playing_by-value']);
      expect(item.releaseDate, '2017-12-01');
      expect(item.durationSeconds, greaterThan(0));
      expect(item.seasonCount, greaterThan(0));
      expect(item.seenByRequesters, isTrue);
      expect(list.space!.totalBytes, greaterThan(0));
      expect(list.space!.freeBytes, greaterThan(0));
      final request = item.requests.single;
      expect(request.requester, 'requester-value');
      expect(request.status, 'available');
      expect(request.seasons, hasLength(1));
      expect(request.requestedAt, DateTime.utc(2026, 1, 1, 3, 4, 5).toLocal());
    });

    test('une suppression réussie', () {
      final report =
          StorageDeleteReport.fromJson(contract('admin_storage_delete'));
      expect(report.filesRemoved, greaterThan(0));
      expect(report.bytesFreed, greaterThan(0));
      expect(report.mediaHub!.manager, 'sorraa');
      expect(report.mediaHub!.managerRemoved, isTrue);
      expect(report.mediaHub!.requestsRemoved, greaterThan(0));
    });

    test('une suppression dont l’issue est inconnue', () {
      final options = RequestOptions(path: '/api/admin/storage/1');
      final error = DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
          requestOptions: options,
          statusCode: 424,
          data: contract('admin_storage_failed'),
        ),
      );
      expect(storageDeleteError(error), 'error-value');
      expect(storageDeleteUncertain(error), isTrue);
    });
  });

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

    test('dit pourquoi rien ne pourra être supprimé', () {
      final list = StorageList.fromJson({
        'items': <Object?>[],
        'deletion_blocked': 'Mettez MediaHub à jour.',
      });
      expect(list.deletionBlocked, 'Mettez MediaHub à jour.');
    });

    test('d’un serveur plus ancien se lit sans les champs ajoutés', () {
      final list = StorageList.fromJson({
        'items': [
          {'id': 1, 'type': 'movie', 'title': 'Heat', 'size': 1},
        ],
      });
      expect(list.trackingChoice, isFalse);
      expect(list.deletionBlocked, isEmpty);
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

    test('une réponse qui n’est pas un rapport n’est pas une réussite',
        () async {
      final api = ApiClient(
        httpClient: Dio()
          ..httpClientAdapter = Adapter((options) => ResponseBody.fromString(
                jsonEncode({'status': 'ok'}),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              )),
      );
      await expectLater(
        api.deleteAdminStorage(7),
        throwsA(predicate<Object>(storageDeleteUncertain)),
      );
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

    test('un serveur qui ne sait pas si le titre est parti n’a pas échoué', () {
      DioException refusal(Object body) {
        final options = RequestOptions(path: '/api/admin/storage/1');
        return DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response<Object?>(
              requestOptions: options, statusCode: 424, data: body),
        );
      }

      final lost = refusal(
          {'error': 'MediaHub n’a pas répondu à temps.', 'uncertain': true});
      expect(storageDeleteUncertain(lost), isTrue);
      expect(storageDeleteError(lost), 'MediaHub n’a pas répondu à temps.');
      for (final certain in [
        refusal({'error': 'sorraa refuse.'}),
        refusal({'error': 'sorraa refuse.', 'uncertain': false}),
      ]) {
        expect(storageDeleteUncertain(certain), isFalse);
        expect(storageDeleteError(certain), 'sorraa refuse.');
      }
    });

    test('un serveur d’avant, qui répond 502 à tout, dit sa raison et le doute',
        () {
      final options = RequestOptions(path: '/api/admin/storage/1');
      final error = DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(
            requestOptions: options,
            statusCode: 502,
            data: {'error': 'MediaHub ne répond pas.'}),
      );
      expect(storageDeleteError(error), 'MediaHub ne répond pas.');
      expect(storageDeleteUncertain(error), isTrue);
    });

    // Le code, ce que l'app doit en dire, et si le titre a pu partir.
    for (final (status, says, uncertain) in [
      (502, 'Un proxy a répondu 502 à la place du serveur', true),
      (504, 'Un proxy a répondu 504 à la place du serveur', true),
      (500, 'Un proxy a répondu 500 à la place du serveur', true),
      (503, 'Un proxy a répondu 503 à la place du serveur', true),
      (520, 'Un proxy a répondu 520 à la place du serveur', true),
      (522, 'Un proxy a répondu 522 à la place du serveur', true),
      (524, 'Un proxy a répondu 524 à la place du serveur', true),
      (408, 'Un proxy a répondu 408 à la place du serveur', true),
      (521, 'n’arrive pas à le joindre (code 521)', false),
      (523, 'n’arrive pas à le joindre (code 523)', false),
      (525, 'n’arrive pas à le joindre (code 525)', false),
      (526, 'n’arrive pas à le joindre (code 526)', false),
      (530, 'n’arrive pas à le joindre (code 530)', false),
      (403, 'refusée sans explication (code 403)', false),
      (405, 'refusée sans explication (code 405)', false),
      (429, 'refusée sans explication (code 429)', false),
      (404, 'Ce serveur est trop ancien', false),
    ]) {
      test('une réponse $status qui n’est pas du serveur dit ce qu’on en sait',
          () {
        for (final body in <Object?>[
          '<html>une page</html>',
          null,
          // Cloudflare peut répondre en JSON, sans la phrase du serveur ; une
          // passerelle met parfois un objet à sa place.
          {'status': status, 'title': 'Error'},
          {
            'error': {'code': status},
          },
        ]) {
          final options = RequestOptions(path: '/api/admin/storage/1');
          final error = DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<Object?>(
                requestOptions: options, statusCode: status, data: body),
          );
          final text = storageDeleteError(error);
          expect(text, contains(says), reason: '$body');
          expect(storageDeleteUncertain(error), uncertain, reason: '$body');
          if (uncertain) {
            expect(text, isNot(contains('rien n’a été supprimé')),
                reason: 'le titre est peut-être parti');
            expect(text, contains('Actualisez'));
          }
        }
      });
    }

    test('« Ajouté » n’explique que les modes qu’il propose', () {
      expect(storageAddedHint(StorageDateMode.olderThan, 6),
          'Ajouté au serveur il y a plus de 6 mois');
      expect(storageAddedHint(StorageDateMode.within, 1),
          'Ajouté au cours des 1 derniers mois');
    });
  });

  group('un titre parmi les siens', () {
    const kind = StorageKindWeight(isShow: false, count: 10, bytes: 1000);
    const shows = StorageKindWeight(isShow: true, count: 10, bytes: 1000);

    test('se compare à la moyenne de son type', () {
      expect(storageWeightText(360, kind), '3,6 fois un film moyen');
      expect(storageWeightText(890, shows), '8,9 fois une série moyenne');
      expect(storageWeightText(105, kind), 'le poids d’un film moyen');
      expect(storageWeightText(40, kind), '40 % d’un film moyen');
      expect(
        storageWeightText(
            40, const StorageKindWeight(isShow: false, count: 1, bytes: 40)),
        isEmpty,
        reason: 'seul de son type, il est sa propre moyenne',
      );
    });

    test('se résume, et se tait chez un serveur d’avant', () {
      expect(
        storageSubtitle(const StorageItem(
            id: 1,
            isShow: false,
            title: 'Alien',
            size: 1,
            releaseDate: '1979-05-25',
            durationSeconds: 7020)),
        '1979 · 1 h 57',
      );
      expect(
        storageSubtitle(const StorageItem(
            id: 1,
            isShow: true,
            title: 'Dark',
            size: 1,
            episodeCount: 26,
            seasonCount: 3)),
        '3 saisons · 26 épisodes',
      );
      const old = StorageItem(id: 1, isShow: false, title: 'Alien', size: 1);
      expect(storageSubtitle(old), isEmpty);
      expect(StorageList.fromJson(const {'items': <Object>[]}).space, isNull);
    });
  });
}
