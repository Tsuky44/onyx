import Foundation

/// Ce qu'une activité en direct montre d'une demande, en plus de son
/// avancement. Ne quitte pas le téléphone en clair ([LiveShelf]).
struct LiveCard: Codable, Hashable {
  struct Step: Codable, Hashable {
    let label: String
    /// « 20:41 », pour les étapes déjà passées.
    let at: String?
  }

  let title: String
  let steps: [Step]
  /// La fin de l'étape en cours, en secondes Unix : sa barre s'y remplit, quand
  /// « Prêt vers » compte aussi le rangement.
  var stageEnd: Int?
}

/// La demande qui a fait naître une activité lancée par le serveur, telle
/// qu'elle voyage : chiffrée pour l'appareil (`StartLive`, server/push). L'app,
/// qu'iOS réveille, l'ouvre pour répondre au serveur et chercher l'affiche.
struct SealedLiveCard: Codable, Hashable {
  /// L'abonnement, qui dit quel compte a la clé (`liveStart`, relay/src).
  let s: String
  /// Le contenu `aes128gcm`, en base64url.
  let m: String

  struct Opened {
    let account: PushAccount
    let thread: String
    /// Son nom dans [LiveShelf].
    let id: String
    let card: LiveCard
    let posterURL: URL?
    let backdropURL: URL?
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
    let backdrop_path: String?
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
      thread: opened.thread,
      id: LiveShelf.id(thread: opened.thread, keys: account.keys),
      card: LiveCard(
        title: opened.title,
        steps: (opened.steps ?? []).map { step in
          LiveCard.Step(label: step.label, at: step.at.flatMap { $0.isEmpty ? nil : $0 })
        }),
      posterURL: PushNotice.posterURL(opened.poster_path, width: "w500"),
      backdropURL: PushNotice.posterURL(opened.backdrop_path, width: "w780"),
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
