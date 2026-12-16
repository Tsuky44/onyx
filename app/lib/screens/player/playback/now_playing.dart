import 'dart:typed_data';

/// Ce que la carte « À l'écoute » du système montre du média : écran
/// verrouillé, centre de contrôle. La position et la durée viennent du moteur.
class NowPlayingInfo {
  const NowPlayingInfo({required this.title, this.subtitle, this.artwork});

  final String title;
  final String? subtitle;

  /// L'affiche, encodée (JPEG, PNG).
  final Uint8List? artwork;
}

enum RemoteMediaCommandKind { play, pause, togglePlayPause, skip, seekTo }

/// Une commande venue de la carte ou des écouteurs.
class RemoteMediaCommand {
  const RemoteMediaCommand(this.kind, {this.seconds});

  final RemoteMediaCommandKind kind;

  /// Le saut, signé, pour [RemoteMediaCommandKind.skip] ; la position visée
  /// pour [RemoteMediaCommandKind.seekTo].
  final double? seconds;
}

/// Une session de lecture qui publie elle-même la carte du système
/// (AetherEngine sur iPhone et iPad). Les commandes de la carte reviennent
/// par [remoteCommands] au lieu d'agir seules sur le moteur, pour passer par
/// les mêmes chemins qu'un appui à l'écran.
abstract interface class NowPlayingSurface {
  /// Pose ce que la carte montre, ou null pour la rendre au moteur.
  Future<void> setNowPlaying(NowPlayingInfo? info);

  Stream<RemoteMediaCommand> get remoteCommands;
}
