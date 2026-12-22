import Foundation
import Observation

@Observable @MainActor
final class Workspace {
  private let archive: Archive
  private(set) var chats: [Chat] = []
  private(set) var agents: [Agent] = []
  private(set) var current = Chat()
  private(set) var connection = Connection()
  var connected = false
  var temporary = false
  var draft = ""
  var photo: Data?
  var partial = ""
  private(set) var speaker: Agent?
  private(set) var responseID = UUID()
  // Keep the same identity from the thinking indicator through the final line.
  var visibleMessages: [Message] {
    guard busy else { return current.messages }
    return current.messages + [
      Message(id: responseID, text: partial, fromUser: false, agent: speaker?.attribution)
    ]
  }
  var error: String?
  private var job: Task<Void, Never>?
  private var run = UUID()
  private var drafts: [UUID: String] = [:]
  private var photos: [UUID: Data] = [:]
  var busy: Bool { job != nil }
  func resolve(_ ids: [UUID]) -> [Agent] {
    ids.compactMap { id in agents.first { $0.id == id } }
  }
  var team: [Agent] { resolve(current.members ?? []) }
  var remaining: [Agent] { resolve(current.remaining) }
  var addressed: Agent? {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    return team.filter { $0.match(text) != nil }.max { $0.name.count < $1.name.count }
  }
  var canSend: Bool {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    if let member = addressed, let range = member.match(text) {
      return !text[range.upperBound...].drop(while: { $0.isWhitespace || ",:".contains($0) })
        .isEmpty
    }
    return !text.isEmpty && (current.members == nil || !team.isEmpty)
  }
  var model: String { connected ? connection.model : String(localized: "On device") }

  init(archive: Archive) {
    self.archive = archive
    do {
      chats = try archive.read()
      agents = try archive.readAgents()
      if let data = UserDefaults.standard.data(forKey: "connection") {
        connection = try JSONDecoder().decode(Connection.self, from: data)
        connected = UserDefaults.standard.bool(forKey: "connected") && connection.url != nil
      }
    } catch { self.error = error.localizedDescription }
  }

  func configure(_ service: Connection, key: String) throws {
    guard service.url != nil else { throw ChatFailure.connection }
    try Keychain.save(key, for: service.endpoint)
    if connection.endpoint != service.endpoint && !connection.endpoint.isEmpty {
      try Keychain.save("", for: connection.endpoint)
    }
    UserDefaults.standard.set(try JSONEncoder().encode(service), forKey: "connection")
    connection = service
    selectModel(remote: true)
  }

  func disconnect() throws {
    try Keychain.save("", for: connection.endpoint)
    connection = Connection()
    UserDefaults.standard.removeObject(forKey: "connection")
    selectModel(remote: false)
  }

  func selectModel(remote: Bool) {
    connected = remote
    UserDefaults.standard.set(remote, forKey: "connected")
  }

  @discardableResult
  func saveAgent(_ edited: Agent) throws -> Agent {
    var agent = edited
    agent.name = edited.name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    agent.instructions = edited.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !agent.name.isEmpty, !agent.instructions.isEmpty,
      !agent.name.contains(where: { "@,:".contains($0) })
    else { throw AgentError.incomplete }
    guard
      !agents.contains(where: {
        $0.id != agent.id && $0.name.caseInsensitiveCompare(agent.name) == .orderedSame
      })
    else { throw AgentError.duplicate }
    var next = agents
    if let i = next.firstIndex(where: { $0.id == agent.id }) {
      next[i] = agent
    } else {
      next.append(agent)
    }
    try archive.writeAgents(next)
    agents = next
    return agent
  }

  func deleteAgent(_ agent: Agent) throws {
    let next = agents.filter { $0.id != agent.id }
    try archive.writeAgents(next)
    agents = next
    // Preserve historical names, but no deleted instructions or live membership.
    for var chat in chats where chat.members?.contains(agent.id) == true {
      chat.members?.removeAll { $0 == agent.id }
      save(chat)
    }
  }

