import AVFoundation
import AetherEngine
import Foundation

#if os(iOS)
  import MediaPlayer
  import UIKit
#endif

/// La carte « À l'écoute » d'un lecteur : écran verrouillé, centre de
/// contrôle, écouteurs. Sur iPhone et iPad seulement.
///
/// Depuis AetherEngine 7.69.1, le son d'une vidéo continue écran verrouillé.
/// Sans carte, rien ne permettait de le mettre en pause sans rouvrir l'app.
/// Le moteur publie la carte (titre, image, position, durée, vitesse) et reçoit
/// les commandes, sur la route native comme sur le décodage logiciel.
///
/// Les commandes ne touchent pas le moteur directement : elles partent vers
/// Dart, où passe toute demande de lecture (`PlaybackIntent`, séance partagée,
/// reprise ailleurs, question « Toujours là ? »). Un moteur mis en pause dans
/// le dos du contrôleur ferait mentir le bouton et la séance. Un lecteur sans
/// carte posée (aucun écran ne l'a demandée) laisse le moteur répondre seul.
///
/// Ni Mac, ni Apple TV : le Mac a sa carte côté app (`MacosNowPlaying`), et la
/// télécommande de l'Apple TV passe déjà par l'écran du lecteur.
@MainActor
final class NowPlayingCard {
  private let engine: AetherEngine
  private let playerId: Int64
  private let send: (OnyxAppleRemoteCommand) -> Void

  /// L'identité posée par Dart, gardée pour être reposée : `engine.stop()`
  /// l'efface, et un même lecteur enchaîne les épisodes.
  private var identity: [String: Any]?

  init(engine: AetherEngine, playerId: Int64, send: @escaping (OnyxAppleRemoteCommand) -> Void) {
    self.engine = engine
    self.playerId = playerId
    self.send = send
    #if os(iOS)
      // Lus à la création de chaque route : posés avant toute ouverture.
      engine.ownsVideoNowPlayingSession = true
      engine.ownsVideoNowPlayingCommands = true
      engine.ownsSoftwareNowPlaying = true
      // Les sauts de 10 s du lecteur, ceux de la petite fenêtre aussi.
      engine.remoteSkipInterval = 10
      engine.nowPlayingCommandInterceptor = { [weak self] command in
        self?.intercept(command) ?? false
      }
    #endif
  }

  /// Pose (ou retire, avec nil) ce que la carte montre.
  func set(_ info: OnyxAppleNowPlayingInfo?) {
    #if os(iOS)
      identity = info.map(Self.identity)
      engine.setNowPlayingInfo(identity ?? [:])
    #endif
  }

  /// À chaque ouverture, avant le chargement : l'arrêt précédent a vidé
  /// l'identité du moteur.
  func reapply() {
    #if os(iOS)
      if let identity { engine.setNowPlayingInfo(identity) }
    #endif
  }

  func release() {
    #if os(iOS)
      engine.nowPlayingCommandInterceptor = nil
      identity = nil
    #endif
  }

  #if os(iOS)
    private func intercept(_ command: NowPlayingRemoteCommand) -> Bool {
      guard identity != nil else { return false }
      let kind: OnyxAppleRemoteCommandKind
      var seconds: Double?
      switch command {
      case .play:
        kind = .play
      case .pause:
        kind = .pause
      case .togglePlayPause:
        kind = .togglePlayPause
      case .skip(let delta):
        kind = .skip
        seconds = delta
      case .changePosition(let target):
        kind = .seekTo
        seconds = target
      default:
        // Épisode suivant ou précédent : le lecteur ne les propose pas sur la
        // carte, le moteur garde la main.
        return false
      }
      if kind != .pause, !StatusMapping.isPlaying(StatusMapping.phase(of: engine)) {
        // iOS a pu désactiver la session audio pendant la pause : un AVPlayer
        // relancé sur une session inactive ne joue rien. Le moteur fait de même
        // pour une commande qu'il traite lui-même.
        try? AVAudioSession.sharedInstance().setActive(true)
      }
      send(OnyxAppleRemoteCommand(playerId: playerId, kind: kind, seconds: seconds))
      return true
    }

    private static func identity(_ info: OnyxAppleNowPlayingInfo) -> [String: Any] {
      var identity: [String: Any] = [
        MPMediaItemPropertyTitle: info.title,
        MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
      ]
      if let subtitle = info.subtitle, !subtitle.isEmpty {
        identity[MPMediaItemPropertyArtist] = subtitle
      }
      // Décodée tout de suite : MediaPlayer demande l'image hors du thread
      // principal, et un décodage paresseux d'une image abîmée l'y ferait
      // tomber (consigne d'AetherEngine sur `setNowPlayingInfo`).
      if let data = info.artwork?.data, let image = UIImage(data: data) {
        identity[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in
          image
        }
      }
      return identity
    }
  #endif
}
