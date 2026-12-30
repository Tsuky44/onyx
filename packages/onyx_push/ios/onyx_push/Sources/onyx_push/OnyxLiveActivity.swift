import ActivityKit
import Foundation

/// Les demandes d'un compte, suivies sur l'écran verrouillé et dans la Dynamic
/// Island. Une seule activité pour toutes : iOS n'en montre qu'une par app.
///
/// Compilé dans l'app et dans l'extension `OnyxLive`, qui le dessine : iOS les
/// relie par le nom de ce type, que le relais écrit aussi (`attributes-type`).
///
/// Le relais, qui ne peut pas chiffrer les mises à jour, n'envoie que
/// [ContentState] : des nombres, des noms de code et des titres déjà chiffrés
/// (`livePayload`, relay/src). L'extension les ouvre avec [LiveShelf].
struct OnyxLiveActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// De 0 à 100, toutes demandes confondues.
    var progress: Int
    /// `download`, `stalled`, `import`, `ready` ou `failed`.
    var step: String
    /// L'arrivée prévue, en secondes Unix.
    var eta: Int?
    /// L'heure de cet état. Nil quand c'est l'app qui l'a écrit.
    var at: Int?
    var items: [Item]?
    /// Les demandes qui ne tiennent pas dans [items].
    var more: Int?

    /// Toujours au moins une : un relais d'avant ne les détaille pas.
    var shown: [Item] {
      if let items, !items.isEmpty { return items }
      return [Item(id: "", progress: progress, step: step, eta: eta)]
    }

    var count: Int { shown.count + (more ?? 0) }
  }

  struct Item: Codable, Hashable {
    /// Son nom dans [LiveShelf].
    var id: String
    var progress: Int
    var step: String
    var eta: Int?
    /// Son titre, chiffré pour [LiveShelf.open].
    var card: String?

    var arrival: Date? { eta.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    var isOver: Bool { step == "ready" || step == "failed" }

    var isMoving: Bool { step == "download" || step == "import" }
    var hasPercent: Bool { Self.hasPercent(step, progress) }

    static func isDownload(_ step: String) -> Bool { step == "download" || step == "stalled" }

    /// Un rangement à « 100 % » est celui d'un compagnon qui n'en dit pas
    /// l'avancement, ou qui a tout copié : le nombre n'apprend rien.
    static func hasPercent(_ step: String, _ progress: Int) -> Bool {
      isDownload(step) || (step == "import" && progress < 100)
    }

    /// Ce que la barre de l'étape parcourt seule, jusqu'à [end] ou à défaut
    /// jusqu'à l'arrivée. Nil quand elle n'avance pas.
    func journey(from at: Int?, to end: Int?) -> ClosedRange<Date>? {
      isMoving ? LivePace.journey(progress: progress, at: at, eta: end ?? eta) : nil
    }
  }

  /// Le compte, quand c'est l'app qui a lancé l'activité.
  var account: String?
  /// Ce qu'a envoyé le serveur, quand c'est lui.
  var sealed: SealedLiveCard?
}
