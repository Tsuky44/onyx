import ActivityKit
import UIKit
import UserNotifications

/// Lance, suit et range l'activité en direct de chaque compte.
///
/// L'app lance la sienne quand elle est à l'écran ; sinon c'est le serveur, par
/// le relais, et iOS réveille l'app pour qu'elle dise où l'envoyer ensuite
/// ([watch]). Dans les deux cas le serveur la fait avancer, app fermée.
@MainActor
final class LiveActivities {
  typealias Live = Activity<OnyxLiveActivity>

  /// Une demande que l'app sait en cours.
  struct Download {
    let thread: String
    let card: LiveCard
    let posterURL: URL?
    let backdropURL: URL?
    let progress: Int
    let step: String
  }

  /// Celles dont le serveur a déjà l'adresse, depuis l'ouverture de l'app.
  private var announced: Set<String> = []
  private var starting: Set<String> = []
  /// Celles du serveur, et quand l'app les a vues.
  private var adopted: [String: Date] = [:]
  private var watching = false
  /// Un relais d'avant : chaque essai allumerait puis éteindrait l'activité.
  private var refused = false

  /// Lance l'activité du compte ou retrouve la sienne, et rend l'adresse à
  /// confier au serveur. Nil quand il l'a déjà, ou quand la personne a coupé les
  /// activités en direct.
  func start(_ downloads: [Download], account: PushAccount, relay: PushRelay) async throws
    -> String?
  {
    guard !downloads.isEmpty, !refused, ActivityAuthorizationInfo().areActivitiesEnabled,
      starting.insert(account.id).inserted
    else { return nil }
    defer { starting.remove(account.id) }
    if running(account.id).isEmpty, shownByAnother(downloads.map(\.thread), than: account) {
      return nil
    }

    let ids = downloads.map { LiveShelf.id(thread: $0.thread, keys: account.keys) }
    if let shelf = LiveShelf() {
      for (download, id) in zip(downloads, ids) {
        try? shelf.save(download.card, id: id)
        await LivePictures.fetch(
          poster: download.posterURL, backdrop: download.backdropURL, id: id, on: shelf)
      }
    }
    let activity: Live
    // Le serveur a pu lancer la sienne pendant que les affiches arrivaient.
    if let running = running(account.id).first {
      activity = running
    } else {
      await clearFinished(account.id)
      activity = try Activity.request(
        attributes: OnyxLiveActivity(account: account.id),
        content: ActivityContent(
          state: Self.state(downloads, ids), staleDate: .now + 15 * 60),
        pushType: .token)
    }
    if announced.contains(activity.id) { return nil }
    do {
      let endpoint = try await relay.endpoint(
        token: try await Self.token(of: activity), account: account, live: true)
      announced.insert(activity.id)
      await Self.clearNotices(ids: Set(ids), account: account)
      return endpoint
    } catch {
      // Sans adresse, elle resterait figée à son premier pourcentage.
      if error is PushRelay.NoLiveActivities { refused = true }
      await activity.end(nil, dismissalPolicy: .immediate)
      throw error
    }
  }

  /// L'état de départ, que le serveur remplace dès qu'il a l'adresse.
  private static func state(_ downloads: [Download], _ ids: [String])
    -> OnyxLiveActivity.ContentState
  {
    let most = 4
    return OnyxLiveActivity.ContentState(
      progress: downloads.map(\.progress).reduce(0, +) / downloads.count,
      step: downloads[0].step,
      items: zip(downloads, ids).prefix(most).map { download, id in
        OnyxLiveActivity.Item(id: id, progress: download.progress, step: download.step)
      },
      more: downloads.count > most ? downloads.count - most : nil)
  }

