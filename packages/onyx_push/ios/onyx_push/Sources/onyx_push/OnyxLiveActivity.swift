import ActivityKit
import Foundation

/// Un téléchargement suivi sur l'écran verrouillé et dans la Dynamic Island.
///
/// Compilé dans l'app, qui le lance, et dans l'extension `OnyxLive`, qui le
/// dessine : iOS les relie par le nom de ce type.
///
/// Le titre, l'affiche et les mots sont posés au départ et ne quittent pas le
/// téléphone. Le relais, qui ne peut pas chiffrer ces mises à jour, n'envoie que
/// [ContentState] : des nombres et un nom de code (`livePayload`, relay/src).
struct OnyxLiveActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// De 0 à 100.
    var progress: Int
    /// `download`, `stalled`, `import`, `ready` ou `failed`.
    var step: String
    /// L'arrivée prévue, en secondes Unix.
    var eta: Int?

    var arrival: Date? { eta.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    var isOver: Bool { step == "ready" || step == "failed" }
  }

  struct Step: Codable, Hashable {
    let label: String
    /// « 20:41 », pour les étapes passées au départ.
    let at: String?
  }

  let account: String
  let thread: String
  let title: String
  /// Un JPEG de quelques Ko : iOS refuse une activité de plus de 4 Ko.
  let poster: Data?
  let steps: [Step]
  /// Les mots de chaque `step`, plus `arrival` (« Prêt vers ») et `stale`, dans
  /// la langue de l'app.
  let words: [String: String]
}
