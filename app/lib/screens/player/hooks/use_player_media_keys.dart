import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../services/app_image_cache.dart';
import '../../../utils/app_platform.dart';

import '../../../services/macos_now_playing.dart';
import '../playback/now_playing.dart';

/// Binds OS media keys while the player screen is active.
///
/// Sur iPhone et iPad, c'est la carte « À l'écoute » (écran verrouillé, centre
/// de contrôle, écouteurs) : le moteur la publie, ses commandes reviennent ici
/// et passent par les mêmes chemins qu'un appui à l'écran.
class PlayerMediaKeysBinding {
  final void Function() onPlayPause;
  final void Function() onRewind;
  final void Function() onFastForward;
  final bool Function() isPlaying;

  /// Un saut relatif depuis la carte (±10 s), qui ne mène jamais à l'épisode
  /// suivant, contrairement à [onFastForward].
  final void Function(int seconds) onSeekRelative;

  /// Une position absolue, en secondes : la barre de la carte.
  final void Function(int seconds) onSeekTo;

  /// La session qui publie la carte, si elle sait le faire.
  final NowPlayingSurface? Function() nowPlaying;

  bool _attached = false;
  StreamSubscription<MacosMediaAction>? _macosSubscription;
  StreamSubscription<RemoteMediaCommand>? _remoteSubscription;
  NowPlayingSurface? _surface;

  PlayerMediaKeysBinding({
    required this.onPlayPause,
    required this.onRewind,
    required this.onFastForward,
    required this.isPlaying,
    required this.onSeekRelative,
    required this.onSeekTo,
    required this.nowPlaying,
  });

  static bool get isSupported =>
      AppPlatform.isMacOS ||
      AppPlatform.isWindows ||
      AppPlatform.isLinux ||
      AppPlatform.isIOS;

  /// [artworkUrl] : l'affiche de la carte, sur iPhone et iPad.
  Future<void> attach({
    required String title,
    String? artist,
    String? artworkUrl,
    required int durationSeconds,
    required int positionSeconds,
  }) async {
    if (!isSupported || _attached) return;
    _attached = true;

    if (AppPlatform.isIOS) {
      await _attachCard(title: title, artist: artist, artworkUrl: artworkUrl);
      return;
    }

    if (AppPlatform.isMacOS) {
      _macosSubscription ??= MacosNowPlaying.actions.listen(_onMacosAction);
      await MacosNowPlaying.activate(
        title: title,
        artist: artist,
        durationSeconds: durationSeconds,
        positionSeconds: positionSeconds,
        isPlaying: isPlaying(),
      );
    }
  }

  Future<void> detach() async {
    if (!_attached) return;
    _attached = false;

    if (AppPlatform.isIOS) {
      await _remoteSubscription?.cancel();
      _remoteSubscription = null;
      final surface = _surface;
      _surface = null;
      try {
        await surface?.setNowPlaying(null);
      } catch (_) {
        // Le lecteur natif est peut-être déjà détruit, et sa carte avec lui.
      }
      return;
    }

    if (AppPlatform.isMacOS) {
      await _macosSubscription?.cancel();
      _macosSubscription = null;
      await MacosNowPlaying.deactivate();
    }
  }

  Future<void> syncSession({
    required String title,
    String? artist,
    required int durationSeconds,
    required int positionSeconds,
    required bool playing,
  }) async {
    if (!_attached) return;

    if (AppPlatform.isMacOS) {
      await MacosNowPlaying.update(
        title: title,
        artist: artist,
        durationSeconds: durationSeconds,
        positionSeconds: positionSeconds,
        isPlaying: playing,
      );
    }
  }

  Future<void> _attachCard({
    required String title,
    String? artist,
    String? artworkUrl,
  }) async {
    final surface = nowPlaying();
    if (surface == null) return;
    _surface = surface;
    _remoteSubscription ??= surface.remoteCommands.listen(onRemoteCommand);
    // La carte d'abord, l'affiche ensuite : elle ne doit pas attendre le
    // réseau pour exister.
    await surface.setNowPlaying(NowPlayingInfo(title: title, subtitle: artist));
    final artwork = await _artwork(artworkUrl);
    if (artwork == null || !_attached || _surface != surface) return;
    await surface.setNowPlaying(
        NowPlayingInfo(title: title, subtitle: artist, artwork: artwork));
  }

  /// L'affiche, depuis le cache d'images de l'app : déjà sur disque le plus
  /// souvent, puisque l'écran précédent l'a montrée.
  static Future<Uint8List?> _artwork(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final file = await AppImageCache.manager.getSingleFile(url);
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// Une commande de la carte. « Lecture » et « pause » ne basculent que si
  /// la demande en cours est l'inverse : un double appui sur le casque ne
  /// doit pas défaire ce qu'il vient de faire.
  @visibleForTesting
  void onRemoteCommand(RemoteMediaCommand command) {
    final seconds = command.seconds;
    switch (command.kind) {
      case RemoteMediaCommandKind.play:
        if (!isPlaying()) onPlayPause();
      case RemoteMediaCommandKind.pause:
        if (isPlaying()) onPlayPause();
      case RemoteMediaCommandKind.togglePlayPause:
        onPlayPause();
      case RemoteMediaCommandKind.skip:
        if (seconds == null || !seconds.isFinite) return;
        final delta = seconds.round();
        if (delta != 0) onSeekRelative(delta);
      case RemoteMediaCommandKind.seekTo:
        if (seconds == null || !seconds.isFinite) return;
        onSeekTo(seconds < 0 ? 0 : seconds.round());
    }
  }

  void _onMacosAction(MacosMediaAction action) {
    switch (action) {
      case MacosMediaAction.playPause:
        onPlayPause();
      case MacosMediaAction.play:
        if (!isPlaying()) onPlayPause();
      case MacosMediaAction.pause:
        if (isPlaying()) onPlayPause();
      case MacosMediaAction.rewind:
        onRewind();
      case MacosMediaAction.fastForward:
        onFastForward();
    }
  }

  /// Handles media keys that reach Flutter focus (Windows/Linux).
  KeyEventResult? handleKeyboardEvent(KeyEvent event) {
    // Sur Mac, les touches passent par la carte du système ; sur iPad aussi,
    // tant qu'elle est posée.
    if (AppPlatform.isMacOS) return null;
    if (AppPlatform.isIOS && _attached) return null;
    if (event is! KeyDownEvent) return null;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      if (key == LogicalKeyboardKey.mediaPlay && isPlaying()) {
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaPause && !isPlaying()) {
        return KeyEventResult.handled;
      }
      onPlayPause();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaTrackPrevious ||
        key == LogicalKeyboardKey.mediaRewind) {
      onRewind();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaTrackNext ||
        key == LogicalKeyboardKey.mediaFastForward) {
      onFastForward();
      return KeyEventResult.handled;
    }

    return null;
  }
}
