import Foundation

/// Ce que le moteur tire du serveur, en bits par seconde.
///
/// `networkThroughputMbps` ne répond pas à cette question : sur la route
/// native, AVPlayer lit le serveur local du moteur, et ce débit est celui de
/// l'appareil avec lui-même. `demuxerBytesFetched` compte, lui, les octets
/// venus de la source. Le moteur le publie une fois par seconde : le débit est
/// l'écart entre les deux derniers relevés, comme le `cache-speed` de mpv.
struct SourceRate {
  /// Au-delà, le relevé ne dit plus rien de la seconde en cours.
  private static let maximumAge: TimeInterval = 3

  private var last: (at: TimeInterval, bytes: Int64)?
  private var bitsPerSecond: Double?

  mutating func note(bytes: Int64, at now: TimeInterval) {
    let previous = last
    last = (now, bytes)
    // Un compteur qui recule est celui d'une autre session.
    guard let previous, bytes >= previous.bytes, now > previous.at else {
      bitsPerSecond = nil
      return
    }
    bitsPerSecond = Double(bytes - previous.bytes) * 8 / (now - previous.at)
  }

  mutating func reset() {
    last = nil
    bitsPerSecond = nil
  }

  func value(at now: TimeInterval) -> Int64? {
    guard let last, let bitsPerSecond, now - last.at <= Self.maximumAge else { return nil }
    return Int64(min(bitsPerSecond, 1e12))
  }
}
