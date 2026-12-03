import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import '../models/models.dart';
import '../models/remote_control.dart';
import '../providers/auth_provider.dart';
import 'api_client.dart';

/// Le lecteur, tel que la télécommande le pilote.
abstract interface class RemoteControlledPlayer {
  int get mediaId;
  void applyPlaying(bool playing);
  void applySeek(Duration position);
  void stop();

  /// Remplace ce qu'il lit par [media]. [position] nulle : là où en est le
  /// compte.
  void openMedia(HomeMediaItem media, Duration? position);
}

/// La boîte des ordres envoyés à cet appareil depuis un autre appareil du
/// compte (« Envoyer sur un appareil »).
///
/// Tant que l'app est vue et connectée, elle attend en long-polling : c'est
/// aussi ce qui la fait apparaître chez les autres. En arrière-plan, l'attente
/// s'arrête, et l'appareil sort de leur liste.
///
/// Un lecteur ouvert s'annonce par [attach] et reçoit les ordres. Sans lui,
/// seul « lire » a un sens, et [openPlayer] ouvre un lecteur.
class RemoteControlInbox {
  RemoteControlInbox({
    required ApiClient? Function() api,
    required this.openPlayer,
    String? Function()? accountKey,
  })  : _api = api,
        _accountKey = accountKey ?? (() => null);

  /// L'instance de l'app, posée au démarrage. Nulle dans un test qui n'en
  /// monte pas.
  static RemoteControlInbox? instance;

  static RemoteControlInbox install(
    AuthProvider auth, {
    required void Function(HomeMediaItem media, Duration? position) openPlayer,
  }) {
    final inbox = RemoteControlInbox(
      api: () => auth.isAuthenticated ? auth.apiClient : null,
      openPlayer: openPlayer,
      accountKey: () {
        final user = auth.currentUser;
        // Devant le choix du serveur ou de la personne, rien ne doit
        // s'ouvrir : on ne sait pas encore à qui est cet écran.
        if (!auth.isAuthenticated ||
            auth.needsUserChoice ||
            auth.needsServerChoice ||
            user == null) {
          return null;
        }
        return '${auth.apiClient.baseUrl}|${user.id}';
      },
    );
    instance = inbox;
    auth.addListener(inbox.refresh);
    AppLifecycleListener(
      onShow: inbox.refresh,
      onResume: inbox.refresh,
      onHide: inbox.stop,
      onDetach: inbox.stop,
    );
    inbox.refresh();
    return inbox;
  }

  final ApiClient? Function() _api;
  final String? Function() _accountKey;
  final void Function(HomeMediaItem media, Duration? position) openPlayer;

  /// Le dernier en date commande : pendant le passage à un épisode suivant,
  /// l'ancien lecteur et le nouveau vivent un instant ensemble.
  final List<RemoteControlledPlayer> _players = [];

  int _since = 0;
  bool _running = false;
  int _generation = 0;
  CancelToken? _cancel;
  String? _runningFor;

  void attach(RemoteControlledPlayer player) => _players.add(player);

  void detach(RemoteControlledPlayer player) => _players.remove(player);

  void refresh() {
    final key = _accountKey();
    if (key == null || _api() == null) {
      stop();
      return;
    }
    if (_running && key == _runningFor) return;
    stop();
    // Un autre compte a ses propres numéros.
    if (key != _runningFor) _since = 0;
    _runningFor = key;
    _running = true;
    unawaited(_loop(++_generation));
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _generation++;
    _cancel?.cancel();
    _cancel = null;
  }

  Future<void> _loop(int generation) async {
    final api = _api();
    if (api == null) return;
    try {
      if (!await api.supportsRemoteControl()) {
        if (generation == _generation) _running = false;
        return;
      }
    } catch (e) {
      // Le serveur ne répond pas : la boucle réessaie avec son délai.
      debugPrint('RemoteControl: ping: $e');
    }
    var backoff = const Duration(seconds: 2);
    while (generation == _generation) {
      final cancel = CancelToken();
      _cancel = cancel;
      try {
        final commands =
            await api.pollRemoteInbox(since: _since, cancelToken: cancel);
        if (generation != _generation) return;
        backoff = const Duration(seconds: 2);
        for (final command in commands) {
          apply(command);
        }
      } on DioException catch (e) {
        if (generation != _generation || CancelToken.isCancel(e)) return;
        final status = e.response?.statusCode;
        if (status == 404 || status == 405 || status == 401) {
          _running = false;
          return;
        }
        await Future<void>.delayed(backoff);
        backoff = _next(backoff);
      } catch (e) {
        if (generation != _generation) return;
        // Une réponse illisible ne doit pas faire tourner la boucle à vide.
        debugPrint('RemoteControl: poll: $e');
        await Future<void>.delayed(backoff);
        backoff = _next(backoff);
      }
    }
  }

  static Duration _next(Duration backoff) =>
      backoff * 2 > const Duration(seconds: 30)
          ? const Duration(seconds: 30)
          : backoff * 2;

  /// Exécute un ordre. Un numéro déjà vu est ignoré : le serveur peut le
  /// redonner si la réponse précédente s'est perdue en route.
  @visibleForTesting
  void apply(RemoteCommand command) {
    if (command.seq <= _since) return;
    _since = command.seq;
    final action = command.action;
    if (action == null) return;
    final player = _players.isEmpty ? null : _players.last;
    switch (action) {
      case RemoteAction.play:
        final media = command.media;
        if (media == null) return;
        final position =
            command.position > Duration.zero ? command.position : null;
        if (player == null) {
          openPlayer(media, position);
        } else if (player.mediaId == command.mediaId) {
          if (position != null) player.applySeek(position);
          player.applyPlaying(true);
        } else {
          player.openMedia(media, position);
        }
      case RemoteAction.pause:
        player?.applyPlaying(false);
      case RemoteAction.resume:
        player?.applyPlaying(true);
      case RemoteAction.seek:
        player?.applySeek(command.position);
      case RemoteAction.stop:
        player?.stop();
      case RemoteAction.seekBy ||
            RemoteAction.skipIntro ||
            RemoteAction.nextEpisode ||
            RemoteAction.previousEpisode ||
            RemoteAction.setAudio ||
            RemoteAction.setSubtitle ||
            RemoteAction.answer:
        // Le lecteur ne les applique pas encore (phase 2 de
        // docs/telecommande-telephone.md) : ignorés, comme une app plus
        // ancienne ignore une action qu'elle ne connaît pas.
        break;
    }
  }
}
