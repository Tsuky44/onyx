import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onyx_push/onyx_push.dart';

import '../../l10n/tr.dart';
import '../../models/server_notice.dart';
import '../../utils/app_platform.dart';
import '../api_client.dart';
import '../notices/server_bell_feed.dart';

/// Les téléchargements suivis sur l'écran verrouillé et dans la Dynamic Island
/// d'un iPhone (ADR 2026-12-25-fytroz-notifications-par-groupes).
///
/// App ouverte, c'est elle qui lance l'activité dès que la cloche dit qu'une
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

  /// iOS en montre deux à la fois ; au-delà, elles se cachent l'une l'autre.
  static const int _max = 2;

  String? _account;
  Set<String> _threads = const {};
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

  /// Ce qu'écrit la carte pour chaque étape. Le natif garde ces mots pour les
  /// cartes que le serveur lance (`PushStore.saveLiveWords`).
  static Map<String, String> words() => {
        'download': tr('Téléchargement en cours'),
        'stalled': tr('Téléchargement bloqué'),
        'import': tr('Rangement dans la bibliothèque'),
        'ready': tr('Prêt à regarder'),
        'failed': tr('Le téléchargement a échoué'),
        'arrival': tr('Prêt vers'),
        'stale': tr('En attente de nouvelles du serveur'),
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
    final running = [
      for (final notice in _feed.items)
        if (stepOf(notice) != null && notice.thread.isNotEmpty) notice,
    ].take(_max).toList();
    final threads = {for (final notice in running) notice.thread};
    if (account != _account || !setEquals(threads, _threads)) {
      await _bridge.keepLive(account, threads);
      _account = account;
      _threads = threads;
    }
    for (final notice in running) {
      final endpoint = await _bridge.startLive(
        account: account,
        thread: notice.thread,
        title: notice.mediaTitle.isEmpty ? notice.title : notice.mediaTitle,
        poster: notice.posterUrl,
        steps: [
          for (final step in notice.steps)
            (step.label, step.at.isEmpty ? null : step.at),
        ],
        words: words(),
        progress: notice.progress ?? (stepOf(notice) == 'import' ? 100 : 0),
        step: stepOf(notice)!,
      );
      if (endpoint == null) continue;
      await _api.saveLiveActivity(account,
          thread: notice.thread, endpoint: endpoint);
    }
  }
}
