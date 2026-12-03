import 'media.dart';

/// Un autre appareil du compte, tel que « Envoyer sur un appareil » le montre.
class RemoteDevice {
  const RemoteDevice({
    required this.id,
    required this.name,
    required this.client,
    required this.reachable,
    this.playing,
  });

  final int id;
  final String name;

  /// La plateforme et la version annoncées : « Android TV 1.4.2 ».
  final String client;

  /// Onyx y est ouvert : un envoi y arrive maintenant.
  final bool reachable;
  final RemotePlaying? playing;

  factory RemoteDevice.fromJson(Map<String, dynamic> json) {
    final playing = json['playing'];
    return RemoteDevice(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      client: json['client'] as String? ?? '',
      reachable: json['reachable'] == true,
      playing: playing is Map<String, dynamic>
          ? RemotePlaying.fromJson(playing)
          : null,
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

/// Les ordres qu'un appareil sait exécuter (voir `server/remotecast`).
enum RemoteAction { play, pause, resume, seek, stop }

/// Un ordre reçu d'un autre appareil du compte.
class RemoteCommand {
  const RemoteCommand({
    required this.seq,
    required this.action,
    required this.mediaId,
    required this.position,
    required this.from,
    this.media,
  });

  final int seq;

  /// Null pour une action qu'un serveur plus récent connaîtrait et pas cette
  /// app : l'ordre est alors ignoré.
  final RemoteAction? action;
  final int mediaId;
  final Duration position;

  /// Le nom de l'appareil qui envoie.
  final String from;
  final HomeMediaItem? media;

  factory RemoteCommand.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    return RemoteCommand(
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      action: RemoteAction.values.asNameMap()[json['action']],
      mediaId: (json['media_id'] as num?)?.toInt() ?? 0,
      position:
          Duration(seconds: (json['position_seconds'] as num?)?.toInt() ?? 0),
      from: json['from'] as String? ?? '',
      media:
          media is Map<String, dynamic> ? HomeMediaItem.fromJson(media) : null,
    );
  }
}
