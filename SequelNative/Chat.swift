import Foundation

struct Agent: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = ""
  var instructions = ""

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
    return try JSONDecoder().decode([Agent].self, from: Data(contentsOf: library))
  }

  func writeAgents(_ agents: [Agent]) throws {
    try JSONEncoder().encode(agents).write(
      to: library, options: [.atomic, .completeFileProtection])
  }

  func read() throws -> [Chat] {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .map { try JSONDecoder().decode(Chat.self, from: Data(contentsOf: $0)) }
      .sorted { $0.updated > $1.updated }
  }

  func save(_ chat: Chat) throws {
    let url = folder.appendingPathComponent(chat.id.uuidString + ".json")
    if chat.messages.isEmpty && chat.members == nil {
      if FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
    } else {
      try JSONEncoder().encode(chat).write(to: url, options: [.atomic, .completeFileProtection])
    }
  }
}

struct Connection: Codable, Equatable {
  var endpoint = ""
  var model = ""

  var url: URL? {
    guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return url.appendingPathComponent("chat/completions")
  }

  func body(for messages: [Message], agent: Agent? = nil) throws -> Data {
    var items: [[String: Any]] = messages.map { message in
      var content: Any = message.attributedText
      if let image = message.photo {
        let encoded = "data:image/jpeg;base64," + image.base64EncodedString()
        let parts: [[String: Any]] = [
          ["type": "text", "text": message.text],
          ["type": "image_url", "image_url": ["url": encoded]],
        ]
        content = parts
      }
      return ["role": message.fromUser ? "user" : "assistant", "content": content]
    }
    if let agent { items.insert(["role": "system", "content": agent.instructions], at: 0) }
    return try JSONSerialization.data(withJSONObject: [
      "model": model, "stream": true, "messages": items,
    ])
  }

  struct Event: Decodable {
    struct Choice: Decodable {
      struct Delta: Decodable { let content: String? }
      let delta: Delta
    }
    let choices: [Choice]
  }

  static func token(_ line: String) throws -> String? {
    guard line.hasPrefix("data:") else { return "" }
    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
    if payload == "[DONE]" { return nil }
    return try JSONDecoder().decode(Event.self, from: Data(payload.utf8)).choices.first?.delta
      .content ?? ""
  }
}
