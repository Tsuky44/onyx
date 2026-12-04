import '../../../models/models.dart';
import '../../../models/remote_control.dart';
import '../../../models/remote_state.dart';
import '../../../services/remote_control_inbox.dart';

// Ce qu'il faut à l'écran pour se décrire et répondre à la télécommande.
export '../../../models/remote_control.dart' show RemotePrompt;
export '../../../models/remote_state.dart';
export 'remote_player_settings.dart';
export 'remote_player_tracks.dart';

/// Le lecteur ouvert à la télécommande d'un autre appareil du compte.
///
/// Les ordres passent par les mêmes gestes que la personne devant l'écran
/// (lecture, pause, recherche, intro, épisodes, pistes, réponses) : une
/// séance « Regarder ensemble » suit donc, comme si la touche avait été
/// pressée ici. L'écran donne des fonctions ; cette classe ne sait rien de
/// son état.
class PlayerRemoteControl implements RemoteControlledPlayer {
  PlayerRemoteControl({
    required int Function() mediaId,
    required this.isGone,
    required this.isReady,
    required this.isPlaying,
    required this.togglePlayback,
    required this.seekTo,
    required this.seekBy,
    required this.skipIntroNow,
    required this.goToNext,
    required this.goToPrevious,
    required this.chooseAudio,
    required this.chooseSubtitle,
    required this.respond,
    required this.chooseSetting,
    required this.showNotice,
    required this.leave,
    required this.open,
    required this.describe,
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
  final void Function(int seconds) seekBy;
  final void Function() skipIntroNow;
  final void Function() goToNext;
  final void Function() goToPrevious;
  final void Function(String track) chooseAudio;
  final void Function(String track) chooseSubtitle;

  /// Répond à la question si elle est à l'écran.
  final void Function(RemotePrompt prompt, bool accept) respond;

  /// Applique un choix de qualité, de vitesse, de cadrage ou de minuterie.
  final void Function(RemoteSettingKey key, String choice) chooseSetting;
  final void Function(String message) showNotice;
  final void Function() leave;
  final void Function(HomeMediaItem media, int? resumeAtSeconds) open;
  final RemotePlayerState Function() describe;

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
  void applySeekBy(Duration delta) {
    if (isGone() || !isReady() || delta == Duration.zero) return;
    seekBy(delta.inSeconds);
  }

  @override
  void skipIntro() {
    if (!isGone()) skipIntroNow();
  }

  @override
  void nextEpisode() {
    if (!isGone()) goToNext();
  }

  @override
  void previousEpisode() {
    if (!isGone()) goToPrevious();
  }

  @override
  void selectAudio(String track) {
    if (!isGone() && isReady()) chooseAudio(track);
  }

  @override
  void selectSubtitle(String track) {
    if (!isGone() && isReady()) chooseSubtitle(track);
  }

  @override
  void answer(RemotePrompt prompt, {required bool accept}) {
    if (!isGone()) respond(prompt, accept);
  }

  @override
  void selectSetting(RemoteSettingKey key, String choice) {
    if (!isGone() && isReady()) chooseSetting(key, choice);
  }

  @override
  void notice(String message) {
    if (!isGone()) showNotice(message);
  }

  @override
  void stop() {
    if (!isGone()) leave();
  }

  @override
  void openMedia(HomeMediaItem media, Duration? position) {
    if (!isGone()) open(media, position?.inSeconds);
  }

  /// Un lecteur qui s'en va n'a plus rien à montrer : il laisse la place à
  /// celui qui arrive, ou au repos.
  @override
  RemotePlayerState snapshot() =>
      isGone() ? RemotePlayerState.idle : describe();

  void dispose() => _inbox?.detach(this);
}