  /// Retire celle d'un compte dont plus rien ne se télécharge : la fin envoyée
  /// par le serveur a pu se perdre, et l'app ouverte montre déjà le résultat.
  func clear(account: String) async {
    for activity in Live.activities where owner(of: activity) == account {
      // À peine lancée par le serveur, sa ligne n'est pas encore dans la cloche.
      if let seen = adopted[activity.id], seen.timeIntervalSinceNow > -60 { continue }
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  /// La précédente, finie, reste un quart d'heure sur l'écran verrouillé : elle
  /// cède la place à la suivante.
  private func clearFinished(_ account: String) async {
    for activity in Live.activities where !Self.isRunning(activity) && owner(of: activity) == account {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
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
    guard let opened = opened(activity), let relay = PushRelay() else {
      time.end()
      return
    }
    let account = opened.account
    if starting.contains(account.id) || running(account.id).contains(where: { $0.id != activity.id })
      || shownByAnother([opened.thread], than: account)
    {
      // L'app, à l'écran, a lancé la sienne au même moment.
      await activity.end(nil, dismissalPolicy: .immediate)
      time.end()
      return
    }
    await clearFinished(account.id)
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

  /// Range ce que l'extension ne peut pas aller chercher : les images, et la
  /// demande sous le nom de l'activité, pour un relais d'avant.
  private func dress(_ activity: Live, _ opened: SealedLiveCard.Opened) async {
    await Self.clearNotices(ids: [opened.id], account: opened.account)
    guard let shelf = LiveShelf() else { return }
    try? shelf.save(opened.card, id: opened.id)
    try? shelf.save(opened.card, id: activity.id)
    await LivePictures.fetch(
      poster: opened.posterURL, backdrop: opened.backdropURL, id: opened.id, on: shelf)
    // Le même état : l'extension redessine, et trouve les images.
    await activity.update(activity.content)
  }

  private func opened(_ activity: Live) -> SealedLiveCard.Opened? {
    guard let sealed = activity.attributes.sealed, let vault = PushKeychain() else { return nil }
    do {
      return try sealed.open(PushStore(vault: vault))
    } catch {
      NSLog("OnyxPush: activité illisible (%@)", String(describing: type(of: error)))
      return nil
    }
  }

  // MARK: - Ce qui est en cours

  private static func isRunning(_ activity: Live) -> Bool {
    activity.activityState == .active || activity.activityState == .stale
  }

  private func running(_ account: String) -> [Live] {
    Live.activities.filter { Self.isRunning($0) && owner(of: $0) == account }
  }

  /// Un autre compte de ce téléphone, sur le même serveur, montre déjà l'une de ces
  /// demandes : une seconde carte la redirait (ADR
  /// 2026-12-31-fytroz-un-telephone-une-annonce). Le serveur, qui sait lequel
  /// parle, lance celle qui manquerait.
  private func shownByAnother(_ threads: [String], than account: PushAccount) -> Bool {
    guard let server = account.server, let vault = PushKeychain(),
      let accounts = try? PushStore(vault: vault).accounts()
    else { return false }
    return accounts.contains { other in
      guard other.id != account.id, other.server == server, !other.signedOut else { return false }
      let ids = Set(threads.map { LiveShelf.id(thread: $0, keys: other.keys) })
      return running(other.id).contains { card in
        card.content.state.shown.contains { ids.contains($0.id) }
      }
    }
  }

  private func owner(of activity: Live) -> String? {
    activity.attributes.account ?? opened(activity)?.account.id
  }

  /// Les notifications des demandes que la carte montre maintenant.
  private static func clearNotices(ids: Set<String>, account: PushAccount) async {
    let center = UNUserNotificationCenter.current()
    let old = await center.deliveredNotifications().filter {
      guard let opened = OpenedNotice.read($0.request.content.userInfo) else { return false }
      return opened.account == account.id && !opened.notice.thread.isEmpty
        && ids.contains(LiveShelf.id(thread: opened.notice.thread, keys: account.keys))
    }
    center.removeDeliveredNotifications(withIdentifiers: old.map(\.request.identifier))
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
