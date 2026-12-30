import ActivityKit
import UIKit

/// Lance, suit et range les activités en direct.
///
/// L'app lance la sienne quand elle est à l'écran ; sinon c'est le serveur, par
/// le relais, et iOS réveille l'app pour qu'elle dise où l'envoyer ensuite
/// ([watch]). Dans les deux cas le serveur la fait avancer, app fermée.
@MainActor
final class LiveActivities {
  typealias Live = Activity<OnyxLiveActivity>

  struct Start {
    let account: PushAccount
    let thread: String
    let title: String
    let posterURL: URL?
    let steps: [LiveCard.Step]
    let words: [String: String]
    let state: OnyxLiveActivity.ContentState
  }

  /// Celles dont le serveur a déjà l'adresse, depuis l'ouverture de l'app.
  private var announced: Set<String> = []
  private var starting: Set<String> = []
  /// Celles du serveur, et quand l'app les a vues.
  private var adopted: [String: Date] = [:]
  private var watching = false
  /// Un relais d'avant : chaque essai allumerait puis éteindrait l'activité.
  private var refused = false

  /// Lance ou rafraîchit l'activité, et rend l'adresse à confier au serveur.
  /// Nil quand il l'a déjà, ou quand la personne a coupé les activités en direct.
  func start(_ start: Start, relay: PushRelay) async throws -> String? {
    guard !refused, ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
    let key = "\(start.account.id)|\(start.thread)"
    guard starting.insert(key).inserted else { return nil }
    defer { starting.remove(key) }

    let activity: Live
    if let running = Self.running(start) {
      activity = running
    } else {
      let poster = await Self.thumbnail(start.posterURL)
      // Le serveur a pu lancer la sienne pendant que l'affiche arrivait.
      if let running = Self.running(start) {
        activity = running
      } else {
        activity = try Activity.request(
          attributes: OnyxLiveActivity(
            card: LiveCard(
              account: start.account.id, thread: start.thread, title: start.title,
              poster: poster, steps: start.steps, words: start.words)),
          content: ActivityContent(state: start.state, staleDate: .now + 15 * 60),
          pushType: .token)
      }
    }
    if announced.contains(activity.id) { return nil }
    do {
      let endpoint = try await relay.endpoint(
        token: try await Self.token(of: activity), account: start.account, live: true)
      announced.insert(activity.id)
      return endpoint
    } catch {
      // Sans adresse, elle resterait figée à son premier pourcentage.
      if error is PushRelay.NoLiveActivities { refused = true }
      await activity.end(nil, dismissalPolicy: .immediate)
      throw error
    }
  }

