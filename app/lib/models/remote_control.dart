import 'media.dart';
import 'remote_state.dart' show RemoteSettingKey;
import 'user.dart' show AccountRef;

/// Un autre appareil du compte, ou d'un enfant dont il est un parent, tel que
/// « Lire sur un autre appareil » le montre.
class RemoteDevice {
  const RemoteDevice({
    required this.id,
    required this.name,
    required this.client,
    required this.reachable,
    this.otherProfile = false,
    this.playing,
    this.child,
  });

  final int id;
  final String name;

  /// L'enfant à qui est l'appareil ; nul pour un appareil du compte. Un titre
  /// s'y lit sur le profil de l'enfant, avec sa progression.
  final AccountRef? child;

  /// La plateforme et la version annoncées : « Android TV 1.4.2 ».
  final String client;

  /// Onyx y est ouvert : un envoi y arrive maintenant.
  final bool reachable;

  /// Joignable, mais l'appareil affiche une autre personne qui garde ce compte
  /// dans son carnet : un envoi l'y fait passer. Ce qu'elle regarde ne se dit
  /// pas, [playing] est alors nul.
  final bool otherProfile;
  final RemotePlaying? playing;

  factory RemoteDevice.fromJson(Map<String, dynamic> json) {
    final playing = json['playing'];
    final child = json['child'];
    return RemoteDevice(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      client: json['client'] as String? ?? '',
      reachable: json['reachable'] == true,
      otherProfile: json['other_profile'] == true,
      playing: playing is Map<String, dynamic>
          ? RemotePlaying.fromJson(playing)
          : null,
      child: child is Map<String, dynamic> ? AccountRef.fromJson(child) : null,
    );
  }
}

/// Ce que l'appareil lit au moment de la réponse.
class RemotePlaying {
  const RemotePlaying({
    required this.mediaId,
    required this.title,
    required this.subtitle,
    required this.showTitle,
    required this.posterUrl,
    required this.position,
    required this.duration,
    required this.paused,
  });

  final int mediaId;
  final String title;
  final String subtitle;
  final String showTitle;
  final String posterUrl;
  final Duration position;
  final Duration duration;
  final bool paused;

  factory RemotePlaying.fromJson(Map<String, dynamic> json) {
    Duration seconds(String key) =>
        Duration(seconds: (json[key] as num?)?.toInt() ?? 0);
    return RemotePlaying(
      mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      showTitle: json['show_title'] as String? ?? '',
      posterUrl: json['poster_url'] as String? ?? '',
      position: seconds('position_seconds'),
      duration: seconds('duration_seconds'),
      paused: json['paused'] == true,
    );
  }

  RemotePlaying copyWith({Duration? position, bool? paused}) => RemotePlaying(
        mediaId: mediaId,
        title: title,
        subtitle: subtitle,
        showTitle: showTitle,
        posterUrl: posterUrl,
        position: position ?? this.position,
        duration: duration,
        paused: paused ?? this.paused,
      );
}

/// Les ordres qu'un appareil sait exécuter (voir
/// `server/remotecast/commands.go`). Tous sauf les cinq premiers demandent la
/// capacité `remote_state`.
enum RemoteAction {
  play('play'),
  pause('pause'),
  resume('resume'),
  seek('seek'),
  stop('stop'),

  /// ±N secondes, relatif à la position de l'appareil.
  seekBy('seek_by'),
  skipIntro('skip_intro'),
  nextEpisode('next_episode'),
  previousEpisode('previous_episode'),
  setAudio('set_audio'),

  /// Une piste vide coupe les sous-titres.
  setSubtitle('set_subtitle'),

  /// Répond à la question que le lecteur affiche.
  answer('answer'),

  /// Change un réglage du lecteur ([RemoteCommand.setting]) pour l'un des
  /// choix que son état annonce ([RemoteCommand.track]).
  setSetting('set_setting');

  const RemoteAction(this.wire);

  /// Le nom sur le fil.
  final String wire;

  static RemoteAction? parse(Object? wire) {
    for (final action in values) {
      if (action.wire == wire) return action;
    }
    return null;
  }
}

/// Les questions qu'un lecteur pose, et auxquelles la télécommande répond.
enum RemotePrompt {
  /// « Vous regardez encore ? » (ADR-0045).
  stillWatching('still_watching'),

  /// L'épisode suivant n'a pas la langue écoutée.
  languageGap('language_gap'),

  /// Le compte à rebours de l'épisode suivant.
  nextUp('next_up');

  const RemotePrompt(this.wire);

  final String wire;

  static RemotePrompt? parse(Object? wire) {
    for (final prompt in values) {
      if (prompt.wire == wire) return prompt;
    }
    return null;
  }
}

/// Un ordre reçu d'un autre appareil du compte.
class RemoteCommand {
  const RemoteCommand({
    required this.seq,
    required this.action,
    required this.mediaId,
    required this.position,
    required this.from,
    this.fromStart = false,
    this.delta = Duration.zero,
    this.track = '',
    this.setting,
    this.prompt,
    this.accept = false,
    this.media,
  });

  final int seq;

  /// Null pour une action qu'un serveur plus récent connaîtrait et pas cette
  /// app : l'ordre est alors ignoré.
  final RemoteAction? action;
  final int mediaId;
  final Duration position;

  /// « Depuis le début » plutôt que reprendre ([RemoteAction.play]).
  final bool fromStart;

  /// Le pas de [RemoteAction.seekBy].
  final Duration delta;

  /// La piste de [RemoteAction.setAudio] ou [RemoteAction.setSubtitle], ou
  /// le choix de [RemoteAction.setSetting].
  final String track;

  /// Le réglage que [RemoteAction.setSetting] change.
  final RemoteSettingKey? setting;

  /// La question à laquelle [RemoteAction.answer] répond, et la réponse.
  final RemotePrompt? prompt;
  final bool accept;

  /// Le nom de l'appareil qui envoie.
  final String from;
  final HomeMediaItem? media;

  factory RemoteCommand.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    return RemoteCommand(
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      action: RemoteAction.parse(json['action']),
      mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
      position:
          Duration(seconds: (json['position_seconds'] as num?)?.toInt() ?? 0),
      fromStart: json['from_start'] == true,
      delta: Duration(seconds: (json['delta_seconds'] as num?)?.toInt() ?? 0),
      track: json['track'] as String? ?? '',
      setting: RemoteSettingKey.parse(json['setting']),
      prompt: RemotePrompt.parse(json['prompt']),
      accept: json['accept'] == true,
      from: json['from'] as String? ?? '',
      media:
          media is Map<String, dynamic> ? HomeMediaItem.fromJson(media) : null,
    );
  }
}
