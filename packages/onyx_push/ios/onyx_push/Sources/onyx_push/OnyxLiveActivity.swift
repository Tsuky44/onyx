import ActivityKit
import Foundation

/// Un téléchargement suivi sur l'écran verrouillé et dans la Dynamic Island.
///
/// Compilé dans l'app et dans l'extension `OnyxLive`, qui le dessine : iOS les
/// relie par le nom de ce type, que le relais écrit aussi (`attributes-type`).
///
/// Le titre, l'affiche et les mots ne changent pas en route. Le relais, qui ne
/// peut pas chiffrer les mises à jour, n'envoie que [ContentState] : des nombres
/// et un nom de code (`livePayload`, relay/src).
struct OnyxLiveActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// De 0 à 100.
    var progress: Int
    /// `download`, `stalled`, `import`, `ready` ou `failed`.
    var step: String
    /// L'arrivée prévue, en secondes Unix.
    var eta: Int?
    /// L'heure de cet état. Nil venant d'un relais d'avant.
    var at: Int?

    var arrival: Date? { eta.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    var isOver: Bool { step == "ready" || step == "failed" }

    /// Ce que la barre parcourt seule. Nil quand elle n'avance pas.
    var journey: ClosedRange<Date>? {
      step == "download" ? LivePace.journey(progress: progress, at: at, eta: eta) : nil
    }
  }

  /// Posée par l'app, quand c'est elle qui lance l'activité.
  var card: LiveCard?
  /// Envoyée par le serveur, quand l'app est fermée.
  var sealed: SealedLiveCard?

  /// Ce qu'il faut dessiner.
  var shown: LiveCard { card ?? opened()?.card ?? .unreadable }

  func opened() -> SealedLiveCard.Opened? {
    guard let sealed, let vault = PushKeychain() else { return nil }
    do {
      return try sealed.open(PushStore(vault: vault))
    } catch {
      NSLog("OnyxPush: activité illisible (%@)", String(describing: type(of: error)))
      return nil
    }
  }
}
