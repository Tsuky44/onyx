import CryptoKit
import Flutter
import UIKit
import UserNotifications

/// Le bout iOS du canal `onyx/push` (`lib/onyx_push.dart`).
///
/// Il abonne l'appareil. Les messages, eux, sont ouverts et mis en forme par
/// l'extension `NotificationService`, que iOS lance app fermée ou ouverte. Il
/// dit aussi à l'app quelle notification on vient de toucher, et lance les
/// activités en direct.
public final class OnyxPushPlugin: NSObject, FlutterPlugin {
  /// Une seule instance pour tous les moteurs : celui de la tâche de fond
  /// inscrit aussi les plugins, et Apple ne donne son jeton qu'à l'app.
  private static let shared = OnyxPushPlugin()
  private static var attached = false

  private lazy var token = MainActor.assumeIsolated { AppleToken() }
  private lazy var live = MainActor.assumeIsolated { LiveActivities() }

  /// Le canal du moteur de l'app : celui de la tâche de fond n'ouvre rien.
  private var channel: FlutterMethodChannel?
  /// La notification touchée que l'app n'a pas encore lue.
  private var tap: [String: Any]?

  /// À appeler pendant `didFinishLaunching` : iOS réveille l'app pour une
  /// activité que le serveur vient de lancer sans ouvrir d'écran, et Flutter
  /// n'inscrit alors aucun plugin.
  @MainActor
  public static func watchLiveActivities() {
    shared.shelveKeys()
    LiveShelf()?.prune(before: .now - 30 * 24 * 3600)
    shared.live.watch()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "onyx/push", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(shared, channel: channel)
    if attached { return }
    attached = true
    shared.channel = channel
    registrar.addApplicationDelegate(shared)
    Task { await PushCategory.register() }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    Task { @MainActor in
      do {
        result(try await answer(call.method, arguments))
      } catch {
        result(FlutterError(code: call.method, message: String(describing: error), details: nil))
      }
    }
  }

  private struct MissingArgument: Error {}
  private struct NotConfigured: Error {}

  @MainActor
  private func answer(_ method: String, _ arguments: [String: Any]) async throws -> Any? {
    func text(_ name: String) throws -> String {
      guard let value = arguments[name] as? String else { throw MissingArgument() }
      return value
    }
    let kinds = Set(arguments["kinds"] as? [String] ?? [])
    switch method {
    case "isAvailable":
      return await isAvailable()
    case "ensureChannel":
      // Les canaux n'existent que sur Android.
      return nil
    case "subscribe":
      return try await subscribe(
        account: text("account"), vapid: text("vapid"), kinds: kinds,
        bodyPattern: arguments["bodyPattern"] as? String,
        server: arguments["server"] as? String,
        liveWords: arguments["liveWords"] as? [String: String] ?? [:])
    case "setKinds":
      try store().setKinds(kinds)
      return nil
    case "signOut":
      try store().signOut(text("account"))
      shelveKeys()
      return nil
    case "unsubscribe":
      try store().remove(text("account"))
      shelveKeys()
      return nil
    case "takeTap":
      defer { tap = nil }
      return tap
    case "startLive":
      return try await startLive(arguments)
    case "clearLive":
      await live.clear(account: try text("account"))
      return nil
    case "accounts":
      return try store().accounts().map(\.id)
    case "announced":
      return try store().announced(account: text("account"))
    default:
      return FlutterMethodNotImplemented
    }
  }

  private func store() throws -> PushStore {
    guard let vault = PushKeychain() else { throw NotConfigured() }
    return PushStore(vault: vault)
  }

  /// De quoi ouvrir les titres de la carte en direct. Sans, elle les tait.
  private func shelveKeys() {
    do {
      try LiveShelf()?.saveKeys(of: store().accounts())
    } catch {
      NSLog("OnyxPush: clés des cartes non rangées")
    }
  }

