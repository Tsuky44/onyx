import Foundation

#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

/// Ce que l'activité en direct montre et que le serveur n'a pas le droit
/// d'écrire en clair, rangé dans un dossier que l'app partage avec ses
/// extensions : les affiches, les mots, et la clé des titres.
///
/// Un dossier et non le trousseau : iOS refuse le trousseau à l'extension
/// pendant qu'elle dessine une activité (erreur -25291, confirmé par Apple,
/// https://developer.apple.com/forums/thread/857673). La carte ne montrait alors
/// que « Onyx » (vu le 2026-12-30). Les clés des notifications, elles, restent au
/// trousseau.
struct LiveShelf {
  let folder: URL

  init(folder: URL) {
    self.folder = folder
  }

  #if canImport(Darwin)
    /// Nil quand l'app a été signée sans le groupe : la carte se dessine alors
    /// sans titre ni affiche.
    init?(bundle: Bundle = .main) {
      guard let group = bundle.object(forInfoDictionaryKey: "OnyxAppGroup") as? String,
        let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
      else { return nil }
      folder = shared.appendingPathComponent("live", isDirectory: true)
    }
  #endif

  // MARK: - Les demandes

  /// Le code d'une demande, que le serveur calcule de son côté (`liveID`,
  /// server/push/live_board.go) avec la clé que le téléphone lui a donnée.
  static func id(thread: String, keys: PushKeys) -> String {
    // Sans regroupement, chaque étape a son fil : « request:movie:603|request_ready ».
    let request = thread.split(separator: "|").first.map(String.init) ?? thread
    return Data(derived("live:" + request, keys).prefix(9)).base64URL
  }

  private static func derived(_ use: String, _ keys: PushKeys) -> Data {
    Data(
      HMAC<SHA256>.authenticationCode(
        for: Data(use.utf8), using: SymmetricKey(data: Data(keys.auth.base64URL.utf8))))
  }

  /// La demande telle que l'app l'a rangée.
  func card(_ id: String) -> LiveCard? { id.isEmpty ? nil : read(id + ".json") }

  func save(_ card: LiveCard, id: String) throws {
    if self.card(id) != card { try write(JSONEncoder().encode(card), to: id + ".json") }
  }

  /// `banner` : le haut de l'affiche, large. `island` : la même, cadrée pour laisser
  /// les visages sous la caméra. `thumb` : l'affiche entière, petite.
  enum Picture: String, CaseIterable {
    case banner, island, thumb
  }

  func picture(_ kind: Picture, _ id: String) -> Data? {
    id.isEmpty ? nil : try? Data(contentsOf: file("\(id).\(kind.rawValue).jpg"))
  }

  func save(_ picture: Data, as kind: Picture, id: String) throws {
    try write(picture, to: "\(id).\(kind.rawValue).jpg")
  }

  func hasPictures(_ id: String) -> Bool {
    Picture.allCases.allSatisfy { picture($0, id) != nil }
  }

  /// Oublie les demandes qui n'ont pas bougé depuis [limit].
  func prune(before limit: Date) {
    let files = FileManager.default
    let saved = try? files.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
    for file in saved ?? [] where !Self.settings.contains(file.lastPathComponent) {
      let date = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      if let date, date < limit { try? files.removeItem(at: file) }
    }
  }

  // MARK: - Les titres qui voyagent

  /// Garde de quoi ouvrir les titres des comptes abonnés, et d'eux seuls.
  func saveKeys(of accounts: [PushAccount]) throws {
    let keys = accounts.filter { !$0.signedOut }.map { Self.derived("live card", $0.keys) }
    if self.keys() != keys { try write(JSONEncoder().encode(keys), to: Self.keysName) }
  }

  private func keys() -> [Data] { read(Self.keysName) ?? [] }

  private struct Title: Decodable {
    let t: String
    let s: [[String]]?
  }

  /// Ouvre la carte qu'a fermée `sealTitle` (server/push/live_title.go). Nil
  /// quand aucun compte du téléphone n'en a la clé.
  func open(_ sealed: String) -> LiveCard? {
    guard let data = Data(base64URL: sealed), let box = try? AES.GCM.SealedBox(combined: data)
    else { return nil }
    for key in keys() {
      guard let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key)),
        let title = try? JSONDecoder().decode(Title.self, from: plain)
      else { continue }
      return LiveCard(
        title: title.t,
        steps: (title.s ?? []).filter { !$0.isEmpty }.map { step in
          LiveCard.Step(label: step[0], at: step.dropFirst().first { !$0.isEmpty })
        })
    }
    return nil
  }

  // MARK: - Les mots

  private static let wordsName = "words.json"
  private static let keysName = "keys.json"
  private static let settings = [wordsName, keysName]

  /// Les mots de chaque étape, dans la langue de l'app.
  func saveWords(_ words: [String: String]) throws {
    if self.words() != words { try write(JSONEncoder().encode(words), to: Self.wordsName) }
  }

  func words() -> [String: String] { read(Self.wordsName) ?? [:] }

  // MARK: - Les fichiers

  private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

  private func read<Value: Decodable>(_ name: String) -> Value? {
    (try? Data(contentsOf: file(name))).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
  }

  private func write(_ data: Data, to name: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var options: Data.WritingOptions = [.atomic]
    #if canImport(Darwin)
      // La carte se dessine surtout écran verrouillé.
      options.insert(.completeFileProtectionUntilFirstUserAuthentication)
    #endif
    try data.write(to: file(name), options: options)
  }
}
