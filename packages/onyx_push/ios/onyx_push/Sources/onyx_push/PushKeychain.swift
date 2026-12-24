import Foundation
import Security

/// Le trousseau que l'app et son extension partagent.
///
/// Un groupe à part, nommé dans l'Info.plist des deux : les jetons de session,
/// eux, restent dans celui de l'app. Lisible dès le premier déverrouillage,
/// car un message arrive le plus souvent écran verrouillé.
struct PushKeychain: PushVault {
  struct Failure: Error {
    let status: OSStatus
  }

  private static let service = "onyx.push"
  private let group: String

  /// Nil quand l'app a été construite sans le groupe.
  init?(bundle: Bundle = .main) {
    guard let group = bundle.object(forInfoDictionaryKey: "OnyxPushKeychainGroup") as? String,
      !group.isEmpty
    else { return nil }
    self.group = group
  }

  func read(_ name: String) throws -> Data? {
    var query = item(name)
    query[kSecReturnData as String] = true
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw Failure(status: status) }
    return found as? Data
  }

  func write(_ name: String, _ value: Data) throws {
    let attributes: [String: Any] = [
      kSecValueData as String: value,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    var status = SecItemUpdate(item(name) as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(item(name).merging(attributes) { $1 } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Failure(status: status) }
  }

  func remove(_ name: String) throws {
    let status = SecItemDelete(item(name) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw Failure(status: status)
    }
  }

  func names() throws -> [String] {
    var query = item(nil)
    query[kSecReturnAttributes as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitAll
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    if status == errSecItemNotFound { return [] }
    guard status == errSecSuccess else { throw Failure(status: status) }
    return (found as? [[String: Any]] ?? []).compactMap { $0[kSecAttrAccount as String] as? String }
  }

  private func item(_ name: String?) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.service,
      kSecAttrAccessGroup as String: group,
    ]
    if let name { query[kSecAttrAccount as String] = name }
    return query
  }
}
