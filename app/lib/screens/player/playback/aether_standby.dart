import 'package:onyx_player_apple/onyx_player_apple.dart';

import '../playback_profile.dart';
import 'engine_standby.dart';
import 'playback_session.dart';

/// Le prochain épisode sur iPhone, Mac et Apple TV : son début et son index en
/// mémoire, sans second moteur ni décodeur. Voir `SourcePreload.swift`.
class AetherStandby implements EngineStandby {
  String? _url;

  @override
  PlaybackSession? get session => null;

  @override
  Future<void> open(String url, {required List<String> audioPriorities}) async {
    // Un épisode téléchargé est déjà sur l'appareil.
    if (!url.startsWith('http')) return;
    _url = url;
    await OnyxApplePlayer.preload(url,
        headBytes: PlaybackProfiles.current.standbyBytes);
  }

  @override
  Future<void> promote() async {}

  @override
  Future<void> discard() async {
    final url = _url;
    _url = null;
    if (url != null) await OnyxApplePlayer.cancelPreload(url);
  }
}
