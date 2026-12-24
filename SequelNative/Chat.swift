import Foundation

// An empty model tracks this provider's default. Pin the endpoint so a later
// change of host cannot silently redirect backup requests.
struct AgentBackup: Codable, Hashable {
  let providerID: UUID
  let endpoint: String
  let model: String
  init(_ provider: Connection, model: String) {
    providerID = provider.id
    endpoint = provider.endpoint
    self.model = model
  }
  func resolve(in providers: ProviderLibrary) -> Connection? {
    guard
      var provider = providers.services.first(where: {
        $0.id == providerID && $0.endpoint == endpoint
      })
    else { return nil }
    if !model.isEmpty { provider.model = model }
    return provider.url == nil ? nil : provider
  }
}

struct Agent: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = ""
  var instructions = ""
  var providerID: UUID?
  var style: AgentStyle?
  var backups: [AgentBackup]?
  func resolvedBackups(in providers: ProviderLibrary, excluding primary: Connection?)
    -> [Connection]
  {
    var seen = Set<AgentBackup>()
    if let primary { seen.insert(AgentBackup(primary, model: primary.model)) }
    return (backups ?? []).compactMap { choice in
      guard let provider = choice.resolve(in: providers),
        seen.insert(AgentBackup(provider, model: provider.model)).inserted
      else { return nil }
      var result = overrides(provider)
      result.model = provider.model
      return result
    }
  }

  mutating func assignModel(_ choice: AgentBackup, at index: Int?, in providers: ProviderLibrary)
    -> String?
  {
    let choices = backups ?? []
    let provider = providers.services.first { $0.id == providerID }
    guard let resolved = choice.resolve(in: providers) else {
      return "Choose an available model."
    }
    func same(_ other: Connection?) -> Bool {
      other?.id == resolved.id && other?.model == resolved.model
    }
    if let index {
      if same(provider.map { overrides($0) }) { return "That model is already the primary." }
      if choices.enumerated().contains(where: {
        $0.offset != index && same($0.element.resolve(in: providers))
      }) {
        return "That model is already a backup."
      }
      guard index >= 0 && index <= choices.count else {
        return "The backup list changed. Try again."
      }
      var list = choices
      if list.indices.contains(index) { list[index] = choice } else { list.append(choice) }
      backups = list
    } else {
      providerID = resolved.id
      var style = self.style ?? AgentStyle()
      style.model = choice.model
      self.style = style
      backups = choices.filter { !same($0.resolve(in: providers)) }
    }
    return nil
  }

  struct Attribution: Codable, Equatable {
    let id: UUID
    let name: String
  }

  var attribution: Attribution { Attribution(id: id, name: name) }

  func match(_ text: String) -> Range<String.Index>? {
    guard let tag = text.range(of: "@" + name, options: [.caseInsensitive, .anchored]) else {
      return nil
    }
    guard let next = text[tag.upperBound...].first else { return tag }
    return next.isWhitespace || ",:".contains(next) ? tag : nil
  }
}

enum AgentError: LocalizedError {
  case incomplete, duplicate, missing
  var errorDescription: String? {
    switch self {
    case .incomplete: "Enter a name without @, commas or colons, and add instructions."
    case .duplicate: "An agent already uses that name."
    case .missing: "Choose a member of this channel or remove the mention."
    }
  }
}

struct Message: Codable, Identifiable, Equatable {
  var id = UUID()
  var text: String
  var fromUser: Bool
  var photo: Data?
  var agent: Agent.Attribution?
  var recipients: [UUID]?
  var backupUsed: String?
  var author: String { fromUser ? "User" : agent?.name ?? "Assistant" }
  var attributedText: String { agent.map { $0.name + ": " + text } ?? text }
}

struct Chat: Codable, Identifiable, Equatable {
  var id = UUID()
  var title = ""
  var updated = Date()
  var pinned = false
  var messages: [Message] = []
  var members: [UUID]?
  var folderID: UUID?
  var projectID: UUID?
  var category: String?

  // Persisted replies are the progress marker, including after a relaunch.
  var remaining: [UUID] {
    guard let members, let index = messages.lastIndex(where: { $0.fromUser }),
      let recipients = messages[index].recipients
    else { return [] }
    let completed = Set(messages.dropFirst(index + 1).compactMap { $0.agent?.id })
    return recipients.filter { members.contains($0) && !completed.contains($0) }
  }

