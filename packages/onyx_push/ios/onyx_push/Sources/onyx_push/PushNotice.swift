import Foundation

/// Ce que le serveur a chiffré pour l'appareil. Voir
/// `contract/push_message.json`.
struct PushNotice: Codable, Equatable {
  static let newRequest = "new_request"

  /// Une étape du parcours d'une demande, et son heure (« 20:41 ») quand elle
  /// est passée.
  struct Step: Codable, Equatable {
    let label: String
    let at: String?
    /// `done`, `current`, `todo` ou `failed`.
    let state: String
  }

  struct Fact: Codable, Equatable {
    let label: String
    let value: String
  }

  struct Action: Codable, Equatable {
    let id: String
    let label: String
  }

  let kind: String
  /// La demande, dans le flux que l'app relève. 0 quand il n'y en a pas.
  let id: Int
  let title: String
  let body: String
  let mediaType: String
  /// Le nom du film ou de la série, là où [title] est une phrase.
  let mediaTitle: String
  let tmdbId: Int
  let posterPath: String?
  let category: String
  /// Ce qui n'a qu'une notification : une demande garde la sienne jusqu'au bout.
  let thread: String
  /// L'écran qu'ouvre la notification, tel que le serveur le nomme.
  let route: String
  let steps: [Step]
  let facts: [Fact]
  let actions: [Action]
  /// De 0 à 100, ou nil quand rien ne se télécharge.
  let progress: Int?
  /// Une étape qui avance : elle met à jour sans sonner.
  let quiet: Bool

  private enum CodingKeys: String, CodingKey {
    case kind = "kind"
    case id = "id"
    case title = "title"
    case body = "body"
    case mediaType = "media_type"
    case mediaTitle = "media_title"
    case tmdbId = "tmdb_id"
    case posterPath = "poster_path"
    case category = "category"
    case thread = "thread"
    case route = "route"
    case steps = "steps"
    case facts = "facts"
    case actions = "actions"
    case progress = "progress"
    case quiet = "quiet"
  }

  /// Un serveur plus ancien n'envoie que les premiers champs.
  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    kind = try fields.decode(String.self, forKey: .kind)
    id = try fields.decode(Int.self, forKey: .id)
    title = try fields.decode(String.self, forKey: .title)
    body = try fields.decode(String.self, forKey: .body)
    mediaType = try fields.decode(String.self, forKey: .mediaType)
    mediaTitle = try fields.decodeIfPresent(String.self, forKey: .mediaTitle) ?? ""
    tmdbId = try fields.decode(Int.self, forKey: .tmdbId)
    posterPath = try fields.decodeIfPresent(String.self, forKey: .posterPath)
    category = try fields.decodeIfPresent(String.self, forKey: .category) ?? ""
    thread = try fields.decodeIfPresent(String.self, forKey: .thread) ?? ""
    route = try fields.decodeIfPresent(String.self, forKey: .route) ?? ""
    steps = try fields.decodeIfPresent([Step].self, forKey: .steps) ?? []
    facts = try fields.decodeIfPresent([Fact].self, forKey: .facts) ?? []
    actions = try fields.decodeIfPresent([Action].self, forKey: .actions) ?? []
    progress = try fields.decodeIfPresent(Int.self, forKey: .progress)
    quiet = try fields.decodeIfPresent(Bool.self, forKey: .quiet) ?? false
  }

  /// L'adresse de l'affiche, comme `tmdbImageUrl` du Dart. Assez large pour la
  /// grande image de l'appui long.
  var posterURL: URL? {
    let path = posterPath?.trimmingCharacters(in: .whitespaces) ?? ""
    if path.isEmpty { return nil }
    if path.hasPrefix("https://") || path.hasPrefix("http://") { return URL(string: path) }
    return URL(string: "https://image.tmdb.org/t/p/w500" + path)
  }
}

/// Un message ouvert, tel que l'extension le joint à la notification : la carte
/// de l'appui long le montre, et l'app sait où aller quand on la touche. Il ne
/// quitte pas le téléphone.
struct OpenedNotice: Codable, Equatable {
  /// La catégorie d'iOS qui fait apparaître la carte
  /// (`app/ios/NoticeContent/Info.plist`).
  static let category = "onyx_notice"
  private static let field = "onyx"

  let account: String
  let notice: PushNotice

  func attach(to fields: inout [AnyHashable: Any]) throws {
    fields[Self.field] = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
  }

  /// Nil pour une notification qui n'a pas pu être ouverte.
  static func read(_ fields: [AnyHashable: Any]) -> OpenedNotice? {
    (fields[field] as? String).flatMap {
      try? JSONDecoder().decode(OpenedNotice.self, from: Data($0.utf8))
    }
  }

  /// Vrai quand [other] parle de la même chose pour le même compte.
  func replaces(_ other: OpenedNotice) -> Bool {
    !notice.thread.isEmpty && account == other.account && notice.thread == other.notice.thread
  }
}
