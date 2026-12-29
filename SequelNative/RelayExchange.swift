import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
  import Crypto
#else
  import CryptoKit
#endif

enum RelayIssue: LocalizedError {
  case settings, credentials, conflict, missing, damaged, unsupported, size
  case server(Int)
  var errorDescription: String? {
    switch self {
    case .settings: "Enter an HTTPS file URL, username, password and a valid pairing key."
    case .credentials: "Check the server username, app password and file permissions."
    case .conflict: "Another device synced first. Merging again…"
    case .missing: "No remote copy found. Check the URL and sync the first device before joining."
    case .damaged: "Cannot open the remote copy. Check your pairing key and file URL."
    case .unsupported: "Use a direct file URL with strong ETags and conditional writes."
    case .size: "The encrypted workspace exceeds the 64 MiB sync limit."
    case .server(let code): "Sync server returned HTTP \(code). Check the file URL and server."
    }
  }
}

struct RelayConfig: Codable, Equatable {
  static let account = "Sequel.Relay.config.v1"
  let url: URL
  let user: String
  let password: String
  let key: String
  let create: Bool

  static func generateKey() -> String {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }
  }

  init(endpoint: String, user: String, password: String, key: String, create: Bool) throws {
    guard let url = URL(string: endpoint), url.scheme?.lowercased() == "https",
      url.host?.isEmpty == false, url.user == nil, url.password == nil,
      url.query == nil, url.fragment == nil, !url.path.isEmpty, !url.hasDirectoryPath,
      !user.isEmpty, !user.contains(":"), !password.isEmpty,
      Data(base64Encoded: key)?.count == 32
    else { throw RelayIssue.settings }
    self.url = url
    self.user = user
    self.password = password
    self.key = key
    self.create = create
  }

  var identity: String {
    Data(SHA256.hash(data: Data((url.absoluteString + "\n" + user + "\n" + key).utf8)))
      .map { String(format: "%02x", $0) }.joined()
  }

  func save() throws {
    try Keychain.save(try JSONEncoder().encode(self).base64EncodedString(), for: Self.account)
  }

  static func load() throws -> Self {
    guard let data = Data(base64Encoded: try Keychain.read(account)) else {
      throw RelayIssue.settings
    }
    let value = try JSONDecoder().decode(Self.self, from: data)
    return try Self(
      endpoint: value.url.absoluteString, user: value.user, password: value.password,
      key: value.key, create: value.create)
  }
}

actor RelayExchange {
  struct Snapshot: Codable {
    let tag: String
    let workspace: CloudWorkspace
  }

  private static let limit = 64 * 1024 * 1024
  private let config: RelayConfig
  private let file: URL
  private let session: URLSession
  private var cached: Snapshot?
  private let context = Data("Sequel.relay.v1".utf8)

  init(config: RelayConfig, folder: URL) {
    self.config = config
    file = folder.appendingPathComponent("relay-" + config.identity + ".data")
    let options = URLSessionConfiguration.ephemeral
    options.urlCache = nil
    options.httpCookieStorage = nil
    options.urlCredentialStorage = nil
    options.timeoutIntervalForResource = 120
    session = URLSession(configuration: options, delegate: NoRedirects(), delegateQueue: nil)
  }

  deinit { session.invalidateAndCancel() }

  private func request(_ method: String) -> URLRequest {
    var request = URLRequest(url: config.url)
    request.httpMethod = method
    let auth = Data((config.user + ":" + config.password).utf8).base64EncodedString()
    request.setValue("Basic " + auth, forHTTPHeaderField: "Authorization")
    request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
    return request
  }

  private func check(_ response: URLResponse) throws -> HTTPURLResponse {
    guard let http = response as? HTTPURLResponse else { throw RelayIssue.unsupported }
    switch http.statusCode {
    case 200, 201, 204, 304, 404: return http
    case 401, 403: throw RelayIssue.credentials
    case 409, 412: throw RelayIssue.conflict
    case 413: throw RelayIssue.size
    default: throw RelayIssue.server(http.statusCode)
    }
  }

  private func tag(_ http: HTTPURLResponse) throws -> String {
    guard let value = http.value(forHTTPHeaderField: "ETag"), value.count >= 2,
      value.first == "\"", value.last == "\""
    else { throw RelayIssue.unsupported }
    return value
  }

  private func key() throws -> SymmetricKey {
    guard let data = Data(base64Encoded: config.key), data.count == 32 else {
      throw RelayIssue.settings
    }
    return SymmetricKey(data: data)
  }

  func fetch() async throws -> (base: Snapshot?, remote: Snapshot?) {
    if cached == nil && FileManager.default.fileExists(atPath: file.path) {
      cached = try Vault.read(Snapshot.self, from: file)
    }
    let base = cached
    var get = request("GET")
    get.setValue(base?.tag, forHTTPHeaderField: "If-None-Match")
    let (url, response) = try await session.download(for: get)
    defer { try? FileManager.default.removeItem(at: url) }
    let http = try check(response)
    switch http.statusCode {
    case 304 where base != nil: return (base, base)
    case 404:
      guard base == nil && config.create else { throw RelayIssue.missing }
      return (nil, nil)
    case 200: break
    default: throw RelayIssue.unsupported
    }
    let version = try tag(http)
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size <= Self.limit
    else { throw RelayIssue.size }
    let data = try Data(contentsOf: url)
    do {
      let box = try AES.GCM.SealedBox(combined: data)
      let plain = try AES.GCM.open(box, using: key(), authenticating: context)
      let workspace = try PropertyListDecoder().decode(CloudWorkspace.self, from: plain)
      try workspace.validate()
      return (base, Snapshot(tag: version, workspace: workspace))
    } catch { throw RelayIssue.damaged }
  }

  private func remember(_ snapshot: Snapshot) throws {
    try Vault.write(snapshot, to: file)
    cached = snapshot
  }

  func commit(_ merged: CloudWorkspace, replacing remote: Snapshot?) async throws {
    try Task.checkCancellation()
    if let remote {
      if remote.tag != cached?.tag { try remember(remote) }
      if remote.workspace == merged { return }
    }
    try merged.validate()
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let plain = try encoder.encode(merged)
    guard plain.count + 28 <= Self.limit else { throw RelayIssue.size }
    guard let bytes = try AES.GCM.seal(plain, using: key(), authenticating: context).combined
    else { throw RelayIssue.damaged }
    var put = request("PUT")
    put.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    if let remote {
      put.setValue(remote.tag, forHTTPHeaderField: "If-Match")
    } else {
      put.setValue("*", forHTTPHeaderField: "If-None-Match")
    }
    try Task.checkCancellation()
    let (_, response) = try await session.upload(for: put, from: bytes)
    let http = try check(response)
    guard [200, 201, 204].contains(http.statusCode) else { throw RelayIssue.unsupported }
    if http.value(forHTTPHeaderField: "ETag") == nil {
      // Some WebDAV servers return the new ETag only on a subsequent read.
      guard let fresh = try await fetch().remote, fresh.workspace == merged else {
        throw RelayIssue.conflict
      }
      try remember(fresh)
    } else {
      try remember(Snapshot(tag: tag(http), workspace: merged))
    }
  }
}
