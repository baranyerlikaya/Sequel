import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

private enum ProjectBox {
  typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
  typealias PublicKey = Curve25519.KeyAgreement.PublicKey
  struct Snapshot: Codable {
    struct Thread: Codable {
      var title: String
      var text: String
    }
    var title: String
    var brief: String
    var threads: [Thread]
  }
  struct Parcel: Codable {
    let sender: Data
    let encapsulated: Data
    let contents: Data
  }
  static let info = Data("Sequel.project.snapshot.v1".utf8)
  static func identity() throws -> PrivateKey {
    let account = "sharing.hpke.identity"
    let secret = try Keychain.read(account)
    if secret.isEmpty {
      let key = PrivateKey()
      try Keychain.save(key.rawRepresentation.base64EncodedString(), for: account)
      return key
    }
    guard let bytes = Data(base64Encoded: secret) else { throw FeatureIssue.restricted }
    return try PrivateKey(rawRepresentation: bytes)
  }
  static func seal(_ project: Snapshot, for code: String) throws -> Data {
    guard let raw = Data(base64Encoded: code.trimmingCharacters(in: .whitespacesAndNewlines)) else {
      throw FeatureIssue.invalid
    }
    let key = try identity()
    let other = try PublicKey(rawRepresentation: raw)
    var sender = try HPKE.Sender(
      recipientKey: other, ciphersuite: .Curve25519_SHA256_ChachaPoly, info: info,
      authenticatedBy: key)
    let content = try JSONEncoder().encode(project)
    guard content.count < 8_000_000 else { throw FeatureIssue.invalid }
    let parcel = try Parcel(
      sender: key.publicKey.rawRepresentation, encapsulated: sender.encapsulatedKey,
      contents: sender.seal(content))
    return try JSONEncoder().encode(parcel)
  }
  static func open(_ data: Data, expected: String) throws -> Snapshot {
    let parcel = try JSONDecoder().decode(Parcel.self, from: data)
    guard
      parcel.sender.base64EncodedString()
        == expected.trimmingCharacters(in: .whitespacesAndNewlines)
    else { throw FeatureIssue.restricted }
    var recipient = try HPKE.Recipient(
      privateKey: identity(), ciphersuite: .Curve25519_SHA256_ChachaPoly, info: info,
      encapsulatedKey: parcel.encapsulated,
      authenticatedBy: PublicKey(rawRepresentation: parcel.sender))
    return try JSONDecoder().decode(Snapshot.self, from: recipient.open(parcel.contents))
  }
}

