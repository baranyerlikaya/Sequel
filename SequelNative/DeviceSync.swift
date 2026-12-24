import CryptoKit
import SwiftUI

private struct Pair: Codable, Equatable {
  let folder: URL
  let user: String
  let password: String
  let peer: Data
  let generation: UUID
}

private enum SyncFailure: LocalizedError {
  case invalid, oversized
  case response(Int)
  case storage
  var errorDescription: String? {
    switch self {
    case .invalid: "Check the HTTPS folder and the other device’s public key."
    case .oversized: "Sync snapshot exceeds 32 MB. No data was truncated."
    case .response(let code): "WebDAV HTTP \(code). Check the existing folder and app password."
    case .storage: "Could not update local chat storage."
    }
  }
}

private actor Exchange {
  static let info = Data("Sequel.chat-sync.v1".utf8)
  static let limit = 32 * 1024 * 1024
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 25
    config.httpShouldSetCookies = false
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }()
  func request(_ pair: Pair, from: Data, to: Data) -> URLRequest {
    let name = SHA256.hash(data: from + to).map { String(format: "%02x", $0) }.joined()
    var request = URLRequest(url: pair.folder.appendingPathComponent("sequel-" + name + ".bin"))
    let credentials = Data((pair.user + ":" + pair.password).utf8).base64EncodedString()
    request.setValue("Basic " + credentials, forHTTPHeaderField: "Authorization")
    return request
  }
  func download(_ pair: Pair, etag: String?) async throws -> (ChatSnapshot?, String?) {
    let key = try ProjectBox.identity()
    var req = request(pair, from: pair.peer, to: key.publicKey.rawRepresentation)
    if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
    let (url, response) = try await session.download(for: req)
    defer { try? FileManager.default.removeItem(at: url) }
    let http = response as? HTTPURLResponse
    let status = http?.statusCode ?? 0
    if status == 404 { return (nil, nil) }
    if status == 304 { return (nil, etag) }
    guard status == 200 else { throw SyncFailure.response(status) }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    guard data.count <= Self.limit else { throw SyncFailure.oversized }
    let box = try JSONDecoder().decode(ProjectBox.Parcel.self, from: data)
    guard box.sender == pair.peer else { throw SyncFailure.invalid }
    var recipient = try HPKE.Recipient(
      privateKey: key, ciphersuite: .Curve25519_SHA256_ChachaPoly,
      info: Self.info, encapsulatedKey: box.encapsulated,
      authenticatedBy: ProjectBox.PublicKey(rawRepresentation: pair.peer))
    let snapshot = try JSONDecoder().decode(ChatSnapshot.self, from: recipient.open(box.contents))
    for (id, entry) in snapshot.items {
      guard entry.version.values.allSatisfy({ $0 >= 0 && $0 < Int.max / 2 }) else {
        throw SyncFailure.invalid
      }
      if let chat = entry.value {
        guard id == chat.id, chat.members == nil, !chat.messages.isEmpty else {
          throw SyncFailure.invalid
        }
      }
    }
    return (snapshot, http?.value(forHTTPHeaderField: "ETag"))
  }
  func upload(_ snapshot: ChatSnapshot, pair: Pair) async throws {
    let key = try ProjectBox.identity()
    var sender = try HPKE.Sender(
      recipientKey: ProjectBox.PublicKey(rawRepresentation: pair.peer),
      ciphersuite: .Curve25519_SHA256_ChachaPoly, info: Self.info, authenticatedBy: key)
    let plain = try JSONEncoder().encode(snapshot)
    guard plain.count <= Self.limit else { throw SyncFailure.oversized }
    let parcel = try ProjectBox.Parcel(
      sender: key.publicKey.rawRepresentation,
      encapsulated: sender.encapsulatedKey, contents: sender.seal(plain))
    let body = try JSONEncoder().encode(parcel)
    guard body.count <= Self.limit else { throw SyncFailure.oversized }
    var req = request(pair, from: key.publicKey.rawRepresentation, to: pair.peer)
    req.httpMethod = "PUT"
    req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    try Task.checkCancellation()
    let (_, response) = try await session.upload(for: req, from: body)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard [200, 201, 204].contains(status) else { throw SyncFailure.response(status) }
  }
}

