import Foundation

// `Crypto` est la même interface hors d'Apple : elle sert aux tests, qui
// tournent sous Linux (tool/test_ios_core.sh).
#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

/// Les clés d'un abonnement : le serveur chiffre pour elles, et elles seules
/// ouvrent ses messages (Web Push, RFC 8291).
struct PushKeys: Codable, Equatable {
  let privateKey: Data
  let auth: Data

  static func random() -> PushKeys {
    PushKeys(
      privateKey: P256.KeyAgreement.PrivateKey().rawRepresentation,
      auth: SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    )
  }

  /// La clé publique à donner au serveur (`p256dh`).
  func publicKey() throws -> Data {
    try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey.x963Representation
  }

  enum Failure: Error {
    case malformed
  }

  /// Ouvre un message `aes128gcm` d'un seul enregistrement, comme l'écrit
  /// `server/webpush/encrypt.go`. Lève si la clé n'est pas la bonne.
  func open(_ message: Data) throws -> Data {
    let bytes = [UInt8](message)
    // Le sel (16), la taille d'enregistrement (4), la longueur de la clé (1).
    guard bytes.count > 21, bytes[20] == 65 else { throw Failure.malformed }
    let headerSize = 21 + 65
    let tagSize = 16
    guard bytes.count > headerSize + tagSize else { throw Failure.malformed }
    let salt = Data(bytes[0..<16])
    let sender = Data(bytes[21..<headerSize])

    let own = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
    let shared = try own.sharedSecretFromKeyAgreement(
      with: P256.KeyAgreement.PublicKey(x963Representation: sender))
    let material = shared.hkdfDerivedSymmetricKey(
      using: SHA256.self,
      salt: auth,
      sharedInfo: Data("WebPush: info\0".utf8) + own.publicKey.x963Representation + sender,
      outputByteCount: 32)
    let contentKey = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: material, salt: salt,
      info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16)
    let nonce = HKDF<SHA256>.deriveKey(
      inputKeyMaterial: material, salt: salt,
      info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12)

    let box = try AES.GCM.SealedBox(
      nonce: AES.GCM.Nonce(data: nonce.withUnsafeBytes { Data($0) }),
      ciphertext: Data(bytes[headerSize..<(bytes.count - tagSize)]),
      tag: Data(bytes[(bytes.count - tagSize)...]))
    let plain = [UInt8](try AES.GCM.open(box, using: contentKey))
    // Un 2 ferme le dernier enregistrement, suivi de zéros éventuels.
    guard let end = plain.lastIndex(where: { $0 != 0 }), plain[end] == 2 else {
      throw Failure.malformed
    }
    return Data(plain[..<end])
  }
}

extension Data {
  var base64URL: String {
    base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  init?(base64URL text: String) {
    let plain = text.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
      .replacingOccurrences(of: "=", with: "")
    self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
  }
}
