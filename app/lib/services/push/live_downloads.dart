import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onyx_push/onyx_push.dart';

import '../../l10n/tr.dart';
import '../../models/server_notice.dart';
import '../../utils/app_platform.dart';
import '../api_client.dart';
import '../notices/server_bell_feed.dart';

/// Les téléchargements suivis sur l'écran verrouillé et dans la Dynamic Island
/// d'un iPhone : une seule carte pour tous (ADR
/// 2026-12-30-fytroz-une-seule-carte-en-direct-pour-toutes-les-demandes).
///
/// App ouverte, c'est elle qui lance la carte dès que la cloche dit qu'une
/// demande se télécharge, puis donne son adresse au serveur, qui la fait avancer.
/// App fermée, le serveur la lance lui-même et le natif s'en occupe
/// (`LiveActivities.watch`, ADR
/// 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app) ; à l'ouverture,
/// on retrouve la même.
class LiveDownloads {
  LiveDownloads(this._api, this._feed, {OnyxPush bridge = const OnyxPush()})
      : _bridge = bridge;

  final ApiClient _api;
  final ServerBellFeed _feed;
  final OnyxPush _bridge;

  /// Une demande vient de finir : sa carte dit « Disponible », et le serveur la
  /// range lui-même.
  static const Duration _farewell = Duration(minutes: 2);

  bool _working = false;
  bool _again = false;

  static LiveDownloads? _instance;

  /// À appeler une fois au démarrage. Ne fait rien ailleurs que sur iPhone.
  static void start(ApiClient api) {
    if (!AppPlatform.isIOS || _instance != null) return;
    _instance = LiveDownloads(api, ServerBellFeed.instance)..follow();
  }

  void follow() {
    _feed.addListener(() => unawaited(sync()));
    unawaited(sync());
  }

  /// L'étape d'une demande qui se télécharge, telle que le serveur la nomme
  /// ensuite (`liveState`, server/handlers/notices.go). Null : rien à suivre.
  static String? stepOf(ServerNotice notice) => switch (notice.kind) {
        'request_progress' => 'download',
        'request_stalled' => 'stalled',
        'request_importing' => 'import',
        _ => null,
      };

  /// Ce qu'écrit la carte pour chaque étape. Le natif garde ces mots pour
  /// l'extension qui la dessine (`LiveShelf.saveWords`).
  static Map<String, String> words() => {
        'download': tr('Téléchargement'),
        'stalled': tr('Téléchargement'),
        'import': tr('Rangement'),
        'ready': tr('Disponible'),
        'failed': tr('Échec'),
        'arrival': tr('Prêt vers'),
        'estimate': tr('Calcul de l’heure de fin'),
        'blocked': tr('Bloqué pour l’instant'),
        'almost': tr('Presque prêt'),
        'watch': tr('Prêt à regarder'),
        'error': tr('Le téléchargement a échoué'),
        'stale': tr('En attente de nouvelles du serveur'),
        'more': tr('et {0} de plus', ['{0}']),
      };

  Future<void> sync() async {
    // La cloche change à chaque lecture : un passage à la fois, et un dernier
    // pour ce qui a bougé entre-temps.
    if (_working) {
      _again = true;
      return;
    }
    _working = true;
    try {
      do {
        _again = false;
        await _pass();
      } while (_again);
    } on Object catch (error) {
      // Hors ligne, relais ancien ou activités refusées : la notification
      // ordinaire dit la même chose.
      debugPrint('LiveDownloads: ${error.runtimeType}');
    } finally {
      _working = false;
    }
  }

  Future<void> _pass() async {
    final account = _api.accountId;
    if (account == null || !_feed.supported) return;
    final downloads = [
      for (final notice in _feed.items)
        if (stepOf(notice) case final step? when notice.thread.isNotEmpty)
          LiveDownload(
            thread: notice.thread,
            title:
                notice.mediaTitle.isEmpty ? notice.title : notice.mediaTitle,
            poster: notice.posterUrl,
            backdrop: notice.backdropUrl,
            steps: [
              for (final step in notice.steps)
                (step.label, step.at.isEmpty ? null : step.at),
            ],
            progress: notice.progress ?? (step == 'import' ? 100 : 0),
            step: step,
          ),
    ];
    if (downloads.isEmpty) {
      if (!_justFinished()) await _bridge.clearLive(account);
      return;
    }
    // Un serveur d'avant suit chaque demande à part : il ne saurait pas faire
    // avancer cette carte.
    if (!await _api.supportsLiveDownloads()) return;
    final endpoint =
        await _bridge.startLive(account: account, downloads: downloads);
    if (endpoint == null) return;
    await _api.saveLiveActivity(account, endpoint: endpoint);
  }

  bool _justFinished() {
    final since = DateTime.now().subtract(_farewell);
    return _feed.items.any((notice) =>
        const {'request_ready', 'request_failed'}.contains(notice.kind) &&
        notice.at.isAfter(since));
  }
}
