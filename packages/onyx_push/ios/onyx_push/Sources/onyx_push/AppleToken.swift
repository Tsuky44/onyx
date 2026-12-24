import UIKit

/// Le jeton qu'Apple donne à l'app, demandé une fois par lancement.
@MainActor
final class AppleToken {
  struct TimedOut: Error {}

  private var token: Data?
  private var waiting: [CheckedContinuation<Data, Error>] = []
  private var attempt = 0

  /// Lève quand Apple refuse (app installée sans le droit de push) ou ne répond
  /// pas (hors ligne).
  func get() async throws -> Data {
    if let token { return token }
    return try await withCheckedThrowingContinuation { continuation in
      waiting.append(continuation)
      if waiting.count > 1 { return }
      attempt += 1
      let current = attempt
      UIApplication.shared.registerForRemoteNotifications()
      Task { @MainActor [weak self] in
        try await Task.sleep(nanoseconds: 20_000_000_000)
        guard let self, self.attempt == current else { return }
        self.settle(.failure(TimedOut()))
      }
    }
  }

  func settle(_ result: Result<Data, Error>) {
    if case .success(let token) = result { self.token = token }
    let ready = waiting
    waiting = []
    ready.forEach { $0.resume(with: result) }
  }
}
