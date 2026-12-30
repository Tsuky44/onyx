import Foundation

/// Un compte abonné, tel que l'app l'a réglé.
struct PushAccount: Codable, Equatable {
  let id: String
  /// Ce qu'Apple voit à la place du compte : 16 octets au hasard, en base64url.
  let subscription: String
  /// La clé publique du serveur pour laquelle l'abonnement vaut.
  let vapid: String
  let keys: PushKeys
  var kinds: Set<String>
  /// « {0} — sur Chez Paul », ou nil quand l'appareil n'a qu'un serveur. Ne sert
  /// qu'aux messages qui le demandent (`PushNotice.nameServer`).
  var bodyPattern: String?
  /// L'adresse du serveur, pour lui répondre sans le moteur Flutter
  /// (`LiveActivities.claim`).
  var server: String?

  /// La sorte qui les vaut toutes : le serveur du compte tient les réglages.
  static let everyKind = "*"

  func shows(_ kind: String) -> Bool {
    kinds.contains(Self.everyKind) || kinds.contains(kind)
  }

  /// Déconnecté de l'appareil : seul un nouveau mot de passe le concerne encore.
  var signedOut: Bool { kinds == [PushNotice.passwordReset] }
}

/// Où ranger les abonnements. Le trousseau sur l'appareil, la mémoire dans les
/// tests.
protocol PushVault {
  func read(_ name: String) throws -> Data?
  func write(_ name: String, _ value: Data) throws
  func remove(_ name: String) throws
  func names() throws -> [String]
}

/// Ce que l'app et son extension partagent : l'app abonne, l'extension ouvre
/// les messages, dans un autre processus et souvent app fermée.
final class PushStore {
  private let vault: PushVault
  private static let lock = NSLock()
  private static let accountPrefix = "account:"
  private static let announcedName = "announced"
  private static let maxAnnounced = 200
  private static let liveWordsName = "live_words"
  private static let livePosterPrefix = "live_poster:"

  init(vault: PushVault) {
    self.vault = vault
  }

  func accounts() throws -> [PushAccount] {
    try Self.lock.withLock { try readAccounts() }
  }

  func account(subscription: String) throws -> PushAccount? {
    try accounts().first { $0.subscription == subscription }
  }

  /// Écrit les réglages d'un compte. Ses clés restent, sauf si celle du serveur
  /// a changé : des messages en route se liraient encore.
  func configure(
    id: String, vapid: String, kinds: Set<String>, bodyPattern: String?, server: String? = nil
  ) throws -> PushAccount {
    try Self.lock.withLock {
      let known = try readAccounts().first { $0.id == id && $0.vapid == vapid }
      let account = PushAccount(
        id: id,
        subscription: known?.subscription ?? Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }).base64URL,
        vapid: vapid,
        keys: known?.keys ?? .random(),
        kinds: kinds,
        bodyPattern: bodyPattern,
        server: server)
      if account != known { try write(account) }
      return account
    }
  }

  func account(id: String) throws -> PushAccount? {
    try accounts().first { $0.id == id }
  }

  /// Vaut tout de suite, serveur joignable ou non. Un compte dont le serveur
  /// tient les réglages garde les siens.
  func setKinds(_ kinds: Set<String>) throws {
    try Self.lock.withLock {
      for var account in try readAccounts()
      where account.kinds != kinds && !account.signedOut
        && !account.kinds.contains(PushAccount.everyKind)
      {
        account.kinds = kinds
        try write(account)
      }
    }
  }

  /// Garde les clés d'un compte déconnecté, pour qu'un administrateur puisse lui
  /// proposer un nouveau mot de passe. Il ne montre plus rien d'autre.
  func signOut(_ id: String) throws {
    try Self.lock.withLock {
      guard var account = try readAccounts().first(where: { $0.id == id }), !account.signedOut
      else { return }
      account.kinds = [PushNotice.passwordReset]
      try write(account)
    }
  }

  func remove(_ id: String) throws {
    try Self.lock.withLock { try vault.remove(Self.accountPrefix + id) }
  }

  // MARK: - Les activités en direct

  /// Les mots d'une carte que le serveur lance : ils sont de l'app, dans sa
  /// langue, et n'ont pas à voyager.
  func saveLiveWords(_ words: [String: String]) throws {
    try Self.lock.withLock { try vault.write(Self.liveWordsName, JSONEncoder().encode(words)) }
  }

  func liveWords() -> [String: String] {
    // Sans eux, la barre et le pourcentage disent encore l'essentiel.
    Self.lock.withLock {
      (try? vault.read(Self.liveWordsName)).flatMap {
        try? JSONDecoder().decode([String: String].self, from: $0)
      } ?? [:]
    }
  }

  /// Dans le trousseau, faute d'un dossier commun : l'extension qui dessine n'a
  /// que lui en partage avec l'app. Deux kilo-octets, le temps du téléchargement.
  func saveLivePoster(_ poster: Data, account: String, thread: String) throws {
    try Self.lock.withLock { try vault.write(Self.posterName(account, thread), poster) }
  }

  func livePoster(account: String, thread: String) -> Data? {
    Self.lock.withLock { try? vault.read(Self.posterName(account, thread)) }
  }

  /// Oublie les affiches de ce que le compte ne télécharge plus.
  func keepLivePosters(_ threads: Set<String>, account: String) throws {
    let kept = Set(threads.map { Self.posterName(account, $0) })
    try Self.lock.withLock {
      for name in try vault.names()
      where name.hasPrefix(Self.posterName(account, "")) && !kept.contains(name) {
        try vault.remove(name)
      }
    }
  }

  private static func posterName(_ account: String, _ thread: String) -> String {
    livePosterPrefix + account + "|" + thread
  }

  /// Retient une demande annoncée, pour que l'app ne la redise pas en relevant
  /// le flux.
  func rememberAnnounced(account: String, request: Int) throws {
    try Self.lock.withLock {
      let entry = "\(account)|\(request)"
      let kept = try readAnnounced().filter { $0 != entry }.suffix(Self.maxAnnounced - 1) + [entry]
      try vault.write(Self.announcedName, JSONEncoder().encode(Array(kept)))
    }
  }

  func announced(account: String) throws -> [Int] {
    try Self.lock.withLock {
      try readAnnounced().compactMap { entry in
        guard let bar = entry.lastIndex(of: "|"), entry[..<bar] == account else { return nil }
        return Int(entry[entry.index(after: bar)...])
      }
    }
  }

  private func readAccounts() throws -> [PushAccount] {
    try vault.names().filter { $0.hasPrefix(Self.accountPrefix) }.compactMap { name in
      // Illisible : l'app réabonne le compte à son prochain lancement.
      try vault.read(name).flatMap { try? JSONDecoder().decode(PushAccount.self, from: $0) }
    }
  }

  private func write(_ account: PushAccount) throws {
    try vault.write(Self.accountPrefix + account.id, JSONEncoder().encode(account))
  }

  private func readAnnounced() throws -> [String] {
    // Liste perdue : au pire, une demande est annoncée deux fois.
    try vault.read(Self.announcedName).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
      ?? []
  }
}
