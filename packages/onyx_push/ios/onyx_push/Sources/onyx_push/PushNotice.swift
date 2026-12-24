import Foundation

/// Ce que le serveur a chiffré pour l'appareil. Voir
/// `contract/push_message.json`.
struct PushNotice: Decodable, Equatable {
  static let newRequest = "new_request"

  let kind: String
  /// La demande, dans le flux que l'app relève. 0 quand il n'y en a pas.
  let id: Int
  let title: String
  let body: String
  let mediaType: String
  let tmdbId: Int
  let posterPath: String?

  private enum CodingKeys: String, CodingKey {
    case kind = "kind"
    case id = "id"
    case title = "title"
    case body = "body"
    case mediaType = "media_type"
    case tmdbId = "tmdb_id"
    case posterPath = "poster_path"
  }

  /// L'adresse de l'affiche, comme `tmdbImageUrl` du Dart.
  var posterURL: URL? {
    let path = posterPath?.trimmingCharacters(in: .whitespaces) ?? ""
    if path.isEmpty { return nil }
    if path.hasPrefix("https://") || path.hasPrefix("http://") { return URL(string: path) }
    return URL(string: "https://image.tmdb.org/t/p/w342" + path)
  }
}

/// Un message d'Apple, ouvert et prêt à s'afficher.
struct PushAnnouncement: Equatable {
  let title: String
  let body: String
  let posterURL: URL?
  /// Une sorte que l'appareil a coupée, mais que son serveur envoie encore. iOS
  /// ne laisse pas la cacher : elle arrive sans son ni bandeau.
  let quiet: Bool

  /// Les champs que le relais ajoute au message (`relay/src/apns.ts`).
  static let subscriptionField = "s"
  static let messageField = "m"

  /// Dit si une notification vient du relais.
  static func isPush(_ fields: [AnyHashable: Any]) -> Bool {
    fields[subscriptionField] is String && fields[messageField] is String
  }

  /// Nil quand rien ici n'ouvre ce message : compte retiré de l'appareil
  /// pendant que son serveur était injoignable.
  static func read(_ fields: [AnyHashable: Any], store: PushStore) throws -> PushAnnouncement? {
    guard let subscription = fields[subscriptionField] as? String,
      let sealed = (fields[messageField] as? String).flatMap({ Data(base64Encoded: $0) }),
      let account = try store.account(subscription: subscription)
    else { return nil }
    let notice = try JSONDecoder().decode(PushNotice.self, from: account.keys.open(sealed))
    if notice.kind == PushNotice.newRequest {
      // Annoncée quoi qu'il arrive : un oubli ne fait que la redire.
      try? store.rememberAnnounced(account: account.id, request: notice.id)
    }
    return PushAnnouncement(
      title: notice.title,
      body: account.bodyPattern?.replacingOccurrences(of: "{0}", with: notice.body) ?? notice.body,
      posterURL: notice.posterURL,
      quiet: !account.kinds.contains(notice.kind))
  }
}
