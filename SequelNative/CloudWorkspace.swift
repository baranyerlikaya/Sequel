import Foundation

/// Portable workspace. Never encode Library wholesale: permission grants, in-flight
/// provider receipts and automatic job approval belong to the device that issued them.
struct CloudWorkspace: Codable, Equatable {
  var schema = 1
  var chats: [Chat] = []
  var agents: [Agent] = []
  var providers: [Connection] = []
  var defaultAgentID: UUID?
  var collections: [CollectionItem] = []
  var tasks: [Schedule] = []
  var servers: [MCPServer] = []
  var cards = Library().cards
  var limits: [String: Limits] = [:]
  var usage: [UsageEntry] = []
  var diagnostics: [DiagnosticEntry] = []
  var snippets: [GraphNote] = []
  var graph = GraphDocument()
  var preferences: [String: Double] = [:]
  // Only transferable credentials. Keys include the exact endpoint and profile ID.
  var secrets: [String: String] = [:]
  var accounts: Set<String> {
    Set(providers.filter { $0.subscription == nil }.map(\.account) + servers.map(\.account))
  }

  static let switches = [
    "follow", "touch", "calm", "graphDots", "graphNames", "graphTags", "returnSends",
  ]
  static let scales = ["chatScale": [0.9, 1, 1.15, 1.3], "spacing": [2.0, 5, 8]]

  static func preferences(in defaults: UserDefaults) -> [String: Double] {
    var values: [String: Double] = [:]
    for key in switches + Array(scales.keys) where defaults.object(forKey: key) != nil {
      values[key] = defaults.double(forKey: key)
    }
    return values
  }

  func validate() throws {
    func unique<T: Identifiable>(_ values: [T]) -> Bool {
      Set(values.map(\.id)).count == values.count
    }
    guard schema == 1, unique(chats), unique(agents), unique(providers), unique(collections),
      unique(tasks), unique(servers), unique(usage), unique(diagnostics), unique(snippets),
      unique(graph.notes), Set(cards).count == cards.count,
      chats.allSatisfy({ ($0.members != nil || !$0.messages.isEmpty) && unique($0.messages) }),
      tasks.allSatisfy({ !$0.auto }), Set(secrets.keys).isSubset(of: accounts),
      preferences.allSatisfy({ key, value in
        Self.switches.contains(key)
          ? value == 0 || value == 1 : Self.scales[key]?.contains(value) == true
      })
    else { throw CloudIssue.invalid }
  }

  /// The last acknowledged record is the common ancestor. Missing IDs are
  /// deletions only when this device actually saw the corresponding item.
  func merged(with remote: Self, since base: Self) throws -> Self {
    try validate()
    try remote.validate()
    try base.validate()
    if remote == base || self == remote { return self }
    if self == base { return remote }

    func pick<T: Equatable>(_ local: T, _ other: T, _ original: T) -> T {
      local == original ? other : local
    }
    func map<T: Equatable>(_ local: [String: T], _ other: [String: T], _ old: [String: T])
      -> [String: T]
    {
      var result = other
      for key in Set(old.keys).union(local.keys) where local[key] != old[key] {
        result[key] = local[key]
      }
      return result
    }
    func rows<T: Identifiable & Equatable>(
      _ local: [T], _ other: [T], _ old: [T],
      conflict: (T, T, T?) -> T = { l, _, _ in l }
    ) -> [T] {
      if local == old || local == other { return other }
      if other == old { return local }
      let previous = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
      var changes = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
      var result = [T]()
      for r in other {
        let b = previous[r.id]
        guard let l = changes.removeValue(forKey: r.id) else {
          if b != r { result.append(r) }
          continue
        }
        if l == b || l == r {
          result.append(r)
        } else if r == b {
          result.append(l)
        } else {
          result.append(conflict(l, r, b))
        }
      }
      for l in local where changes[l.id] != nil && previous[l.id] != l { result.append(l) }
      return result
    }

    var result = Self()
    var copies = [Chat]()
    result.chats = rows(chats, remote.chats, base.chats) { local, other, old in
      var merged = local
      if other.messages.starts(with: local.messages) {
        merged.messages = other.messages
      } else if !local.messages.starts(with: other.messages) {
        // Preserve both histories if two devices continued the same conversation offline.
        var copy = local
        copy.id = UUID()
        copy.title += " (conflict)"
        copies.append(copy)
        return other
      }
      if let old {
        merged.pinned = pick(local.pinned, other.pinned, old.pinned)
        merged.title = pick(local.title, other.title, old.title)
        merged.titleFinal = pick(local.titleFinal, other.titleFinal, old.titleFinal)
        merged.members = pick(local.members, other.members, old.members)
        merged.folderID = pick(local.folderID, other.folderID, old.folderID)
        merged.projectID = pick(local.projectID, other.projectID, old.projectID)
        merged.symbol = pick(local.symbol, other.symbol, old.symbol)
        merged.category = pick(local.category, other.category, old.category)
        merged.effort = pick(local.effort, other.effort, old.effort)
      }
      merged.updated = max(local.updated, other.updated)
      return merged
    }
    result.chats.append(contentsOf: copies)
    result.chats.sort { $0.updated > $1.updated }
    result.agents = rows(agents, remote.agents, base.agents)
    result.providers = rows(providers, remote.providers, base.providers)
    result.defaultAgentID = pick(defaultAgentID, remote.defaultAgentID, base.defaultAgentID)
    result.collections = rows(collections, remote.collections, base.collections)
    result.tasks = rows(tasks, remote.tasks, base.tasks)
    result.servers = rows(servers, remote.servers, base.servers)
    result.cards = pick(cards, remote.cards, base.cards)
    result.limits = map(limits, remote.limits, base.limits)
    result.usage = rows(usage, remote.usage, base.usage).sorted { $0.date < $1.date }
    result.diagnostics = Array(
      rows(diagnostics, remote.diagnostics, base.diagnostics).sorted { $0.time > $1.time }.prefix(
        20))
    result.snippets = rows(snippets, remote.snippets, base.snippets)
    result.graph.notes = rows(graph.notes, remote.graph.notes, base.graph.notes)
    result.graph.positions = map(graph.positions, remote.graph.positions, base.graph.positions)
    result.graph.links = remote.graph.links.subtracting(base.graph.links.subtracting(graph.links))
      .union(graph.links.subtracting(base.graph.links))
    result.preferences = map(preferences, remote.preferences, base.preferences)
    let keep = result.accounts
    result.secrets = map(secrets, remote.secrets, base.secrets).filter { keep.contains($0.key) }
    if !result.agents.contains(where: { $0.id == result.defaultAgentID }) {
      result.defaultAgentID = nil
    }
    try result.validate()
    return result
  }
}

enum CloudIssue: LocalizedError {
  case invalid, unavailable, accountChanged, waitingForKey, draft, missingRecord
  var errorDescription: String? {
    switch self {
    case .invalid: "Couldn’t verify the iCloud data. Update Sequel on all devices and try again."
    case .unavailable: "Sign in to iCloud in Settings and enable iCloud for Sequel."
    case .accountChanged:
      "The Apple Account changed. Sync paused to protect your local data. Reconnect only with the original account."
    case .waitingForKey:
      "Waiting for the encryption key. Enable iCloud Passwords & Keychain on both devices."
    case .draft: "A chat was deleted elsewhere. Finish your draft to resume sync."
    case .missingRecord:
      "The iCloud copy is missing. Your local data is safe. Restore it from this device to resume sync."
    }
  }
}