private enum ProjectNetwork {
  static func transfer(base: String, token: String, data: Data?, cid: String) async throws -> Data {
    guard let root = Connection(endpoint: base).base else { throw FeatureIssue.invalid }
    let url: URL
    if data != nil {
      url = root.appendingPathComponent("api/v0/add").appending(queryItems: [
        URLQueryItem(name: "cid-version", value: "1")
      ])
    } else {
      guard !cid.isEmpty, cid.count < 160, cid.allSatisfy({ $0.isLetter || $0.isNumber }) else {
        throw FeatureIssue.invalid
      }
      url = root.appendingPathComponent("api/v0/cat").appending(queryItems: [
        URLQueryItem(name: "arg", value: cid)
      ])
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let data {
      let boundary = UUID().uuidString
      request.setValue(
        "multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
      request.httpBody =
        Data(
          "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"project.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n"
            .utf8) + data + Data("\r\n--\(boundary)--\r\n".utf8)
    }
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      throw ChatFailure.connection
    }
    var result = Data()
    for try await byte in bytes {
      guard result.count < 12_000_000 else { throw FeatureIssue.invalid }
      result.append(byte)
    }
    return result
  }
}

struct ProjectTransfer: View {
  let store: Workspace
  var project: CollectionItem? = nil
  @Environment(\.dismiss) private var dismiss
  @State private var publicKey = ""
  @State private var peer = ""
  @State private var parcel: URL?
  @State private var incoming: ProjectBox.Snapshot?
  @State private var importing = false
  @State private var message = ""
  @State private var network = false
  @State private var endpoint = ""
  @State private var credential = ""
  @State private var cid = ""
  @State private var busy = false
  @State private var confirming = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(publicKey).font(.caption.monospaced()).textSelection(.enabled)
          ShareLink(item: publicKey) { Label("Share my public key", systemImage: "key") }
        } header: {
          Text("This device")
        } footer: {
          Text(
            "Exchange public keys with the other person over a trusted channel. Each device keeps its own private key."
          )
        }
        Section(project == nil ? "Sender’s public key" : "Recipient’s public key") {
          TextField("Paste verified public key", text: $peer, axis: .vertical)
            .onChange(of: peer) { _, _ in
              clear()
              incoming = nil
              cid = ""
            }
        }
        if let project {
          Section {
            Text(
              "This copy includes the project name, description and saved chat text. Photos, credentials and agent settings stay here."
            )
            Button("Encrypt copy") { prepare(project) }.disabled(peer.isEmpty)
            if let parcel {
              ShareLink(item: parcel) {
                Label("Send encrypted file", systemImage: "square.and.arrow.up")
              }
            }
          }
        } else {
          Button("Open encrypted file", systemImage: "doc") { importing = true }.disabled(
            peer.isEmpty)
          if let incoming {
            Section(incoming.title) {
              Text("\(incoming.threads.count) conversations · Independent copy")
              Button("Import project") { receive(incoming) }
            }
          }
        }
        Section {
          Toggle("IPFS transfer", isOn: $network)
          if network {
            TextField("Your HTTPS Kubo API origin", text: $endpoint).keyboardType(.URL).onChange(
              of: endpoint
            ) { _, _ in credential = "" }
            SecureField("Bearer token (optional)", text: $credential)
            if project == nil {
              TextField("Content ID", text: $cid)
            } else if !cid.isEmpty {
              ShareLink(item: cid) { Label("Share content ID", systemImage: "link") }
            }
            Button(project == nil ? "Download and decrypt" : "Publish encrypted copy") {
              if project != nil { confirming = true } else { Task { await transfer() } }
            }.disabled(
              busy || endpoint.isEmpty || peer.isEmpty || (project != nil && parcel == nil))
            if busy { ProgressView() }
          }
        } footer: {
          if network {
            Text(
              "Use a trusted IPFS node. Public ciphertext may persist indefinitely. The node can see the sender’s public key, timing and file size. No automatic uploads."
            )
          }
        }
        if !message.isEmpty { Text(message).font(.footnote) }
      }.autocorrectionDisabled().textInputAutocapitalization(.never)
        .navigationTitle(project == nil ? "Receive project" : "Share project")
        .toolbar { Button("Done") { dismiss() } }
        .confirmationDialog(
          "Publish this encrypted snapshot to IPFS?", isPresented: $confirming,
          titleVisibility: .visible
        ) {
          Button("Publish") { Task { await transfer() } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
          do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount: 12_000_001), data.count <= 12_000_000 else {
              throw FeatureIssue.invalid
            }
            incoming = try ProjectBox.open(data, expected: peer)
            message = ""
          } catch { message = "Could not open the file. Verify the keys and recipient." }
        }
        .task {
          do {
            publicKey = try ProjectBox.identity().publicKey.rawRepresentation.base64EncodedString()
          } catch { message = error.localizedDescription }
        }
        .onDisappear { clear() }
    }
  }
  private func clear() {
    if let parcel { try? FileManager.default.removeItem(at: parcel) }
    parcel = nil
  }
  private func prepare(_ project: CollectionItem) {
    clear()
    message = ""
    cid = ""
    let chats = store.chats.filter { $0.projectID == project.id }
    let snap = ProjectBox.Snapshot(
      title: project.name, brief: project.brief,
      threads: chats.map { .init(title: $0.title, text: $0.transcript) })
    do {
      let bytes = try ProjectBox.seal(snap, for: peer)
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString + ".sequelproject")
      try bytes.write(to: url, options: [.atomic, .completeFileProtection])
      parcel = url
    } catch {
      message = "Could not encrypt. Check the recipient key and keep the project under 8 MB."
    }
  }
  private func transfer() async {
    busy = true
    message = ""
    defer { busy = false }
    do {
      let data = try parcel.map { try Data(contentsOf: $0) }
      guard (project == nil) == (data == nil) else { throw FeatureIssue.invalid }
      let result = try await ProjectNetwork.transfer(
        base: endpoint, token: credential, data: data, cid: cid)
      if data == nil {
        incoming = try ProjectBox.open(result, expected: peer)
      } else {
        guard
          let value = (try JSONSerialization.jsonObject(with: result) as? [String: Any])?["Hash"]
            as? String
        else { throw FeatureIssue.invalid }
        cid = value
      }
    } catch { message = error.localizedDescription }
  }
  private func receive(_ snapshot: ProjectBox.Snapshot) {
    let item = CollectionItem(
      name: String(snapshot.title.prefix(128)), project: true, brief: snapshot.brief,
      symbol: "square.stack.3d.up")
    guard snapshot.threads.count <= 1000 else {
      message = "Too many conversations."
      return
    }
    if store.update({ $0.collections.append(item) }) {
      for t in snapshot.threads {
        let msg = Message(text: t.text, fromUser: false)
        store.save(Chat(title: t.title, messages: [msg], projectID: item.id))
      }
      dismiss()
    }
  }
}
