import '../../../models/models.dart';
import '../../../services/remote_control_inbox.dart';

/// Le lecteur ouvert à la télécommande d'un autre appareil du compte.
///
/// Les ordres passent par les mêmes gestes que la personne devant l'écran
/// (lecture, pause, recherche) : une séance « Regarder ensemble » suit donc,
/// comme si la touche avait été pressée ici.
class PlayerRemoteControl implements RemoteControlledPlayer {
  PlayerRemoteControl({
    required int Function() mediaId,
    required this.isGone,
    required this.isReady,
    required this.isPlaying,
    required this.togglePlayback,
    required this.seekTo,
    required this.leave,
    required this.open,
    RemoteControlInbox? inbox,
  })  : _mediaId = mediaId,
        _inbox = inbox ?? RemoteControlInbox.instance {
    _inbox?.attach(this);
  }

  final int Function() _mediaId;

  /// Le lecteur s'en va ou n'est plus monté.
  final bool Function() isGone;

  /// La première image est là : avant elle, une recherche n'a pas de sens.
  final bool Function() isReady;
  final bool Function() isPlaying;
  final void Function() togglePlayback;
  final void Function(int seconds) seekTo;
  final void Function() leave;
  final void Function(HomeMediaItem media, int? resumeAtSeconds) open;

  final RemoteControlInbox? _inbox;

  @override
  int get mediaId => _mediaId();

  @override
  void applyPlaying(bool playing) {
    if (isGone() || isPlaying() == playing) return;
    togglePlayback();
  }

  @override
  void applySeek(Duration position) {
    if (isGone() || !isReady()) return;
    seekTo(position.inSeconds);
  }

  @override
  void stop() {
    if (!isGone()) leave();
  }

  @override
  void openMedia(HomeMediaItem media, Duration? position) {
    if (!isGone()) open(media, position?.inSeconds);
  }

  void dispose() => _inbox?.detach(this);
}
