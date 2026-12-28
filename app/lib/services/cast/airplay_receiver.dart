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
  AirPlayReceiver(this.deviceName, {Stream<AirPlayStatus>? statuses}) {
    _subscription = (statuses ?? OnyxAirPlay.statuses).listen(_onStatus);
  }

  /// Le temps qu'une sortie disparue a pour revenir. iOS la perd un instant
  /// quand le lecteur s'ouvre ou change de flux, le temps que le téléviseur
  /// réponde : la prendre au mot arrêtait la diffusion à peine lancée. Une fois
  /// le film parti, elle ne disparaît plus que si on l'a rendue.
  static const Duration startGrace = Duration(seconds: 5);
  static const Duration playingGrace = Duration(seconds: 1);

  Timer? _lost;
  bool _played = false;

  void _onStatus(AirPlayStatus status) {
    if (_controller.isClosed) return;
    final said = statusOf(status);
    if (said.connected) {
      _lost?.cancel();
      _lost = null;
      if (said.phase == CastPhase.playing && status.external) _played = true;
      _controller.add(said);
      return;
    }
    _lost ??= Timer(_played ? playingGrace : startGrace, () {
      if (!_controller.isClosed) _controller.add(said);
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
  Future<void> load(CastLoad load) {
    _played = false;
    return OnyxAirPlay.load(load.url);
  }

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
    _lost?.cancel();
    await _subscription.cancel();
    await _controller.close();
  }

  @override
  Future<void> stop() async {
    await detach();
    await OnyxAirPlay.stop();
  }
}
