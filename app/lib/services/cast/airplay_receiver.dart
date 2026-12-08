import 'dart:async';

import 'package:onyx_player_apple/onyx_player_apple.dart';

import 'cast_receiver.dart';

/// Une Apple TV choisie par le bouton AirPlay du système (iPhone seulement).
///
/// La sortie se choisit avant la lecture : le sélecteur d'Apple ne sait que
/// dire où part le son. Une fois une Apple TV choisie, [OnyxAirPlay] lit la
/// session HLS du serveur dans un AVPlayer qui n'affiche rien sur le
/// téléphone, et l'image part sur le téléviseur.
class AirPlayReceiver implements CastReceiver {
  AirPlayReceiver(this.deviceName) {
    _subscription = OnyxAirPlay.statuses.listen((status) {
      if (_controller.isClosed) return;
      _controller.add(statusOf(status));
    });
  }

  @override
  final String deviceName;

  @override
  CastKind get kind => CastKind.airplay;

  final StreamController<CastReceiverStatus> _controller =
      StreamController<CastReceiverStatus>.broadcast();
  late final StreamSubscription<AirPlayStatus> _subscription;

  @override
  Stream<CastReceiverStatus> get statuses => _controller.stream;

  /// Ce que dit `AirPlayCast.swift`, ramené à l'état commun. La sortie rendue
  /// au téléphone (Centre de contrôle) déconnecte : la diffusion s'arrête
  /// plutôt que de jouer le film sur l'iPhone, son seul.
  static CastReceiverStatus statusOf(AirPlayStatus status) {
    final phase = switch (status.state) {
      'playing' => CastPhase.playing,
      'paused' => CastPhase.paused,
      'buffering' => CastPhase.buffering,
      'ended' => CastPhase.ended,
      'failed' => CastPhase.failed,
      'loading' => CastPhase.loading,
      _ => CastPhase.idle,
    };
    return CastReceiverStatus(
      phase: phase,
      position: Duration(milliseconds: (status.position * 1000).round()),
      connected: status.route != null || status.external,
      error: status.error,
    );
  }

  @override
  Future<void> load(CastLoad load) => OnyxAirPlay.load(load.url);

  @override
  Future<void> play() => OnyxAirPlay.play();

  @override
  Future<void> pause() => OnyxAirPlay.pause();

  @override
  Future<void> seek(Duration position) =>
      OnyxAirPlay.seek(position.inMilliseconds / 1000);

  /// La session HLS ne publie pas de sous-titres texte que l'Apple TV
  /// puisse choisir (ADR 2026-12-08-fytroz-diffusion-cast-et-airplay) :
  /// [CastPlayback] recharge alors, sans eux.
  @override
  Future<bool> setTextTrack(int? id) async => id == null;

  @override
  Future<void> detach() async {
    await _subscription.cancel();
    await _controller.close();
  }

  @override
  Future<void> stop() async {
    await detach();
    await OnyxAirPlay.stop();
  }
}
