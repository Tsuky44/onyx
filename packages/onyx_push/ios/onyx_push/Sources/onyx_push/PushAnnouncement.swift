import Foundation

/// Un message d'Apple, ouvert et prêt à s'afficher.
struct PushAnnouncement: Equatable {
  let title: String
  let body: String
  let posterURL: URL?
  /// Une étape qui avance, ou une sorte que l'appareil a coupée mais que son
  /// serveur envoie encore. iOS ne laisse pas la cacher : elle arrive sans son
  /// ni bandeau.
  let quiet: Bool
  let opened: OpenedNotice
  /// La demande dont elle parle, sous son nom dans [LiveShelf]. Nil ailleurs.
  let liveID: String?

  /// Les champs que le relais ajoute au message (`relay/src/apns.ts`).
  static let subscriptionField = "s"
  static let messageField = "m"

  /// Dit si une notification vient du relais.
  static func isPush(_ fields: [AnyHashable: Any]) -> Bool {
    fields[subscriptionField] is String && fields[messageField] is String
  }

  /// Nil quand rien ici n'ouvre ce message, ou ne doit le montrer : compte
  /// retiré ou déconnecté pendant que son serveur était injoignable.
  static func read(_ fields: [AnyHashable: Any], store: PushStore) throws -> PushAnnouncement? {
    guard let subscription = fields[subscriptionField] as? String,
      let sealed = (fields[messageField] as? String).flatMap({ Data(base64Encoded: $0) }),
      let account = try store.account(subscription: subscription)
    else { return nil }
    let notice = try JSONDecoder().decode(PushNotice.self, from: account.keys.open(sealed))
    // iOS montrerait quand même, sans bruit, ce que ce compte ne regarde plus.
    if account.signedOut && !account.shows(notice.kind) { return nil }
    if notice.kind == PushNotice.newRequest {
      // Annoncée quoi qu'il arrive : un oubli ne fait que la redire.
      try? store.rememberAnnounced(account: account.id, request: notice.id)
    }
    return PushAnnouncement(
      title: notice.title,
      body: notice.shownBody(pattern: account.bodyPattern),
      posterURL: notice.posterURL,
      quiet: notice.quiet || !account.shows(notice.kind),
      opened: OpenedNotice(account: account.id, notice: notice),
      liveID: notice.thread.hasPrefix("request:")
        ? LiveShelf.id(thread: notice.thread, keys: account.keys) : nil)
  }
}
