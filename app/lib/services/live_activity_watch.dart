import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/server_activity.dart';
import '../utils/monotonic.dart';

/// Où en est le lien avec le serveur.
enum ActivityLink {
  /// Pas encore de réponse depuis que l'écran est vu.
  connecting,

  /// Le serveur répond à l'instant où une lecture change.
  live,

  /// Un serveur plus ancien : la liste se relit toutes les cinq secondes, et
  /// personne ne compte entre deux.
  polled,

  /// Le serveur ne répond plus. Ce qu'on montre est ce qu'il disait.
  lost,
}

/// Suit les lectures en cours tant qu'on les regarde.
///
/// Une requête reste ouverte sur le serveur, qui répond dès qu'une lecture
/// change et, sinon, au bout de son attente. C'est aussi ce qui dit que le lien
/// tient : une réponse qui tarde au-delà est un serveur qu'on n'entend plus.
///
/// Rien ne tourne avant [start] ni après [stop].
class LiveActivityWatch extends ChangeNotifier {
  LiveActivityWatch({
    required this.supportsLive,
    required this.poll,
    required this.list,
    this.clock = monotonicNow,
  });

  /// Le serveur sait tenir une requête ouverte.
  final Future<bool> Function() supportsLive;

  /// `ApiClient.pollLiveActivity` du serveur courant.
  final Future<LiveActivity> Function(String? since, CancelToken cancelToken)
      poll;

  /// `ApiClient.getNowPlaying`, pour un serveur plus ancien.
  final Future<List<NowPlayingSession>> Function() list;

  final Duration Function() clock;

  /// Souffle entre deux attentes : des lectures qui changent en rafale ne font
  /// pas plus de quatre réponses par seconde.
  static const breath = Duration(milliseconds: 250);

  /// Rythme de relecture d'un serveur plus ancien, celui de toujours.
  static const listEvery = Duration(seconds: 5);

  /// Attente après un échec, ou après une réponse à vide que le serveur n'a
  /// pas tenue (un relais qui coupe les longues requêtes) : sans elle, il
  /// serait sondé à chaque [breath].
  static const retryDelay = Duration(seconds: 2);

  /// Au-delà, une requête que le serveur n'a pas à tenir est perdue.
  static const answerTimeout = Duration(seconds: 6);

  /// Ce qu'une réponse tenue peut prendre de plus que l'attente annoncée.
  static const holdMargin = Duration(seconds: 3);

  List<NowPlayingSession>? _sessions;
  List<OnlineApp>? _online;
  Duration _receivedAt = Duration.zero;
  ActivityLink _link = ActivityLink.connecting;
  int _generation = 0;
  bool _running = false;
  CancelToken? _request;
  Timer? _pauseTimer;

  /// Null tant que le serveur n'a pas répondu.
  List<NowPlayingSession>? get sessions => _sessions;

  /// Les apps ouvertes, à la même réponse que [sessions]. Null tant que le
  /// serveur n'a pas répondu, ou s'il ne le dit pas.
  List<OnlineApp>? get online => _online;

  /// L'image de profil d'un compte en ligne, vide si on ne la connaît pas.
  String avatarOf(int userId) {
    for (final app in _online ?? const <OnlineApp>[]) {
      if (app.userId == userId) return app.avatar;
    }
    return '';
  }

  /// Depuis combien de temps [app] est ouverte, maintenant.
  Duration openFor(OnlineApp app) =>
      app.open + (linked ? clock() - _receivedAt : Duration.zero);

  /// Quand [sessions] est arrivé, sur [clock].
  Duration get receivedAt => _receivedAt;

  ActivityLink get link => _link;

  /// Le temps affiché peut défiler : le serveur tient la requête, et dirait ce
  /// qui change.
  bool get linked => _link == ActivityLink.live;

  bool get isRunning => _running;

  void start() {
    stop();
    _running = true;
    unawaited(_run(_generation));
  }

  /// Ne prévient personne : s'appelle pendant qu'un écran disparaît.
  void stop() {
    _generation++;
    _running = false;
    _request?.cancel();
    _request = null;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _link = ActivityLink.connecting;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> _run(int generation) async {
    bool? held;
    String? since;
    var hold = Duration.zero;
    while (generation == _generation) {
      final askedAt = clock();
      try {
        final holds = held ?? await supportsLive().timeout(answerTimeout);
        if (generation != _generation) return;
        held = holds;
        if (!holds) {
          final sessions = await list().timeout(answerTimeout);
          if (generation != _generation) return;
          _receive(sessions, null, ActivityLink.polled);
          await _wait(listEvery);
          continue;
        }
        final request = _request = CancelToken();
        final answer = await poll(since, request)
            .timeout(since == null ? answerTimeout : hold + holdMargin);
        if (generation != _generation) return;
        final unchanged = answer.revision == since;
        since = answer.revision;
        hold = answer.hold;
        _receive(answer.sessions, answer.online, ActivityLink.live);
        final cutShort = unchanged && clock() - askedAt < hold * 0.5;
        await _wait(cutShort ? retryDelay : breath);
      } catch (_) {
        // Quelle que soit la panne, l'écran garde ce qu'il montre, figé, et
        // dit que le lien est perdu. L'erreur est déjà au journal (ApiClient).
        if (generation != _generation) return;
        _request?.cancel();
        // Un serveur qui revient peut être d'une autre version.
        held = null;
        since = null;
        if (_link != ActivityLink.lost) {
          _link = ActivityLink.lost;
          notifyListeners();
        }
        await _wait(retryDelay);
      }
    }
  }

  void _receive(List<NowPlayingSession> sessions, List<OnlineApp>? online,
      ActivityLink link) {
    _sessions = sessions;
    _online = online;
    _receivedAt = clock();
    _link = link;
    notifyListeners();
  }

  /// [stop] annule la minuterie : l'attente ne finit alors jamais, et la
  /// boucle avec elle.
  Future<void> _wait(Duration duration) {
    final pause = Completer<void>();
    _pauseTimer = Timer(duration, pause.complete);
    return pause.future;
  }
}