@Observable @MainActor final class DeviceSync {
  static let shared = DeviceSync()
  private let account = "sequel.sync.pair.v1"
  private let exchange = Exchange()
  private var pair: Pair?
  private var journalFile: URL?
  private var journal: ChatSnapshot?
  private var uploaded: ChatSnapshot?
  private var etag: String?
  private var working = false
  private var operation: Task<Void, Never>?
  var status = "Not paired"
  var paired: Bool { pair != nil }
  var peerCode: String { pair?.peer.base64EncodedString() ?? "" }
  private init() {
    if let saved = try? Keychain.read(account), let bytes = Data(base64Encoded: saved),
      let savedPair = try? JSONDecoder().decode(Pair.self, from: bytes)
    {
      pair = savedPair
      status = "Waiting for connection"
    }
  }
  func connect(folder: String, user: String, password: String, code: String) throws {
    guard let url = Connection(endpoint: folder).base, url.scheme == "https",
      !user.isEmpty, !password.isEmpty, !user.contains(":"),
      let peer = Data(base64Encoded: code.trimmingCharacters(in: .whitespacesAndNewlines)),
      peer.count == 32, peer != (try ProjectBox.identity().publicKey.rawRepresentation)
    else { throw SyncFailure.invalid }
    _ = try ProjectBox.PublicKey(rawRepresentation: peer)
    let next = Pair(folder: url, user: user, password: password, peer: peer, generation: UUID())
    try Keychain.save(JSONEncoder().encode(next).base64EncodedString(), for: account)
    pair = next
    status = "Connecting…"
  }
  func disconnect() throws {
    try Keychain.save("", for: account)
    operation?.cancel()
    pair = nil
    if let journalFile { try? FileManager.default.removeItem(at: journalFile) }
    journalFile = nil
    journal = nil
    uploaded = nil
    etag = nil
    status = "Not paired"
  }
  func run(_ store: Workspace) async {
    while working {
      do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
    }
    working = true
    defer { working = false }
    while !Task.isCancelled {
      if let pair {
        let task = Task { @MainActor in
          do { try await self.round(store, pair) } catch {
            if self.pair == pair && !Task.isCancelled { self.status = error.localizedDescription }
          }
        }
        operation = task
        await withTaskCancellationHandler {
          await task.value
        } onCancel: {
          task.cancel()
        }
      }
      do { try await Task.sleep(for: .seconds(4)) } catch { return }
    }
  }
  private func round(_ store: Workspace, _ config: Pair) async throws {
    guard store.storageIssue == nil else { throw SyncFailure.storage }
    let file = store.graphFile.deletingLastPathComponent().appendingPathComponent(
      "sync-" + config.generation.uuidString + ".data")
    journalFile = file
    if journal == nil {
      journal =
        FileManager.default.fileExists(atPath: file.path)
        ? try Vault.read(ChatSnapshot.self, from: file) : ChatSnapshot()
    }
    let (remote, tag) = try await exchange.download(config, etag: etag)
    try Task.checkCancellation()
    guard config == pair, !store.busy, var merged = journal else { return }
    let author = try ProjectBox.identity().publicKey.rawRepresentation.base64EncodedString()
    merged.capture(store.chats, author: author)
    let local = merged
    if let remote { merged.merge(remote) }
    for (id, item) in merged.items where local.items[id] != item {
      let old = store.chats.first { $0.id == id }
      guard old?.members == nil else { continue }
      if var chat = item.value {
        chat.folderID = old?.folderID
        chat.projectID = old?.projectID
        store.save(chat)
        guard store.chats.contains(chat) else { throw SyncFailure.storage }
      } else if let old {
        if store.current.id == id && (!store.draft.isEmpty || store.photo != nil) {
          status = "Finish your draft to sync a deleted chat."
          return
        }
        store.delete(old)
        guard !store.chats.contains(where: { $0.id == id }) else { throw SyncFailure.storage }
      }
    }
    if journal != merged {
      try Vault.write(merged, to: file)
      journal = merged
    }
    etag = tag
    if uploaded != merged {
      try await exchange.upload(merged, pair: config)
      try Task.checkCancellation()
      guard config == pair else { return }
      uploaded = merged
    }
    status = "Last checked " + Date().formatted(date: .omitted, time: .standard)
  }
}

struct SyncSettings: View {
  private let sync = DeviceSync.shared
  @State private var folder = ""
  @State private var user = ""
  @State private var password = ""
  @State private var peer = ""
  @State private var code = ""
  @State private var failure = ""
  @State private var confirm = false
  var body: some View {
    Form {
      Section("This device") {
        Text(code).font(.caption.monospaced()).textSelection(.enabled)
        Button("Copy public key") { UIPasteboard.general.string = code }
        Text(sync.status).foregroundStyle(.secondary)
        if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
      }
      if sync.paired {
        Section("Paired device") {
          Text(sync.peerCode).font(.caption.monospaced())
          Button("Disconnect", role: .destructive) {
            do { try sync.disconnect() } catch { failure = error.localizedDescription }
          }
          Text(
            "Stops transfers here. Disconnect the other device as well to stop its uploads. Existing copies remain."
          )
        }
      } else {
        Section("Private WebDAV folder") {
          TextField("https://server/folder/", text: $folder).keyboardType(.URL)
          TextField("Username", text: $user)
          SecureField("App password", text: $password)
          TextField("Other device’s public key", text: $peer)
          Text(
            "Set up both devices with the same folder. Verify both keys in person. Saved personal chats and photos sync while Sequel is open and unlocked. Deletions sync too. Channels, temporary chats, permissions, and provider credentials stay local."
          )
          Button("Pair devices") { confirm = true }.disabled(code.isEmpty)
        }.autocorrectionDisabled().textInputAutocapitalization(.never)
      }
    }.navigationTitle("Device sync")
      .onAppear {
        do {
          code = try ProjectBox.identity().publicKey.rawRepresentation.base64EncodedString()
        } catch { failure = error.localizedDescription }
      }
      .alert("Share saved chats with this device?", isPresented: $confirm) {
        Button("Cancel", role: .cancel) {}
        Button("Pair and sync") {
          do {
            try sync.connect(folder: folder, user: user, password: password, code: peer)
            password = ""
            failure = ""
          } catch { failure = error.localizedDescription }
        }
      } message: {
        Text(peer)
      }
  }
}
