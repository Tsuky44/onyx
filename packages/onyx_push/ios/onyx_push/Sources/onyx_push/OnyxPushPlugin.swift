import Flutter
import UIKit
import UserNotifications

/// Le bout iOS du canal `onyx/push` (`lib/onyx_push.dart`).
///
/// Il abonne l'appareil. Les messages, eux, sont ouverts et mis en forme par
/// l'extension `NotificationService`, que iOS lance app fermée ou ouverte.
public final class OnyxPushPlugin: NSObject, FlutterPlugin {
  /// Une seule instance pour tous les moteurs : celui de la tâche de fond
  /// inscrit aussi les plugins, et Apple ne donne son jeton qu'à l'app.
  private static let shared = OnyxPushPlugin()
  private static var attached = false

  private lazy var token = MainActor.assumeIsolated { AppleToken() }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "onyx/push", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(shared, channel: channel)
    if attached { return }
    attached = true
    registrar.addApplicationDelegate(shared)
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
        bodyPattern: arguments["bodyPattern"] as? String)
    case "setKinds":
      try store().setKinds(kinds)
      return nil
    case "unsubscribe":
      try store().remove(text("account"))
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

  private func isAvailable() async -> Bool {
    guard PushRelay() != nil, PushKeychain() != nil else { return false }
    switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
    case .authorized, .provisional, .ephemeral: return true
    default: return false
    }
  }

  @MainActor
  private func subscribe(account id: String, vapid: String, kinds: Set<String>, bodyPattern: String?)
    async throws -> [String: String]
  {
    guard let relay = PushRelay() else { throw NotConfigured() }
    let appleToken = try await token.get()
    let account = try store().configure(
      id: id, vapid: vapid, kinds: kinds, bodyPattern: bodyPattern)
    return [
      "url": try await relay.endpoint(token: appleToken, account: account),
      "p256dh": try account.keys.publicKey().base64URL,
      "auth": account.keys.auth.base64URL,
    ]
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
    completionHandler([.banner, .list, .sound])
  }
}
