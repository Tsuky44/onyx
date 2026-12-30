import Foundation

/// Ce qu'une activité en direct montre d'un téléchargement, en plus de son
/// avancement. Ne quitte pas le téléphone en clair.
struct LiveCard: Codable, Hashable {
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

  /// Quand le trousseau ne s'ouvre pas : compte retiré, ou téléphone pas encore
  /// déverrouillé depuis son démarrage. La barre avance quand même.
  static let unreadable = LiveCard(
    account: "", thread: "", title: "Onyx", poster: nil, steps: [], words: [:])
}

/// La carte d'une activité que le serveur a lancée, telle qu'elle voyage :
/// chiffrée pour l'appareil (`StartLive`, server/push). iOS ne laisse aucun code
/// l'ouvrir en route : c'est l'extension qui dessine qui la déchiffre.
struct SealedLiveCard: Codable, Hashable {
  /// L'abonnement, qui dit quel compte a la clé (`liveStart`, relay/src).
  let s: String
  /// Le contenu `aes128gcm`, en base64url.
  let m: String

  struct Opened {
    let account: PushAccount
    let card: LiveCard
    let posterURL: URL?
    /// Ce qui prouve au serveur que l'adresse qu'on lui donne est celle de cette
    /// activité.
    let code: String
  }

  private struct Message: Decodable {
    struct Step: Decodable {
      let label: String
      let at: String?
    }

    let thread: String
    let title: String
    let poster_path: String?
    let steps: [Step]?
    let code: String
  }

  /// Nil quand le compte n'est plus sur ce téléphone, ou s'est déconnecté.
  func open(_ store: PushStore) throws -> Opened? {
    guard let message = Data(base64URL: m), let account = try store.account(subscription: s),
      !account.signedOut
    else { return nil }
    let opened = try JSONDecoder().decode(Message.self, from: account.keys.open(message))
    return Opened(
      account: account,
      card: LiveCard(
        account: account.id, thread: opened.thread, title: opened.title,
        // Trop lourde pour voyager : l'app la pose quand iOS la réveille.
        poster: store.livePoster(account: account.id, thread: opened.thread),
        steps: (opened.steps ?? []).map { step in
          LiveCard.Step(label: step.label, at: step.at.flatMap { $0.isEmpty ? nil : $0 })
        },
        words: store.liveWords()),
      posterURL: PushNotice.posterURL(opened.poster_path, width: "w154"),
      code: opened.code)
  }
}

/// Le trajet de la barre, pour que le téléphone l'anime seul entre deux
/// nouvelles du serveur.
enum LivePace {
  /// Du début au plein, en passant par [progress] à l'heure [at] : la barre part
  /// du vrai pourcentage et arrive à l'heure prévue. Nil quand rien ne dit
  /// l'heure d'arrivée.
  static func journey(progress: Int, at: Int?, eta: Int?) -> ClosedRange<Date>? {
    guard let at, let eta, eta > at, (0..<100).contains(progress) else { return nil }
    let left = Double(eta - at)
    let gone = left * Double(progress) / Double(100 - progress)
    return Date(timeIntervalSince1970: Double(at) - gone)...Date(
      timeIntervalSince1970: Double(eta))
  }
}
