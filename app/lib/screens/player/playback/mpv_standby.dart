import '../playback_profile.dart';
import 'engine_standby.dart';
import 'mpv_playback_session.dart';
import 'playback_session.dart';

/// Le prochain épisode sous mpv : ouvert en pause sur sa première image, dans
/// un second moteur dont le cache est bridé tant que personne ne le regarde.
///
/// Un second moteur existait déjà le temps du passage d'un écran à l'autre ;
/// celui-ci naît quelques secondes plus tôt.
class MpvStandby implements EngineStandby {
  static const int _readaheadSecs = 10;

  MpvPlaybackSession? _session;

  @override
  PlaybackSession? get session => _session;

  @override
  Future<void> open(String url, {required List<String> audioPriorities}) async {
    final session = _session = MpvPlaybackSession();
    final profile = PlaybackProfiles.current;
    await session.prepare();
    await session.applyDirectPlayTuning(profile);
    await _bufferUpTo(profile.standbyBytes, _readaheadSecs);
    await session.setPreferredAudioLanguages(audioPriorities);
    // Rendu pendant ces réglages : ouvrir maintenant laisserait un film
    // chargé dans un moteur remis en commun.
    if (_session == null) return;
    await session.open(url);
  }

  @override
  Future<void> promote() async {
    final profile = PlaybackProfiles.current;
    await _bufferUpTo(profile.demuxerMaxBytes, profile.readaheadSecs);
  }

  Future<void> _bufferUpTo(int bytes, int seconds) async {
    final platform = _session?.engine.player.platform as dynamic;
    if (platform == null) return;
    await platform.setProperty('demuxer-max-bytes', '$bytes');
    await platform.setProperty('demuxer-readahead-secs', '$seconds');
  }

  @override
  Future<void> discard() async {
    final session = _session;
    _session = null;
    await session?.dispose();
  }
}