  func request(for agent: Agent?) -> Chat {
    guard let agent else { return self }
    var context = self
    // Explicit handoff keeps sequential turns valid on chat completion servers.
    context.messages.append(
      Message(
        text: "Your turn, " + agent.name + ". Respond to the user's last request above.",
        fromUser: true))
    return context
  }

  mutating func append(_ message: Message) {
    if messages.isEmpty && members == nil {
      title = String(
        message.text.split(whereSeparator: { $0.isWhitespace })
          .joined(separator: " ").prefix(60))
      if title.isEmpty && message.photo != nil { title = "Photo" }
    }
    messages.append(message)
    updated = Date()
  }

  func matches(_ query: String) -> Bool {
    query.isEmpty || title.localizedCaseInsensitiveContains(query)
      || messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
  }

  var transcript: String {
    messages.map { $0.author + ": " + $0.text }.joined(separator: "\n\n")
  }

  // Keep the most recent messages and always include the newest prompt.
  var devicePrompt: String {
    var prompt = ""
    for message in messages.reversed() {
      let next = message.author + ": " + message.text + "\n"
      if !prompt.isEmpty && next.count + prompt.count > 6500 { break }
      prompt = next + prompt
    }
    return prompt + "Assistant:"
  }
}

struct Archive {
  let folder: URL

  private var library: URL { folder.appendingPathComponent("agents.data") }
  func readAgents() throws -> [Agent] {
    guard FileManager.default.fileExists(atPath: library.path) else { return [] }
    return try Vault.read([Agent].self, from: library)
  }

  func writeAgents(_ agents: [Agent]) throws {
    try Vault.write(agents, to: library)
  }

  func read() throws -> [Chat] {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .map { try Vault.read(Chat.self, from: $0) }
      .sorted { $0.updated > $1.updated }
  }

  func save(_ chat: Chat) throws {
    let url = folder.appendingPathComponent(chat.id.uuidString + ".json")
    if chat.messages.isEmpty && chat.members == nil {
      if FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
    } else {
      try Vault.write(chat, to: url)
    }
  }
}

// One revision vector per conversation. Missing content is a deletion, never an empty draft.
struct Replica: Codable, Equatable {
  var version: [String: Int]
  var revision = UUID()
  var value: Chat?

  mutating func edit(_ chat: Chat?, author: String) {
    value = chat
    revision = UUID()
    version[author, default: 0] += 1
  }

  func dominates(_ other: Replica) -> Bool {
    other.version.allSatisfy { version[$0.key, default: 0] >= $0.value }
  }
}

struct ChatSnapshot: Codable, Equatable {
  var items: [UUID: Replica] = [:]

  mutating func capture(_ chats: [Chat], author: String) {
    var missing = Set(items.keys)
    for var chat in chats where chat.members == nil && !chat.messages.isEmpty {
      // Membership identifiers are meaningful only in the device's own library.
      chat.folderID = nil
      chat.projectID = nil
      missing.remove(chat.id)
      if var old = items[chat.id] {
        if old.value != chat {
          old.edit(chat, author: author)
          items[chat.id] = old
        }
      } else {
        items[chat.id] = Replica(version: [author: 1], value: chat)
      }
    }
    for id in missing where items[id]?.value != nil { items[id]?.edit(nil, author: author) }
  }

  mutating func merge(_ incoming: ChatSnapshot) {
    for (id, remote) in incoming.items {
      guard let local = items[id] else {
        items[id] = remote
        continue
      }
      if local.dominates(remote) { continue }
      if remote.dominates(local) {
        items[id] = remote
        continue
      }
      // Concurrent edits converge deterministically. Keep a second copy for divergent text.
      let pair = [local, remote].sorted { $0.revision.uuidString < $1.revision.uuidString }
      var winner = pair[1]
      var other = pair[0]
      if winner.value == nil { swap(&winner, &other) }
      if let a = winner.value, let b = other.value {
        if b.messages.starts(with: a.messages) && b.messages.count > a.messages.count {
          swap(&winner, &other)
        } else if !a.messages.starts(with: b.messages) && !b.messages.starts(with: a.messages),
          items[other.revision] == nil
        {
          var copy = b
          copy.id = other.revision
          copy.title += " (conflict)"
          items[copy.id] = Replica(version: other.version, revision: copy.id, value: copy)
        }
      }
      winner.version.merge(other.version, uniquingKeysWith: max)
      items[id] = winner
    }
  }
}
