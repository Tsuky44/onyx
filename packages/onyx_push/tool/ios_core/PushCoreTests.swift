import Foundation
import XCTest

@testable import PushCore

private final class MemoryVault: PushVault {
  var items: [String: Data] = [:]
  func read(_ name: String) -> Data? { items[name] }
  func write(_ name: String, _ value: Data) { items[name] = value }
  func remove(_ name: String) { items[name] = nil }
  func names() -> [String] { Array(items.keys) }
}

/// L'exemple de la RFC 8291, annexe A : celui de `server/webpush`.
private let rfcKeys = PushKeys(
  privateKey: Data(base64URL: "q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94")!,
  auth: Data(base64URL: "BTBZMqHH6r4Tts7J_aSIgg")!)
private let rfcMessage = Data(
  base64URL: "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml"
    + "mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT"
    + "pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN")!

final class PushCoreTests: XCTestCase {
  private let vault = MemoryVault()
  private lazy var store = PushStore(vault: vault)

  func testOpensTheMessageOfTheStandard() throws {
    XCTAssertEqual(
      String(decoding: try rfcKeys.open(rfcMessage), as: UTF8.self),
      "When I grow up, I want to be a watermelon")
    XCTAssertEqual(
      try rfcKeys.publicKey().base64URL,
      "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4")
  }

  func testRefusesAnythingElseWithoutCrashing() {
    XCTAssertThrowsError(try PushKeys.random().open(rfcMessage))
    var touched = rfcMessage
    touched[touched.count - 1] ^= 1
    XCTAssertThrowsError(try rfcKeys.open(touched))
    for length in 0..<rfcMessage.count {
      XCTAssertThrowsError(try rfcKeys.open(rfcMessage.prefix(length)))
    }
  }

  func testKeysAreNewAndUsable() throws {
    let keys = PushKeys.random()
    XCTAssertNotEqual(keys, .random())
    XCTAssertEqual(keys.auth.count, 16)
    XCTAssertEqual(try keys.publicKey().count, 65)
  }

  func testAnAccountKeepsItsKeysUntilItsServerChanges() throws {
    let first = try store.configure(id: "a", vapid: "v1", kinds: ["x"], bodyPattern: nil)
    XCTAssertEqual(Data(base64URL: first.subscription)?.count, 16)
    let again = try store.configure(id: "a", vapid: "v1", kinds: ["y"], bodyPattern: "{0} !")
    XCTAssertEqual(again.keys, first.keys)
    XCTAssertEqual(again.subscription, first.subscription)
    XCTAssertEqual(try store.accounts(), [again])
    let moved = try store.configure(id: "a", vapid: "v2", kinds: ["y"], bodyPattern: nil)
    XCTAssertNotEqual(moved.keys, first.keys)
    XCTAssertNotEqual(moved.subscription, first.subscription)
    XCTAssertEqual(try store.accounts(), [moved])
    try store.remove("a")
    XCTAssertEqual(try store.accounts(), [])
  }

  func testAnUnreadableAccountIsSkipped() throws {
    vault.items["account:cassé"] = Data("non".utf8)
    let good = try store.configure(id: "a", vapid: "v", kinds: [], bodyPattern: nil)
    XCTAssertEqual(try store.accounts(), [good])
  }

  func testAnnouncedRequestsAreRememberedPerAccount() throws {
    for id in 1...250 { try store.rememberAnnounced(account: "a|b", request: id) }
    try store.rememberAnnounced(account: "a", request: 7)
    try store.rememberAnnounced(account: "a", request: 7)
    XCTAssertEqual(try store.announced(account: "a"), [7])
    let kept = try store.announced(account: "a|b")
    XCTAssertEqual(kept.last, 250)
    XCTAssertEqual(kept.count, 199)
  }

  /// Les champs du relais autour d'un message que `server/webpush` a chiffré.
  private func announcement(kinds: Set<String>, pattern: String?) throws -> PushAnnouncement? {
    let sealed = try JSONDecoder().decode(
      Sealed.self, from: Data(contentsOf: URL(fileURLWithPath: "sealed.json")))
    let account = PushAccount(
      id: "home", subscription: "s1", vapid: "v", keys: rfcKeys, kinds: kinds, bodyPattern: pattern)
    vault.items["account:home"] = try JSONEncoder().encode(account)
    let fields: [AnyHashable: Any] = ["s": "s1", "m": sealed.message]
    XCTAssertTrue(PushAnnouncement.isPush(fields))
    return try PushAnnouncement.read(fields, store: store)
  }
  private struct Sealed: Decodable {
    let message: String
    let live: String
    let title: String
  }

