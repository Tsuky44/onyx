import Foundation

/// Le relais du projet, seul à pouvoir écrire à l'app par Apple (`relay/`).
///
/// Il rend l'adresse à donner au serveur Onyx et ne garde rien : ni le jeton de
/// l'appareil, ni le nom du compte, qu'il ne voit pas.
struct PushRelay {
  struct Refused: Error {
    let status: Int
  }

  private let address: URL

  /// Nil quand l'app a été construite sans relais : elle garde son relevé
  /// périodique.
  init?(bundle: Bundle = .main) {
    guard let text = bundle.object(forInfoDictionaryKey: "OnyxPushRelay") as? String,
      let address = URL(string: text), address.scheme == "https"
    else { return nil }
    self.address = address
  }

  /// Le relais ne sait pas encore suivre une activité en direct : il ferait
  /// sonner le téléphone à chaque pourcent.
  struct NoLiveActivities: Error {}

  /// [live] : [token] est celui d'une activité en direct, pas celui de l'app.
  func endpoint(token: Data, account: PushAccount, live: Bool = false) async throws -> String {
    #if DEBUG
      let sandbox = true
    #else
      let sandbox = false
    #endif
    var request = URLRequest(url: address.appendingPathComponent("v1/subscriptions"))
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "token": token.map { String(format: "%02x", $0) }.joined(),
      "server_key": account.vapid,
      "subscription": account.subscription,
      "sandbox": sandbox,
      "live": live,
    ])
    let (body, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 201 else { throw Refused(status: status) }
    let answer = try JSONDecoder().decode(Answer.self, from: body)
    if live && answer.live != true { throw NoLiveActivities() }
    return answer.endpoint
  }

  private struct Answer: Decodable {
    let endpoint: String
    let live: Bool?
  }
}