  /// Retire celles d'un compte dont le téléchargement n'est plus en cours : la
  /// fin envoyée par le serveur a pu se perdre.
  func keep(_ threads: Set<String>, account: String) async {
    for (activity, card) in Self.running(account: account) where !threads.contains(card.thread) {
      // À peine lancée par le serveur, sa ligne n'est pas encore dans la cloche.
      if let seen = adopted[activity.id], seen.timeIntervalSinceNow > -60 { continue }
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    try? store()?.keepLivePosters(threads, account: account)
  }

  // MARK: - Celles que le serveur lance

  /// L'adresse par laquelle le serveur peut en lancer une. Vide quand la
  /// personne n'en veut pas ; nil quand iOS ou le relais n'a pas répondu, et
  /// celle d'avant vaut encore.
  func startAddress(account: PushAccount, relay: PushRelay) async -> String? {
    guard !refused, ActivityAuthorizationInfo().areActivitiesEnabled else { return "" }
    do {
      var token = Live.pushToStartToken
      if token == nil { token = try await Self.first(Live.pushToStartTokenUpdates, within: 5) }
      guard let token else { return nil }
      return try await relay.endpoint(token: token, account: account, live: true)
    } catch {
      return error is PushRelay.NoLiveActivities ? "" : nil
    }
  }

  /// Guette celles que le serveur lance. À appeler dès le lancement de l'app :
  /// iOS la réveille pour elles sans écran, donc sans moteur Flutter.
  func watch() {
    if watching { return }
    watching = true
    Live.activities.forEach(adopt)
    Task { for await activity in Live.activityUpdates { adopt(activity) } }
  }

  private func adopt(_ activity: Live) {
    guard activity.attributes.sealed != nil, Self.isRunning(activity),
      adopted[activity.id] == nil
    else { return }
    adopted[activity.id] = .now
    let time = BackgroundTime()
    Task { await follow(activity, time) }
  }

  private func follow(_ activity: Live, _ time: BackgroundTime) async {
    guard let opened = activity.attributes.opened(), let relay = PushRelay() else {
      time.end()
      return
    }
    let thread = opened.card.thread
    let twin = Self.running(account: opened.account.id).contains {
      $0.0.id != activity.id && $0.1.thread == thread
    }
    if twin || starting.contains("\(opened.account.id)|\(thread)") {
      // L'app, à l'écran, a lancé la sienne au même moment.
      await activity.end(nil, dismissalPolicy: .immediate)
      time.end()
      return
    }
    async let dressed: Void = dress(activity, opened)
    if let token = try? await Self.token(of: activity) {
      await claim(activity, token, opened, relay)
      await dressed
      time.end()
      // iOS peut changer l'adresse en route.
      for await next in activity.pushTokenUpdates where next != token {
        await claim(activity, next, opened, relay)
      }
    } else {
      await dressed
      time.end()
    }
  }

  /// Dit au serveur où envoyer la suite. S'il est injoignable, l'app le fera à
  /// sa prochaine ouverture ([start] retrouve l'activité en cours).
  private func claim(
    _ activity: Live, _ token: Data, _ opened: SealedLiveCard.Opened, _ relay: PushRelay
  ) async {
    guard let server = opened.account.server.flatMap(URL.init(string:)) else { return }
    for pause in [0, 2, 5] {
      do {
        try await Task.sleep(for: .seconds(pause))
        let endpoint = try await relay.endpoint(token: token, account: opened.account, live: true)
        var request = URLRequest(url: server.appendingPathComponent("api/push/live"))
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": opened.code, "endpoint": endpoint])
        let (_, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 204:
          announced.insert(activity.id)
          return
        case 404:
          // Le téléchargement s'est fini entre-temps : plus rien ne viendra.
          await activity.end(nil, dismissalPolicy: .immediate)
          return
        default:
          continue
        }
      } catch {
        // Le téléphone sort de veille : la première connexion peut tomber.
        NSLog("OnyxPush: activité non confiée (%@)", String(describing: type(of: error)))
      }
    }
  }

  /// Pose l'affiche, trop lourde pour voyager avec la carte.
  private func dress(_ activity: Live, _ opened: SealedLiveCard.Opened) async {
    guard opened.card.poster == nil, let poster = await Self.thumbnail(opened.posterURL) else {
      return
    }
    do {
      try store()?.saveLivePoster(
        poster, account: opened.account.id, thread: opened.card.thread)
      // Le même état : l'extension redessine, et trouve l'affiche.
      await activity.update(activity.content)
    } catch {
      NSLog("OnyxPush: affiche non gardée")
    }
  }

  private func store() -> PushStore? { PushKeychain().map(PushStore.init(vault:)) }

  // MARK: - Ce qui est en cours

  private static func isRunning(_ activity: Live) -> Bool {
    activity.activityState == .active || activity.activityState == .stale
  }

  private static func running(account: String) -> [(Live, LiveCard)] {
    Live.activities.filter(isRunning).map { ($0, $0.attributes.shown) }
      .filter { $0.1.account == account }
  }

  private static func running(_ start: Start) -> Live? {
    running(account: start.account.id).first { $0.1.thread == start.thread }?.0
  }

  private struct NoToken: Error {}

  private static func token(of activity: Live) async throws -> Data {
    if let token = activity.pushToken { return token }
    return try await first(activity.pushTokenUpdates, within: 15)
  }

  private static func first<Tokens: AsyncSequence>(_ tokens: Tokens, within seconds: Int)
    async throws -> Data where Tokens.Element == Data
  {
    try await withThrowingTaskGroup(of: Data.self) { group in
      group.addTask {
        for try await token in tokens { return token }
        throw NoToken()
      }
      group.addTask {
        try await Task.sleep(for: .seconds(seconds))
        throw NoToken()
      }
      defer { group.cancelAll() }
      guard let token = try await group.next() else { throw NoToken() }
      return token
    }
  }

  /// L'affiche réduite à ce qu'une activité peut porter. Nil sans réseau :
  /// l'activité s'affiche sans elle.
  private static func thumbnail(_ url: URL?) async -> Data? {
    guard let url, let (bytes, _) = try? await URLSession.shared.data(from: url),
      let image = UIImage(data: bytes)
    else { return nil }
    let size = CGSize(width: 68, height: 102)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    // Encodée en base64 dans 4 Ko, avec le titre et les étapes.
    for quality in [0.5, 0.35, 0.2] {
      if let data = small.jpegData(compressionQuality: quality), data.count <= 1_900 { return data }
    }
    return nil
  }
}

/// Le temps qu'iOS laisse à l'app réveillée. Sans lui, elle peut se rendormir
/// avant d'avoir joint le serveur.
@MainActor
private final class BackgroundTime {
  private var id = UIBackgroundTaskIdentifier.invalid

  init() {
    id = UIApplication.shared.beginBackgroundTask { [weak self] in
      MainActor.assumeIsolated { self?.end() }
    }
  }

  func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}
