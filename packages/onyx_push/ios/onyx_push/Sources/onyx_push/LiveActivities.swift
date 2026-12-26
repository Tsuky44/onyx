import ActivityKit
import UIKit

/// Lance et range les activités en direct. L'app doit être à l'écran pour en
/// lancer une ; le serveur la fait ensuite avancer, app fermée.
@MainActor
final class LiveActivities {
  struct Start {
    let account: PushAccount
    let thread: String
    let title: String
    let posterURL: URL?
    let steps: [OnyxLiveActivity.Step]
    let words: [String: String]
    let state: OnyxLiveActivity.ContentState
  }

  /// Celles dont le serveur a déjà l'adresse, depuis l'ouverture de l'app.
  private var announced: Set<String> = []
  private var starting: Set<String> = []
  /// Un relais d'avant : chaque essai allumerait puis éteindrait l'activité.
  private var refused = false

  /// Lance ou rafraîchit l'activité, et rend l'adresse à confier au serveur.
  /// Nil quand il l'a déjà, ou quand la personne a coupé les activités en direct.
  func start(_ start: Start, relay: PushRelay) async throws -> String? {
    guard !refused, ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
    let key = "\(start.account.id)|\(start.thread)"
    guard starting.insert(key).inserted else { return nil }
    defer { starting.remove(key) }

    let activity: Activity<OnyxLiveActivity>
    if let running = Self.running(account: start.account.id).first(where: {
      $0.attributes.thread == start.thread
    }) {
      activity = running
      if announced.contains(running.id) { return nil }
    } else {
      let poster = await Self.thumbnail(start.posterURL)
      activity = try Activity.request(
        attributes: OnyxLiveActivity(
          account: start.account.id, thread: start.thread, title: start.title,
          poster: poster, steps: start.steps, words: start.words),
        content: ActivityContent(state: start.state, staleDate: .now + 15 * 60),
        pushType: .token)
    }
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
    for activity in Self.running(account: account)
    where !threads.contains(activity.attributes.thread) {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  private static func running(account: String) -> [Activity<OnyxLiveActivity>] {
    Activity<OnyxLiveActivity>.activities.filter {
      $0.attributes.account == account
        && ($0.activityState == .active || $0.activityState == .stale)
    }
  }

  private struct NoToken: Error {}

  private static func token(of activity: Activity<OnyxLiveActivity>) async throws -> Data {
    if let token = activity.pushToken { return token }
    return try await withThrowingTaskGroup(of: Data.self) { group in
      group.addTask {
        for await token in activity.pushTokenUpdates { return token }
        throw NoToken()
      }
      group.addTask {
        try await Task.sleep(nanoseconds: 15_000_000_000)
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
