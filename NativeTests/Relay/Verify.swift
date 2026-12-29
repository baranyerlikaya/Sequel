import Foundation

@main enum Verify {
  static func main() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let a = folder.appendingPathComponent("a")
    let b = folder.appendingPathComponent("b")
    for url in [a, b] {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    let key = RelayConfig.generateKey()
    let url = CommandLine.arguments[1]
    let password = ProcessInfo.processInfo.environment["RELAY_PASSWORD"]!
    func client(_ dir: URL, _ secret: String, create: Bool = false) throws -> RelayExchange {
      let config = try RelayConfig(
        endpoint: url, user: "sequel", password: password, key: secret, create: create)
      return RelayExchange(config: config, folder: dir)
    }
    let first = try client(a, key, create: true)
    let second = try client(b, key)
    do {
      _ = try await second.fetch()
      fatalError()
    } catch RelayIssue.missing {}
    let empty = try await first.fetch()
    precondition(empty.remote == nil)
    var original = CloudWorkspace()
    original.chats = [Chat(messages: [Message(text: "private test payload", fromUser: true)])]
    try await first.commit(original, replacing: nil)
    let received = try await second.fetch()
    precondition(received.remote?.workspace == original)
    try await second.commit(original, replacing: received.remote)
    let again = try await first.fetch()
    precondition(again.remote?.workspace == original)
    let wrong = try client(b, RelayConfig.generateKey())
    do {
      _ = try await wrong.fetch()
      fatalError()
    } catch RelayIssue.damaged {}
    var left = original
    left.chats.append(Chat(messages: [Message(text: "left edit", fromUser: true)]))
    var right = original
    right.chats.append(Chat(messages: [Message(text: "right edit", fromUser: true)]))
    try await first.commit(left, replacing: again.remote)
    do {
      try await second.commit(right, replacing: received.remote)
      fatalError()
    } catch RelayIssue.conflict {}
    let retry = try await second.fetch()
    let merged = try right.merged(with: retry.remote!.workspace, since: retry.base!.workspace)
    precondition(merged.chats.count == 3)
    try await second.commit(merged, replacing: retry.remote)
    let restarted = try client(a, key)
    let final = try await restarted.fetch()
    precondition(final.base?.workspace == left && final.remote?.workspace == merged)
    print("Encrypted relay checks passed")
  }
}
