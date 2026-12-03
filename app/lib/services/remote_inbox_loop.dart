import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/remote_control.dart';
import '../models/server_capabilities.dart';
import 'api_client.dart';

/// Un compte que l'appareil écoute : celui qu'il affiche, ou un autre de son
/// carnet sur le même serveur (`shown` faux), pour passer sur lui à la
/// demande d'un de ses téléphones.
class RemoteListener {
  const RemoteListener({
    required this.key,
    required this.shown,
    required this.api,
    this.accountId,
  });

  /// Le compte dans le carnet ([ServerAccount.id]) : la clé des numéros déjà
  /// lus, et l'appareil y bascule pour un compte qu'il n'affiche pas.
  final String key;
  final bool shown;

  /// Le client du compte ; null le temps qu'il manque (session fermée).
  final Future<ApiClient?> Function() api;

  /// Le compte vers lequel basculer ; null pour le compte affiché.
  final String? accountId;
}

/// L'attente en long-polling de la boîte d'un compte.
///
/// Tant qu'elle attend, les téléphones de ce compte voient l'appareil
/// joignable. Elle s'arrête sur [stop], sur un serveur qui ne connaît pas la
/// télécommande, ou sur un refus (401, 404, 405) ; une panne passagère
/// réessaie, de plus en plus espacée.
class RemoteInboxLoop {
  RemoteInboxLoop({
    required this.listener,
    required this.since,
    required this.onCommands,
    this.onCapabilities,
  });

  final RemoteListener listener;

  /// Le dernier numéro lu pour ce compte.
  final int Function() since;
  final void Function(RemoteInboxLoop loop, List<RemoteCommand> commands)
      onCommands;

  /// Ce que le serveur sait faire, appris au départ.
  final void Function(ServerCapabilities capabilities)? onCapabilities;

  bool _running = false;
  int _generation = 0;
  CancelToken? _cancel;

  bool get isRunning => _running;

  void start() {
    if (_running) return;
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
    final api = await listener.api();
    if (api == null || generation != _generation) {
      if (generation == _generation) _running = false;
      return;
    }
    try {
      final caps = await api.remoteCapabilities();
      if (generation != _generation) return;
      // Un compte qu'on n'affiche pas ne s'écoute qu'avec un serveur qui
      // sait le dire (shown=0) : un plus ancien le croirait à l'écran.
      if (caps == null ||
          (!listener.shown && !caps.supports(ServerCapabilities.remoteState))) {
        _running = false;
        return;
      }
      onCapabilities?.call(caps);
    } catch (e) {
      // Le serveur ne répond pas : la boucle réessaie avec son délai.
      debugPrint('RemoteControl: ping: $e');
    }
    var backoff = const Duration(seconds: 2);
    while (generation == _generation) {
      final cancel = CancelToken();
      _cancel = cancel;
      try {
        final commands = await api.pollRemoteInbox(
            since: since(), shown: listener.shown, cancelToken: cancel);
        if (generation != _generation) return;
        backoff = const Duration(seconds: 2);
        onCommands(this, commands);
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
}
