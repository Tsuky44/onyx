import 'dart:async';

import 'package:flutter/foundation.dart';

import '../tv_link.dart';
import 'link_box.dart';
import 'link_socket.dart';

/// L'écran attend, devant sa boîte, ce qu'un téléphone y déposera.
///
/// Une seule connexion reste ouverte au lieu d'une question toutes les deux
/// secondes : un écran de connexion oublié toute la nuit coûte quelques
/// requêtes au passage, pas des milliers. Coupée, elle se rouvre de plus en
/// plus tard, et le message déposé entre-temps l'attend.
class LinkWait {
  LinkWait(this._hosted, {LinkSocketOpener open = openLinkSocket})
      : _open = open;

  final HostedLinkBox _hosted;
  final LinkSocketOpener _open;
  final Completer<TvLinkPayload> _delivered = Completer<TvLinkPayload>();

  LinkSocket? _socket;
  Timer? _next;
  Timer? _alive;
  bool _stopped = false;
  int _failures = 0;

  static const Duration _firstRetry = Duration(seconds: 3);
  static const Duration _longestRetry = Duration(minutes: 5);

  /// En dessous des cent secondes au bout desquelles une connexion muette est
  /// coupée en route.
  static const Duration _heartbeat = Duration(seconds: 45);

  Future<TvLinkPayload> get delivered => _delivered.future;

  /// Commence à attendre après [delay].
  void start([Duration delay = Duration.zero]) {
    if (_stopped) return;
    _next?.cancel();
    _next = Timer(delay, () => unawaited(_listen()));
  }

  Future<void> stop() async {
    _stopped = true;
    _next?.cancel();
    _alive?.cancel();
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }

  Future<void> _listen() async {
    final LinkSocket socket;
    try {
      socket = await _open(_hosted.waitUrl);
    } catch (error) {
      debugPrint('LinkWait: relay unreachable ($error)');
      _retry();
      return;
    }
    if (_stopped) {
      await socket.close();
      return;
    }
    _socket = socket;
    final since = Stopwatch()..start();
    _alive = Timer.periodic(_heartbeat, (_) => socket.send('ping'));
    try {
      await for (final letter in socket.letters) {
        // Reçu, lisible ou non : un message qu'on ne peut pas ouvrir occuperait
        // la boîte à la place du bon.
        socket.send('ok');
        final payload = _read(letter);
        if (payload == null) continue;
        if (!_delivered.isCompleted) _delivered.complete(payload);
        await stop();
        return;
      }
    } catch (error) {
      debugPrint('LinkWait: connection lost ($error)');
    } finally {
      _alive?.cancel();
    }
    _socket = null;
    if (since.elapsed > const Duration(minutes: 1)) _failures = 0;
    _retry();
  }

  TvLinkPayload? _read(Uint8List letter) {
    final content = _hosted.box.open(letter);
    return content == null
        ? null
        : TvLinkPayload.tryParse(content, viaRelay: true);
  }

  void _retry() {
    if (_stopped) return;
    final wait = _firstRetry * (1 << _failures.clamp(0, 7));
    _failures++;
    start(wait > _longestRetry ? _longestRetry : wait);
  }
}