  private func isAvailable() async -> Bool {
    guard PushRelay() != nil, PushKeychain() != nil else { return false }
    switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
    case .authorized, .provisional, .ephemeral: return true
    default: return false
    }
  }

  @MainActor
  private func subscribe(
    account id: String, vapid: String, kinds: Set<String>, bodyPattern: String?, server: String?,
    liveWords: [String: String]
  ) async throws -> [String: String] {
    guard let relay = PushRelay() else { throw NotConfigured() }
    let appleToken = try await token.get()
    let account = try store().configure(
      id: id, vapid: vapid, kinds: kinds, bodyPattern: bodyPattern, server: server)
    try? LiveShelf()?.saveWords(liveWords)
    shelveKeys()
    var address = [
      "url": try await relay.endpoint(token: appleToken, account: account),
      "p256dh": try account.keys.publicKey().base64URL,
      "auth": account.keys.auth.base64URL,
    ]
    // Absente : le serveur garde celle d'avant.
    address["liveStart"] = await live.startAddress(account: account, relay: relay)
    address["phone"] = Self.phone(for: vapid)
    return address
  }

  /// Le nom de ce téléphone, le même pour tous ses comptes d'un serveur. Brouillé
  /// avec la clé du serveur : deux serveurs ne peuvent pas le rapprocher. Il ne
  /// passe pas à un autre iPhone avec la sauvegarde.
  @MainActor
  private static func phone(for vapid: String) -> String? {
    guard let vendor = UIDevice.current.identifierForVendor else { return nil }
    return Data(SHA256.hash(data: Data("\(vendor.uuidString)|\(vapid)".utf8))).base64URL
  }

  @MainActor
  private func startLive(_ arguments: [String: Any]) async throws -> String? {
    guard let id = arguments["account"] as? String,
      let raw = arguments["downloads"] as? [[String: Any]]
    else { throw MissingArgument() }
    guard let relay = PushRelay() else { throw NotConfigured() }
    // Sans abonnement, le serveur n'a pas de quoi signer ses envois au relais.
    guard let account = try store().account(id: id) else { return nil }
    let downloads = try raw.map { fields in
      guard let thread = fields["thread"] as? String, let title = fields["title"] as? String,
        let progress = fields["progress"] as? Int, let step = fields["step"] as? String
      else { throw MissingArgument() }
      let steps = (fields["steps"] as? [[String: Any]] ?? []).compactMap { step in
        (step["label"] as? String).map { LiveCard.Step(label: $0, at: step["at"] as? String) }
      }
      return LiveActivities.Download(
        thread: thread, card: LiveCard(title: title, steps: steps),
        posterURL: (fields["poster"] as? String).flatMap(URL.init(string:)),
        backdropURL: (fields["backdrop"] as? String).flatMap(URL.init(string:)),
        progress: progress, step: step)
    }
    return try await live.start(downloads, account: account, relay: relay)
  }

  // MARK: - Ce qu'iOS dit à l'app

  public func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    MainActor.assumeIsolated { token.settle(.success(deviceToken)) }
  }

  public func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    MainActor.assumeIsolated { token.settle(.failure(error)) }
  }

  /// App ouverte, iOS ne montre rien sans cette réponse. Les autres
  /// notifications sont à `flutter_local_notifications`, qui ignore celles-ci.
  public func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard PushAnnouncement.isPush(notification.request.content.userInfo) else { return }
    // Un pourcentage qui avance ne recouvre pas l'app.
    completionHandler(
      notification.request.content.interruptionLevel == .passive
        ? [.list] : [.banner, .list, .sound])
  }

  /// Une notification touchée, ou l'un des boutons de sa carte. Celles de
  /// `flutter_local_notifications` lui restent.
  public func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let fields = response.notification.request.content.userInfo
    guard PushAnnouncement.isPush(fields) else { return }
    if response.actionIdentifier != UNNotificationDismissActionIdentifier,
      let opened = OpenedNotice.read(fields)
    {
      let touched =
        response.actionIdentifier == UNNotificationDefaultActionIdentifier
        ? "" : response.actionIdentifier
      // Les clés sont celles de `OnyxPush.takeTap`.
      var tap: [String: Any] = [
        "account": opened.account,
        "route": opened.notice.route,
        "action": touched,
        "title": opened.notice.mediaTitle.isEmpty ? opened.notice.title : opened.notice.mediaTitle,
        "thread": opened.notice.thread,
        "media_type": opened.notice.mediaType,
        "tmdb_id": opened.notice.tmdbId,
      ]
      if let poster = opened.notice.posterPath { tap["poster_path"] = poster }
      self.tap = tap
      channel?.invokeMethod("tapped", arguments: nil)
    }
    completionHandler()
  }
}