  func testOpensTheCardOfALiveActivityTheServerStarted() throws {
    let sealed = try JSONDecoder().decode(
      Sealed.self, from: Data(contentsOf: URL(fileURLWithPath: "sealed.json")))
    var account = PushAccount(
      id: "home", subscription: "s1", vapid: "v", keys: rfcKeys, kinds: ["*"], bodyPattern: nil)
    account.server = "http://maison"
    vault.items["account:home"] = try JSONEncoder().encode(account)
    let travelling = SealedLiveCard(s: "s1", m: sealed.live)

    let opened = try XCTUnwrap(travelling.open(store))
    XCTAssertEqual(opened.card.title, "Les Marées noires")
    XCTAssertEqual(opened.id, LiveShelf.id(thread: "request:movie:603", keys: rfcKeys))
    XCTAssertEqual(opened.card.steps.map(\.at), ["20:41", nil])
    XCTAssertEqual(opened.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/m.jpg")
    XCTAssertEqual(opened.code, "ABC")
    XCTAssertEqual(opened.account.server, "http://maison")

    XCTAssertNil(try SealedLiveCard(s: "autre", m: sealed.live).open(store))
    try store.signOut("home")
    XCTAssertNil(try travelling.open(store))
  }

  private func shelf() -> LiveShelf {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    return LiveShelf(folder: folder)
  }

  /// Le titre que `sealTitle` a fermé s'ouvre sans le trousseau, et seulement
  /// pour un compte encore connecté.
  func testTheShelfOpensTheTitlesOfTheServer() throws {
    let sealed = try JSONDecoder().decode(
      Sealed.self, from: Data(contentsOf: URL(fileURLWithPath: "sealed.json")))
    let shelf = shelf()
    XCTAssertNil(shelf.open(sealed.title))
    func account(_ id: String, _ keys: PushKeys, kinds: Set<String> = ["*"]) -> PushAccount {
      PushAccount(id: id, subscription: id, vapid: "v", keys: keys, kinds: kinds, bodyPattern: nil)
    }
    try shelf.saveKeys(of: [account("autre", .random()), account("home", rfcKeys)])
    let card = try XCTUnwrap(shelf.open(sealed.title))
    XCTAssertEqual(card.title, "Les Marées noires")
    XCTAssertEqual(card.steps.map(\.label), ["Demandée", "Prête"])
    XCTAssertEqual(card.steps.map(\.at), ["20:41", nil])
    XCTAssertEqual(card.stageEnd, 1_798_663_200)
    XCTAssertNil(shelf.open("AAAA"))
    try shelf.saveKeys(of: [account("home", rfcKeys, kinds: ["password_reset"])])
    XCTAssertNil(shelf.open(sealed.title))
  }

  /// Le même code que `TestTheLiveIDIsTheOneThePhoneComputes` (server/push).
  func testARequestHasTheNameTheServerGivesIt() {
    let id = LiveShelf.id(thread: "request:movie:603", keys: rfcKeys)
    XCTAssertEqual(id, "aw-wCZqqHxsr")
    XCTAssertEqual(LiveShelf.id(thread: "request:movie:603|request_ready", keys: rfcKeys), id)
    XCTAssertNotEqual(LiveShelf.id(thread: "request:movie:604", keys: rfcKeys), id)
  }

  func testTheShelfForgetsOldRequestsButNotItsSettings() throws {
    let shelf = shelf()
    let card = LiveCard(title: "Dune", steps: [])
    try shelf.saveWords(["ready": "Disponible"])
    try shelf.save(card, id: "a")
    for kind in LiveShelf.Picture.allCases { try shelf.save(Data([1]), as: kind, id: "a") }
    XCTAssertEqual(shelf.card("a"), card)
    XCTAssertTrue(shelf.hasPictures("a"))
    XCTAssertNil(shelf.card(""))
    shelf.prune(before: Date(timeIntervalSinceNow: -60))
    XCTAssertNotNil(shelf.card("a"))
    shelf.prune(before: Date(timeIntervalSinceNow: 60))
    XCTAssertNil(shelf.card("a"))
    XCTAssertFalse(shelf.hasPictures("a"))
    XCTAssertEqual(shelf.words(), ["ready": "Disponible"])
  }

  /// La barre passe par le vrai pourcentage à l'heure de la nouvelle, et arrive
  /// à l'heure prévue.
  func testTheBarGlidesFromTheRealPercentToTheArrival() throws {
    for (progress, at, eta) in [(0, 1000, 1600), (25, 1000, 1300), (99, 1000, 1001)] {
      let journey = try XCTUnwrap(LivePace.journey(progress: progress, at: at, eta: eta))
      let start = journey.lowerBound.timeIntervalSince1970
      let end = journey.upperBound.timeIntervalSince1970
      XCTAssertEqual(end, Double(eta))
      XCTAssertEqual((Double(at) - start) / (end - start), Double(progress) / 100, accuracy: 0.0001)
    }
    XCTAssertNil(LivePace.journey(progress: 25, at: nil, eta: 1300))
    XCTAssertNil(LivePace.journey(progress: 25, at: 1000, eta: nil))
    XCTAssertNil(LivePace.journey(progress: 25, at: 1000, eta: 1000))
    XCTAssertNil(LivePace.journey(progress: 100, at: 1000, eta: 1300))
  }

  func testReadsWhatTheServerSends() throws {
    let shown = try announcement(kinds: ["new_request"], pattern: "{0} — sur Chez Paul")
    XCTAssertEqual(shown?.title, "Nouvelle demande de Léa")
    XCTAssertEqual(shown?.body, "Dune · Film — sur Chez Paul")
    XCTAssertEqual(shown?.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/dune.jpg")
    XCTAssertEqual(shown?.quiet, false)
    XCTAssertEqual(try store.announced(account: "home"), [12])
  }

  func testAKindTurnedOffIsQuiet() throws {
    let shown = try announcement(kinds: ["request_update"], pattern: nil)
    XCTAssertEqual(shown?.body, "Dune · Film")
    XCTAssertEqual(shown?.quiet, true)
  }

  /// « — sur Chez Paul » ne s'ajoute que si le groupe l'a demandé.
  func testTheServerIsNamedOnlyWhenAsked() throws {
    func body(_ asked: [String: Any]) throws -> String {
      let fields: [String: Any] = [
        "kind": "k", "id": 0, "title": "t", "body": "Dune · Film", "media_type": "movie", "tmdb_id": 1,
      ].merging(asked) { $1 }
      return try JSONDecoder().decode(
        PushNotice.self, from: JSONSerialization.data(withJSONObject: fields)
      ).shownBody(pattern: "{0} — sur Chez Paul")
    }
    XCTAssertEqual(try body([:]), "Dune · Film")
    XCTAssertEqual(try body(["name_server": true]), "Dune · Film — sur Chez Paul")
  }

  /// Le serveur du compte tient les réglages : ce qu'il envoie se montre.
  func testAnAccountWithServerSettingsShowsEveryKind() throws {
    XCTAssertEqual(try announcement(kinds: ["*"], pattern: nil)?.quiet, false)
    try store.setKinds(["request_update"])
    XCTAssertEqual(try store.account(id: "home")?.kinds, ["*"])
  }

  /// Déconnecté, le compte garde ses clés mais ne lit plus qu'un nouveau mot de
  /// passe, même si son serveur n'a pas su la déconnexion.
  func testASignedOutAccountOnlyReadsAPasswordReset() throws {
    _ = try announcement(kinds: ["*"], pattern: nil)
    let keys = try store.account(id: "home")?.keys
    try store.signOut("home")
    try store.setKinds(["new_request"])
    let account = try store.account(id: "home")
    XCTAssertEqual(account?.kinds, ["password_reset"])
    XCTAssertEqual(account?.keys, keys)
    XCTAssertNil(try announcement(kinds: ["password_reset"], pattern: nil))
    // Reconnecté, il retrouve tout avec les mêmes clés.
    let back = try store.configure(id: "home", vapid: "v", kinds: ["*"], bodyPattern: nil)
    XCTAssertEqual(back.keys, keys)
    XCTAssertFalse(back.signedOut)
  }

  func testTheNextStepReplacesThePreviousOne() throws {
    func opened(_ kind: String, _ thread: String, account: String = "a") throws -> OpenedNotice {
      let fields: [String: Any] = [
        "kind": kind, "id": 0, "title": "t", "body": "b", "media_type": "movie", "tmdb_id": 1,
        "thread": thread, "steps": [["label": "Demandée", "at": "20:41", "state": "done"]],
        "progress": 64, "quiet": true,
      ]
      let notice = try JSONDecoder().decode(
        PushNotice.self, from: JSONSerialization.data(withJSONObject: fields))
      return OpenedNotice(account: account, notice: notice)
    }
    let ready = try opened("request_ready", "request:movie:1")
    XCTAssertTrue(ready.replaces(try opened("request_progress", "request:movie:1")))
    XCTAssertFalse(ready.replaces(try opened("request_ready", "request:movie:2")))
    XCTAssertFalse(ready.replaces(try opened("request_ready", "request:movie:1", account: "b")))
    XCTAssertFalse(try opened("x", "").replaces(try opened("x", "")))

    var fields: [AnyHashable: Any] = ["s": "s1"]
    try ready.attach(to: &fields)
    XCTAssertEqual(OpenedNotice.read(fields), ready)
    XCTAssertNil(OpenedNotice.read(["s": "s1"]))
  }

  func testAnUnknownSubscriptionIsNotRead() throws {
    XCTAssertNil(try PushAnnouncement.read(["s": "autre", "m": "AAAA"], store: store))
    XCTAssertNil(try PushAnnouncement.read([:], store: store))
    XCTAssertFalse(PushAnnouncement.isPush(["NotificationId": 3]))
  }
}
