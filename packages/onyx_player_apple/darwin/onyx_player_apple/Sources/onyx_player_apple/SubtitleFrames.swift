import AetherEngine
import CoreGraphics
import Foundation
import ImageIO

#if os(macOS)
  import FlutterMacOS
#else
  import Flutter
#endif

/// Les répliques à l'écran, et seulement quand elles changent.
///
/// AetherEngine publie toutes les répliques décodées autour de la tête de
/// lecture, datées en temps source ; c'est à l'hôte de choisir celles qui
/// couvrent l'image affichée. L'horloge avance dix fois par seconde, mais une
/// réplique tient plusieurs secondes : on ne prévient Dart qu'au changement.
struct ActiveCues {
  private(set) var ids: [Int] = []

  /// Les répliques actives à [time], ou nil si ce sont les mêmes qu'avant.
  mutating func update(_ cues: [SubtitleCue], at time: Double) -> [SubtitleCue]? {
    let active = cues.filter { $0.startTime <= time && time < $0.endTime }
    let activeIds = active.map(\.id)
    guard activeIds != ids else { return nil }
    ids = activeIds
    return active
  }

  mutating func reset() {
    ids = []
  }
}

enum SubtitleFrames {
  /// Les images de [cues], dans leur ordre.
  static func images(in cues: [SubtitleCue]) -> [SubtitleImage] {
    cues.compactMap { cue in
      if case .image(let image) = cue.body { return image }
      return nil
    }
  }

  /// Encode hors du thread principal : l'interface et l'horloge du lecteur
  /// attendaient la compression de chaque PGS, plein écran parfois.
  static func encode(_ images: [SubtitleImage]) async -> [Data?] {
    await Task.detached(priority: .userInitiated) { images.map { png($0.cgImage) } }.value
  }

  /// Le cadre prêt à partir vers Dart. [pngs] est ce qu'[encode] a rendu pour
  /// les images de [cues], dans le même ordre ; une image qui n'a pas pu être
  /// encodée est écartée.
  static func frame(playerId: Int64, cues: [SubtitleCue], pngs: [Data?] = []) -> OnyxAppleSubtitleFrame {
    let lines = cues.compactMap(\.text).filter { !$0.isEmpty }
    let bitmaps = zip(images(in: cues), pngs).compactMap { image, png in
      png.map { bitmap(image, png: $0) }
    }
    return OnyxAppleSubtitleFrame(playerId: playerId, lines: lines, bitmaps: bitmaps)
  }

  /// `position` est déjà en fractions du canevas (0 à 1, origine en haut à
  /// gauche) : la diviser encore par sa taille en pixels, comme on l'a fait,
  /// peignait chaque PGS large d'un millième de l'image, donc invisible.
  private static func bitmap(_ image: SubtitleImage, png: Data) -> OnyxAppleSubtitleBitmap {
    OnyxAppleSubtitleBitmap(
      png: FlutterStandardTypedData(bytes: png),
      left: image.position.minX,
      top: image.position.minY,
      width: image.position.width,
      height: image.position.height,
      canvasWidth: image.canvasSize.width,
      canvasHeight: image.canvasSize.height)
  }

  private static func png(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
  }
}
