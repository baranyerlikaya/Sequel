import CryptoKit
import Foundation
import Security

enum Vault {
  private static let prefix = Data("SEQUEL02".utf8)
  private static let keyID = "archive.aes.v2"
  private static let lock = NSLock()

  // Never replace the key of an existing sealed archive.
  private static func key(create: Bool) throws -> SymmetricKey {
    lock.lock()
    defer { lock.unlock() }
    let saved = try Keychain.read(keyID)
    if !saved.isEmpty {
      guard let data = Data(base64Encoded: saved), data.count == 32 else { throw ChatFailure.key }
      return SymmetricKey(data: data)
    }
    guard create else { throw ChatFailure.key }
    let generated = SymmetricKey(size: .bits256)
    try Keychain.save(generated.withUnsafeBytes { Data($0).base64EncodedString() }, for: keyID)
    return generated
  }

  static func write<T: Encodable>(_ value: T, to file: URL) throws {
    let data = try JSONEncoder().encode(value)
    let box = try AES.GCM.seal(
      data, using: key(create: true), authenticating: Data(file.lastPathComponent.utf8))
    guard let combined = box.combined else { throw ChatFailure.key }
    try (prefix + combined).write(to: file, options: [.atomic, .completeFileProtection])
  }

  static func read<T: Codable>(_ type: T.Type, from file: URL) throws -> T {
    let data = try Data(contentsOf: file)
    if data.starts(with: prefix) {
      let box = try AES.GCM.SealedBox(combined: data.dropFirst(prefix.count))
      let plain = try AES.GCM.open(
        box, using: key(create: false), authenticating: Data(file.lastPathComponent.utf8))
      return try JSONDecoder().decode(type, from: plain)
    }
    // Upgrade v1.0 and v1.1 files only after decoding succeeds.
    let old = try JSONDecoder().decode(type, from: data)
    try write(old, to: file)
    return old
  }
}
