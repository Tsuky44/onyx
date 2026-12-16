import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/models/request_progress.dart';
import 'package:onyx/models/request_transfer.dart';
import 'package:onyx/providers/media_requests_provider.dart';
import 'package:onyx/screens/requests/request_stage.dart';
import 'package:onyx/screens/requests/request_transfer_words.dart';
import 'package:onyx/screens/requests/widgets/request_episode_group.dart';
import 'package:onyx/screens/requests/widgets/request_journey_track.dart';
import 'package:onyx/screens/requests/widgets/request_progress_panel.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';

/// Le suivi par release : ce que MediaHub lit chez sorraa de chaque release
/// arrive jusqu'à la fiche, sur le parcours demandé, téléchargement, import,
/// disponible.
///
/// L'exemple lu ici est celui du contrat de MediaHub
/// (`contract/mediahub/progress.json`), que le serveur relaie sans y toucher
/// (`TestMediaHubContractProgressRelaysEachReleaseUntouched`) : une release
/// qui s'importe, une autre qui se télécharge, une troisième arrivée depuis
/// peu.
RequestProgress _example() {
  final file = File('../contract/mediahub/progress.json');
  return RequestProgress.fromJson(
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
}

/// La release arrivée de l'exemple, seule : plus rien n'est en route.
RequestProgress _arrived() => RequestProgress(finished: _example().finished);

class _Api extends ApiClient {
  _Api(this.progress, {this.access = RequestAccess.basic});

  final RequestProgress? progress;
  final RequestAccess access;

  /// Les imports qu'on a demandé de relancer.
  final retried = <int>[];

  @override
  Future<RequestProgress?> getRequestProgress(
    int tmdbId,
    RequestMediaType mediaType,
  ) async =>
      progress;

  @override
  Future<RequestAccess> getRequestAccess() async => access;

  @override
  Future<void> retryRequestImport(int transferId) async {
    retried.add(transferId);
  }
}

Future<_Api> _pumpPanel(
  WidgetTester tester,
  RequestProgress? progress, {
  Size size = const Size(1000, 900),
  bool available = false,
  String? waitingMessage,
  RequestAccess access = RequestAccess.basic,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Api(progress, access: access);
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<ApiClient>.value(value: api),
      ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RequestProgressPanel(
            tmdbId: 1399,
            mediaType: RequestMediaType.tv,
            available: available,
            waitingMessage: waitingMessage,
          ),
        ),
      ),
    ),
  ));
  // La première lecture part à l'ouverture : on la laisse revenir.
  await tester.pump();
  return api;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUp(NoticeBench.reset);

  test('le suivi lit chaque release telle que MediaHub l’écrit', () {
    final progress = _example();
    expect(progress.isEmpty, isFalse);
    expect(progress.transfers, hasLength(2));

    final importing = progress.transfers.first;
    expect(importing.step, RequestTransferStep.importing);
    expect(importing.state, RequestTransferState.active);
    expect(importing.stage, 'importing');
    expect(importing.progress, 37.5);
    expect((importing.season, importing.episode), (1, 1));
    expect(importing.importJob?.current, 'Show - S01E01.mkv');
    expect(importing.importJob?.currentProgress, 40.2);
    expect(importing.importJob?.speed, 94371840);
    expect(importing.importJob?.step, 'copying');

    final downloading = progress.transfers.last;
    expect(downloading.step, RequestTransferStep.downloading);
    expect(downloading.progress, 42.5);
    expect(downloading.importJob, isNull);
    expect(downloading.download.etaSeconds, 236);
    expect(downloading.download.seeds, 14);
    expect(downloading.download.client, 'qBittorrent');
    expect(downloading.download.lastActivityAt, isNotNull);
  });

  test('un état ou une étape inconnus ne cassent pas le parcours', () {
    final transfer = RequestTransfer.fromJson({
      'id': 9,
      'releaseName': 'Film.2026',
      'stage': 'étape-de-demain',
      'step': 'import',
      'state': 'état-de-demain',
      'progress': 250,
      'download': 'pas un objet',
    });
    expect(transfer.step, RequestTransferStep.importing);
    expect(transfer.state, RequestTransferState.active);
    // Un pourcentage hors bornes ne casse pas la barre.
    expect(transfer.progress, 100);
    expect(transfer.download.size, 0);
    expect(RequestTransferWords.of(transfer).label, 'Import en cours');
    expect(RequestTransferWords.unit(transfer), isNull);
  });

  test('une release dit où elle en est, ses chiffres et son fichier en cours',
      () {
    final progress = _example();

    final importing = progress.transfers.first;
    final copy = RequestTransferWords.of(importing);
    expect(RequestTransferWords.unit(importing), 'S01E01');
    expect(copy.label, 'Copie');
    expect(copy.details.first, '38 %');
    expect(copy.details, contains('0 sur 2 fichiers copiés'));
    expect(copy.details, contains('28 s restant'));
    expect(copy.note, 'Copie de Show - S01E01.mkv (40 %)');

    final downloading = progress.transfers.last;
    final download = RequestTransferWords.of(downloading);
    expect(RequestTransferWords.unit(downloading), 'S01E02');
    expect(download.label, 'Téléchargement');
    expect(download.details.first, '43 %');
    expect(download.details, contains('3 min restant'));
    expect(download.details.last, '14 sources');
    expect(download.note, isNull);
    expect(RequestTransferWords.origin(downloading),
        'Indexeur A • qBittorrent • torrent');
  });

  test('un téléchargement bloqué dit depuis quand et pourquoi', () {
    final now = DateTime.utc(2026, 11, 30, 20, 15);
    final stalled = RequestTransfer.fromJson({
      'id': 5,
      'releaseName': 'Show.S01E03',
      'stage': 'stalled',
      'step': 'download',
      'state': 'stuck',
      'progress': 12,
      'download': {
        'progress': 12,
        'seeds': 0,
        'swarmSeeds': 0,
        'lastActivityAt': '2026-11-30T20:00:00Z',
      },
    });
    final words = RequestTransferWords.of(stalled, now: now);
    expect(words.label, 'Bloqué');
    expect(words.details, ['12 %', 'rien reçu depuis 15 min', 'aucune source']);

    final failed = RequestTransfer.fromJson({
      'id': 6,
      'releaseName': 'Show.S01E04',
      'stage': 'import_failed',
      'step': 'import',
      'state': 'failed',
      'progress': 0,
      'message': 'Dossier introuvable',
    });
    expect(RequestTransferWords.of(failed).label, 'Import échoué');
    expect(RequestTransferWords.of(failed).note, 'Dossier introuvable');
    expect([
      for (final step
          in RequestTimeline.transferSteps(failed.step, failed.state))
        step.state
    ], [
      RequestStepState.done,
      RequestStepState.done,
      RequestStepState.failed,
      RequestStepState.todo
    ]);
  });

  testWidgets('une release seule a sa carte, sur son parcours', (tester) async {
    await _pumpPanel(
        tester, RequestProgress(transfers: [_example().transfers.first]));

    expect(find.byType(RequestEpisodeGroup), findsNothing);
    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.text('S01E01'), findsOneWidget);
    // Le parcours nomme ses quatre étapes sur un écran large.
    expect(find.text('Demandé'), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : Copie'), findsOneWidget);
    expect(find.text('Copie de Show - S01E01.mkv (40 %)'), findsOneWidget);
    expect(find.text('Indexeur A • qBittorrent • torrent'), findsOneWidget);
  });

  testWidgets(
      'une série prise épisode par épisode tient en un bloc, qui se déplie '
      'sur chaque épisode', (tester) async {
    // L'exemple : S01E01 s'importe, S01E02 se télécharge, S01E03 est arrivé.
    await _pumpPanel(tester, _example());

    expect(find.byType(RequestEpisodeGroup), findsOneWidget);
    expect(find.byType(RequestJourneyTrack), findsNothing,
        reason: 'plus une carte par épisode');
    expect(find.text('Saison 1 · 3 épisodes'), findsOneWidget);
    expect(find.text('1 sur 3 arrivés'), findsOneWidget);
    expect(find.text('1 en téléchargement • 1 en import • 1 arrivé'),
        findsOneWidget);
    // Replié : les épisodes ne se lisent pas encore.
    expect(find.text('S01E01'), findsNothing);

    await tester.tap(find.text('Saison 1 · 3 épisodes'));
    await tester.pumpAndSettle();
    final units = ['S01E01', 'S01E02', 'S01E03'];
    for (final unit in units) {
      expect(find.text(unit), findsOneWidget);
    }
    // Dans l'ordre des épisodes, pas dans celui de leur arrivée.
    final tops = [
      for (final unit in units) tester.getTopLeft(find.text(unit)).dy
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.bySemanticsLabel('S01E01 : Copie'), findsOneWidget);
    expect(find.bySemanticsLabel('S01E02 : Téléchargement'), findsOneWidget);
    expect(find.bySemanticsLabel('S01E03 : Importé'), findsOneWidget);
    expect(find.text('Copie de Show - S01E01.mkv (40 %)'), findsOneWidget);

    await tester.tap(find.text('Saison 1 · 3 épisodes'));
    await tester.pumpAndSettle();
    expect(find.text('S01E01'), findsNothing);
  });

  testWidgets('le bloc reste déplié d’un sondage à l’autre', (tester) async {
    await _pumpPanel(tester, _example());
    await tester.tap(find.text('Saison 1 · 3 épisodes'));
    await tester.pumpAndSettle();

    // Un import tourne : la relecture part toutes les deux secondes.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('S01E02'), findsOneWidget);
  });

  testWidgets('sur un téléphone, le bloc et ses épisodes tiennent',
      (tester) async {
    await _pumpPanel(tester, _example(), size: const Size(360, 800));

    await tester.tap(find.text('Saison 1 · 3 épisodes'));
    await tester.pumpAndSettle();
    expect(find.text('S01E03'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'un compagnon qui ne détaille pas ses releases garde le même parcours',
      (tester) async {
    await _pumpPanel(
      tester,
      RequestProgress.fromJson({
        'active': true,
        'download': {
          'progress': 62,
          'timeleft': '4m',
          'speed': '3 MB/s',
          'sizeLeft': '600 MB',
          'releaseTitle': 'Matrix.1999.1080p',
        },
        'imports': [],
      }),
    );

    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.text('Matrix.1999.1080p'), findsOneWidget);
    expect(
        find.text('62 % • 3 MB/s • reste 600 MB • 4m restant'), findsOneWidget);
  });

  testWidgets('rien en route : la fiche ne dessine rien', (tester) async {
    await _pumpPanel(tester, null);
    expect(find.byType(RequestJourneyTrack), findsNothing);
  });

  test('une release arrivée dit le temps mis à chaque étape, et en tout', () {
    final finished = _example().finished.single;
    expect((finished.season, finished.episode), (1, 3));
    expect(finished.importedAt, isNotNull);
    // Demandée à 20:04:48, prise à 20:05:00, téléchargée à 20:06:32,
    // importée à 20:06:46.
    expect(RequestTransferWords.recap(finished), [
      'Attente 12 s',
      'Téléchargement 1 min 32 s',
      'Import 14 s',
      'Total 1 min 58 s',
    ]);
    expect(RequestTransferWords.unitLabel(finished.season, finished.episode),
        'S01E03');
    expect(RequestTransferWords.exactSpan(3725), '1h 2min');
    expect(RequestTransferWords.exactSpan(120), '2 min');

    // La fin du téléchargement n'a pas été vue passer : téléchargement et
    // import sont dits ensemble.
    const unseen = RequestFinishedTransfer(
      id: 1,
      releaseName: 'Film.2026',
      recap: RequestTransferRecap(transferSeconds: 106, totalSeconds: 106),
    );
    expect(RequestTransferWords.recap(unseen),
        ['Téléchargement et import 1 min 46 s', 'Total 1 min 46 s']);
  });

  testWidgets(
      'une release arrivée reste affichée, étapes franchies, avec son récap',
      (tester) async {
    await _pumpPanel(tester, _arrived(), available: true);

    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : Disponible'), findsOneWidget);
    expect(
        find.text('Attente 12 s • Téléchargement 1 min 32 s • Import 14 s • '
            'Total 1 min 58 s'),
        findsOneWidget);
  });

  testWidgets(
      'tant qu’Onyx n’a pas le fichier, la dernière étape n’est pas franchie',
      (tester) async {
    // L'import de l'exemple date de plus de dix minutes : la carte ne dit
    // pas « Disponible » pour un titre que la bibliothèque n'a pas.
    await _pumpPanel(tester, _arrived());

    expect(find.bySemanticsLabel('Étape : Disponible'), findsNothing);
    expect(find.bySemanticsLabel('Étape : Importé'), findsOneWidget);
    expect(
        find.text('Onyx ne voit pas encore le fichier dans sa bibliothèque.'),
        findsOneWidget);
  });

  testWidgets(
      'sans rien en route, la raison d’attente s’écrit sous un parcours '
      'arrêté avant « Téléchargement »', (tester) async {
    await _pumpPanel(tester, null,
        waitingMessage: 'release non disponible au téléchargement');

    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : En attente'), findsOneWidget);
    expect(
        find.text('Release non disponible au téléchargement'), findsOneWidget);
    final track =
        tester.widget<RequestJourneyTrack>(find.byType(RequestJourneyTrack));
    expect([
      for (final step in track.steps) step.state
    ], [
      RequestStepState.done,
      RequestStepState.awaited,
      RequestStepState.todo,
      RequestStepState.todo
    ]);
  });

  testWidgets('un compagnon d’avant ne double plus la carte d’un import échoué',
      (tester) async {
    // Ce qu'un MediaHub d'avant le suivi par release rend pendant un import :
    // un téléchargement « 100 % » sans titre, et l'import lui-même.
    await _pumpPanel(
      tester,
      RequestProgress.fromJson({
        'active': true,
        'download': {'progress': 100},
        'imports': [
          {
            'releaseName': 'Evil.Dead.Burn.2026.2160p',
            'progress': 0,
            'files': 1,
            'filesDone': 0,
            'size': '30.38 GB',
            'sizeDone': 'NaN undefined',
            'failed': true,
            'message': 'the import failed',
          },
        ],
      }),
    );

    expect(find.byType(RequestJourneyTrack), findsOneWidget);
    expect(find.bySemanticsLabel('Étape : Import échoué'), findsOneWidget);
    expect(find.textContaining('NaN'), findsNothing);
    expect(
        find.text('0 % • 0 sur 1 fichiers copiés • 30.38 GB'), findsOneWidget);
  });

  group('relancer un import échoué', () {
    RequestProgress failedImport() => RequestProgress.fromJson({
          'transfers': [
            {
              'id': 812,
              'releaseName': 'Evil.Dead.Burn.2026.2160p',
              'stage': 'import_failed',
              'step': 'import',
              'state': 'failed',
              'progress': 0,
              'message': 'the import failed',
            },
          ],
        });

    testWidgets('qui règle le serveur relance l’import depuis la carte',
        (tester) async {
      final api = await _pumpPanel(
        tester,
        failedImport(),
        access: const RequestAccess(
          service: 'mediahub',
          linked: true,
          canRequest: true,
          canReadAll: true,
          canModerate: true,
          canDelete: true,
          canRetryImport: true,
        ),
      );
      // Les droits du compte se lisent après le suivi.
      await tester.pump();

      await tester.tap(find.text('Relancer l’import'));
      await tester.pump();
      expect(api.retried, [812]);
      expect(NoticeBench.message, 'Import relancé.');
    });

    testWidgets('dans le bloc d’une série, l’épisode garde son bouton',
        (tester) async {
      RequestProgress episodes() => RequestProgress.fromJson({
            'transfers': [
              for (final (id, episode) in [(901, 1), (902, 2)])
                {
                  'id': id,
                  'releaseName': 'Show.S01E0$episode',
                  'season': 1,
                  'episode': episode,
                  'stage': 'import_failed',
                  'step': 'import',
                  'state': 'failed',
                  'progress': 0,
                  'message': 'the import failed',
                },
            ],
          });
      final api = await _pumpPanel(
        tester,
        episodes(),
        access: const RequestAccess(
          service: 'mediahub',
          linked: true,
          canRequest: true,
          canReadAll: true,
          canModerate: true,
          canDelete: true,
          canRetryImport: true,
        ),
      );
      await tester.pump();
      expect(find.text('2 en échec'), findsOneWidget);

      await tester.tap(find.text('Saison 1 · 2 épisodes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Relancer l’import').last);
      await tester.pump();
      expect(api.retried, [902]);
    });

    testWidgets('les autres comptes n’ont pas le bouton', (tester) async {
      await _pumpPanel(tester, failedImport());
      await tester.pump();

      expect(find.text('the import failed'), findsOneWidget);
      expect(find.text('Relancer l’import'), findsNothing);
    });
  });

  testWidgets(
      'quand tout est arrivé, les cartes s’effacent et la fiche est prévenue',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Une release s'importe, l'autre se télécharge ; à la lecture suivante,
    // tout est dans la bibliothèque.
    final api = _ScriptedApi([_example(), null]);
    var changes = 0;
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(create: (_) => MediaRequestsProvider(api)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RequestProgressPanel(
              tmdbId: 1399,
              mediaType: RequestMediaType.tv,
              onChanged: () => changes++,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(RequestEpisodeGroup), findsOneWidget);
    expect(changes, 0, reason: 'la première lecture ne change rien');

    // Un import tourne : la fiche relit de près, toutes les 2 secondes.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(api.reads, 2);
    expect(find.byType(RequestEpisodeGroup), findsNothing);
    expect(changes, 1, reason: 'la fiche relit son statut et son bouton');

    // Le compagnon met quelques secondes à dire « disponible » : la fiche est
    // encore prévenue au sondage suivant.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(changes, 2);
  });
}

/// Rend une réponse par lecture, puis la dernière indéfiniment.
class _ScriptedApi extends ApiClient {
  _ScriptedApi(this.answers);

  final List<RequestProgress?> answers;
  int reads = 0;

  @override
  Future<RequestProgress?> getRequestProgress(
    int tmdbId,
    RequestMediaType mediaType,
  ) async {
    final answer = answers[reads < answers.length ? reads : answers.length - 1];
    reads++;
    return answer;
  }
}
