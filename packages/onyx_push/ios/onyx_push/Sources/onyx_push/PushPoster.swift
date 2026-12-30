import CryptoKit
import Foundation
import ImageIO

/// L'affiche d'une notification, gardée sur le téléphone.
///
/// Une demande s'annonce une dizaine de fois avec la même image. Retéléchargée à
/// chaque étape, en cinq secondes au plus, elle manquait dès que le réseau
/// traînait : une étape l'avait, la suivante non (vu le 2026-12-26).
///
/// `NotificationService` la joint au message ; `NoticeContent` la demande à son
/// tour quand le message est arrivé sans elle. Chaque extension a son dossier.
enum PushPoster {
  /// Deux essais tiennent dans les trente secondes qu'iOS laisse à l'extension.
  private static let patience: TimeInterval = 8
  private static let keep: TimeInterval = 30 * 24 * 3600

  /// Nil quand ni le téléphone ni le réseau ne l'ont.
  static func load(_ url: URL) async -> Data? {
    let file = folder?.appendingPathComponent(name(of: url))
    if let file, let saved = try? Data(contentsOf: file), isImage(saved) { return saved }
    var data = await download(url)
    if data == nil, !Task.isCancelled {
      // Le téléphone sort de veille : la première connexion peut tomber.
      try? await Task.sleep(for: .milliseconds(500))
      data = await download(lighter(url))
    }
    if let data, let file { save(data, to: file) }
    return data
  }

  private static func download(_ url: URL) async -> Data? {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.waitsForConnectivity = true
    configuration.timeoutIntervalForResource = patience
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    guard let (data, response) = try? await session.data(from: url),
      (response as? HTTPURLResponse)?.statusCode == 200, isImage(data)
    else { return nil }
    return data
  }

  /// La même image, moins lourde, quand elle vient de TMDB.
  private static func lighter(_ url: URL) -> URL {
    let address = url.absoluteString
      .replacingOccurrences(of: "/t/p/w500/", with: "/t/p/w342/")
      .replacingOccurrences(of: "/t/p/w780/", with: "/t/p/w300/")
    return URL(string: address) ?? url
  }

  /// Une page d'erreur serait gardée un mois.
  private static func isImage(_ data: Data) -> Bool {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
    return CGImageSourceGetCount(source) > 0
  }

  private static var folder: URL? {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .appendingPathComponent("push_posters", isDirectory: true)
  }

  private static func name(of url: URL) -> String {
    SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  /// Un disque plein ne prive pas de l'affiche, seulement de sa copie.
  private static func save(_ data: Data, to file: URL) {
    let files = FileManager.default
    let folder = file.deletingLastPathComponent()
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
    let old = Date.now.addingTimeInterval(-keep)
    let saved = try? files.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
    for other in saved ?? [] {
      let values = try? other.resourceValues(forKeys: [.contentModificationDateKey])
      if let date = values?.contentModificationDate, date < old { try? files.removeItem(at: other) }
    }
  }
}
