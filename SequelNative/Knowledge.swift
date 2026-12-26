import Foundation

struct GraphNote: Identifiable, Codable, Equatable {
  var id = UUID()
  var title = ""
  var text = ""
}

struct GraphEdge: Hashable, Codable {
  let a: String
  let b: String
  init(_ a: String, _ b: String) {
    self.a = min(a, b)
    self.b = max(a, b)
  }
  func includes(_ id: String) -> Bool { a == id || b == id }
  func other(_ id: String) -> String { a == id ? b : a }
}

struct GraphDocument: Codable, Equatable {
  var notes: [GraphNote] = []
  var links = Set<GraphEdge>()
  var positions: [String: CGPoint] = [:]

  static func read(at file: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
    return try Vault.read(Self.self, from: file)
  }

  func save(to file: URL) throws {
    try Vault.write(self, to: file)
  }

  mutating func remove(_ id: String) {
    notes.removeAll { $0.id.uuidString == id }
    links = links.filter { !$0.includes(id) }
    positions[id] = nil
  }
}

struct GraphNode: Identifiable, Equatable {
  enum Kind: String, CaseIterable {
    case chat = "Chat"
    case channel = "Channel"
    case agent = "Agent"
    case note = "Note"
    case tag = "Tag"
    var icon: String {
      switch self {
      case .chat: "bubble.left"
      case .channel: "number"
      case .agent: "person"
      case .note: "note.text"
      case .tag: "tag"
      }
    }
  }
  let id: String
  let title: String
  let kind: Kind
}

struct KnowledgeGraph {
  var nodes: [GraphNode] = []
  var edges = Set<GraphEdge>()
  var neighbors: [String: Set<String>] = [:]
  var positions: [String: CGPoint] = [:]
  var automatic = Set<GraphEdge>()

  init() {}

  init(chats: [Chat], agents: [Agent], document: GraphDocument, includeTags: Bool) {
    var index = [String: [String]]()
    for c in chats {
      nodes.append(
        GraphNode(id: c.id.uuidString, title: c.title, kind: c.members == nil ? .chat : .channel))
    }
    for a in agents {
      nodes.append(GraphNode(id: a.id.uuidString, title: a.name, kind: .agent))
    }
    for note in document.notes {
      nodes.append(GraphNode(id: note.id.uuidString, title: note.title, kind: .note))
    }
    let valid = Set(nodes.map(\.id))
    for node in nodes { index[node.title.lowercased(), default: []].append(node.id) }
    var tags = Set<String>()
    let pattern = try! NSRegularExpression(
      pattern: #"\[\[([^\]\n]{1,160})\]\]|(?:^|\s)#([\p{L}\p{N}_][\p{L}\p{N}_/-]{0,62})"#)
    func references(_ text: String, from id: String) {
      guard text.contains("[[") || (includeTags && text.contains("#")) else { return }
      for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        if let r = Range(match.range(at: 1), in: text) {
          let name =
            text[r].split(separator: "|", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces)
            .lowercased() ?? ""
          if let ids = index[name], ids.count == 1, let target = ids.first, target != id {
            automatic.insert(GraphEdge(id, target))
          }
        } else if includeTags, let r = Range(match.range(at: 2), in: text) {
          let title = "#" + text[r].lowercased()
          if tags.insert(title).inserted {
            nodes.append(GraphNode(id: title, title: title, kind: .tag))
          }
          automatic.insert(GraphEdge(id, title))
        }
      }
    }
    for c in chats {
      let id = c.id.uuidString
      for member in c.members ?? [] where valid.contains(member.uuidString) {
        automatic.insert(GraphEdge(id, member.uuidString))
      }
      references(c.title, from: id)
      for m in c.messages where m.fromUser { references(m.text, from: id) }
    }
    for n in document.notes {
      references(n.text, from: n.id.uuidString)
      references(n.title, from: n.id.uuidString)
    }
    edges = automatic.union(
      document.links.filter { valid.contains($0.a) && valid.contains($0.b) && $0.a != $0.b })
    for e in edges {
      neighbors[e.a, default: []].insert(e.b)
      neighbors[e.b, default: []].insert(e.a)
    }
    nodes.sort {
      let a = neighbors[$0.id]?.count ?? 0
      let b = neighbors[$1.id]?.count ?? 0
      return a == b ? $0.id < $1.id : a > b
    }
    positions = Self.layout(nodes.map(\.id), edges: edges, fixed: document.positions)
  }

  // A deterministic spring layout computed only when the graph changes.
  // Nearby buckets keep repulsion local as the library grows.
  private static func layout(_ ids: [String], edges: Set<GraphEdge>, fixed: [String: CGPoint])
    -> [String: CGPoint]
  {
    let indices = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
    let pairs = edges.sorted { ($0.a, $0.b) < ($1.a, $1.b) }.compactMap { e -> (Int, Int)? in
      guard let i = indices[e.a], let j = indices[e.b] else { return nil }
      return (i, j)
    }
    var points = ids.enumerated().map { i, id -> CGPoint in
      let angle = Double(i) * 2.39996
      let radius = Double(i).squareRoot() * 72
      return fixed[id] ?? CGPoint(x: radius * cos(angle), y: radius * sin(angle))
    }
    let locked = ids.map { fixed[$0] != nil }
    struct Cell: Hashable {
      let x: Int
      let y: Int
    }
    for step in 0..<48 {
      if Task.isCancelled { break }
      var buckets = [Cell: [Int]]()
      var force = Array(repeating: CGPoint.zero, count: ids.count)
      for i in points.indices {
        let p = points[i]
        let x = Int(floor(p.x / 150))
        let y = Int(floor(p.y / 150))
        for a in (x - 1)...(x + 1) {
          for b in (y - 1)...(y + 1) {
            guard let nearby = buckets[Cell(x: a, y: b)] else { continue }
            for j in nearby {
              let dx = p.x - points[j].x
              let dy = p.y - points[j].y
              let d = max(1, hypot(dx, dy))
              let k = max(0, 150 - d) * 0.22 / d
              force[i].x += dx * k
              force[i].y += dy * k
              force[j].x -= dx * k
              force[j].y -= dy * k
            }
          }
        }
        buckets[Cell(x: x, y: y), default: []].append(i)
      }
      for (i, j) in pairs {
        let dx = points[j].x - points[i].x
        let dy = points[j].y - points[i].y
        let d = max(1, hypot(dx, dy))
        let k = (d - 133) * 0.075 / d
        force[i].x += dx * k
        force[i].y += dy * k
        force[j].x -= dx * k
        force[j].y -= dy * k
      }
      for i in points.indices where !locked[i] {
        let cap = CGFloat(48 - step) * 0.55
        points[i].x += min(cap, max(-cap, force[i].x - points[i].x * 0.008))
        points[i].y += min(cap, max(-cap, force[i].y - points[i].y * 0.008))
      }
    }
    return Dictionary(uniqueKeysWithValues: zip(ids, points))
  }
}