  func configureChannel(_ title: String, members: [UUID], creating: Bool) {
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    var seen = Set<UUID>()
    let ordered = resolve(members).map(\.id).filter { seen.insert($0).inserted }
    guard !name.isEmpty, !ordered.isEmpty else { return }
    if creating {
      open(Chat(title: name, members: ordered))
    } else {
      guard !busy, current.members != nil else { return }
      current.title = name
      current.members = ordered
    }
    save(current)
  }

  func address(_ agent: Agent?) {
    guard current.members != nil else { return }
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    if let range = addressed?.match(text) {
      draft = String(
        text[range.upperBound...].drop(while: { $0.isWhitespace || ",:".contains($0) }))
    }
    if let agent, team.contains(agent) { draft = "@" + agent.name + " " + draft }
  }

  func open(_ chat: Chat = Chat(), temporary: Bool = false) {
    stop()
    if !self.temporary && (!current.messages.isEmpty || current.members != nil) {
      drafts[current.id] = draft
      photos[current.id] = photo
    }
    current = chat
    self.temporary = temporary
    draft = drafts.removeValue(forKey: chat.id) ?? ""
    photo = photos.removeValue(forKey: chat.id)
  }

  func save(_ chat: Chat) {
    if temporary && current.id == chat.id { return }
    do {
      try archive.save(chat)
      chats.removeAll { $0.id == chat.id }
      if !chat.messages.isEmpty || chat.members != nil { chats.append(chat) }
      chats.sort { $0.updated > $1.updated }
      if current.id == chat.id { current = chat }
    } catch { self.error = error.localizedDescription }
  }

  func delete(_ chat: Chat) {
    if current.id == chat.id { open() }
    drafts[chat.id] = nil
    photos[chat.id] = nil
    var empty = chat
    empty.messages = []
    empty.members = nil
    save(empty)
  }

  func send() {
    guard !busy, canSend else { return }
    if photo != nil && !connected {
      error = ChatFailure.photo.localizedDescription
      return
    }
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    if current.members != nil && text.hasPrefix("@") && addressed == nil {
      error = AgentError.missing.localizedDescription
      return
    }
    let recipients = current.members == nil ? nil : (addressed.map { [$0.id] } ?? team.map(\.id))
    current.append(Message(text: text, fromUser: true, photo: photo, recipients: recipients))
    draft = ""
    photo = nil
    save(current)
    generate()
  }

  // Editing and retrying older turns create a branch so the original stays available.
  func branch(at message: Message) {
    guard !busy, let i = current.messages.firstIndex(where: { $0.id == message.id }) else { return }
    let prefix = Array(current.messages.prefix(i))
    let original = current
    var copy = Chat(title: original.title, messages: prefix, members: original.members)
    if message.fromUser {
      open(copy, temporary: temporary)
      draft = message.text
      photo = message.photo
    } else {
      if i == current.messages.count - 1 {
        copy.id = current.id
        copy.pinned = current.pinned
      }
      open(copy, temporary: temporary)
      generate()
    }
  }

  func stop() {
    run = UUID()
    job?.cancel()
    job = nil
    if !partial.isEmpty {
      current.append(
        Message(id: responseID, text: partial, fromUser: false, agent: speaker?.attribution))
      save(current)
    }
    partial = ""
    speaker = nil
  }

  func generate() {
    guard !busy else { return }
    let turns: [Agent?]
    if current.members != nil {
      turns = remaining.map { Optional($0) }
    } else {
      guard current.messages.last?.fromUser == true else { return }
      turns = [nil]
    }
    guard !turns.isEmpty else { return }
    let id = UUID()
    run = id
    responseID = UUID()
    let service = connected ? connection : nil
    job = Task {
      do {
        for agent in turns {
          guard run == id else { return }
          speaker = agent
          let result = try await Reply.stream(
            current.request(for: agent), using: service, agent: agent
          ) { [weak self] text in
            if self?.run == id && self?.speaker == agent { self?.partial = text }
          }
          guard run == id else { return }
          current.append(
            Message(id: responseID, text: result, fromUser: false, agent: agent?.attribution))
          responseID = UUID()
          partial = ""
          save(current)
        }
      } catch {
        guard run == id else { return }
        self.error = error.localizedDescription
      }
      speaker = nil
      partial = ""
      job = nil
    }
  }
}
