import Foundation

struct CollectionItem: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = ""
  var project = false
  var brief = ""
  var symbol = "folder"
}

enum Card: String, CaseIterable, Codable, Identifiable {
  case activity = "Activity"
  case conversations = "Recent chats"
  case favorites = "Pinned"
  case projects = "Projects"
  case agents = "Agents"
  case schedule = "Schedule"
  case limits = "Limits"
  case graph = "Graph"
  var id: String { rawValue }
  var title: String { self == .schedule ? "Scheduled jobs" : rawValue }
  var icon: String {
    switch self {
    case .activity: "chart.bar"
    case .conversations: "bubble.left.and.bubble.right"
    case .favorites: "pin"
    case .projects: "square.stack.3d.up"
    case .agents: "person.2"
    case .schedule: "calendar"
    case .limits: "gauge.with.dots.needle.50percent"
    case .graph: "point.3.connected.trianglepath.dotted"
    }
  }
  static func parse(_ reply: String) throws -> [Card] {
    let data = Data(reply.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
    let list = try JSONDecoder().decode([Card].self, from: data)
    guard !list.isEmpty, Set(list).count == list.count else { throw FeatureIssue.invalid }
    return list
  }
}

enum FeatureIssue: LocalizedError {
  case invalid
  case limit(String)
  case unavailable, restricted
  var errorDescription: String? {
    switch self {
    case .invalid: "Check the values and try again."
    case .limit(let name): "The daily limit for \(name) has been reached. Review Usage in Settings."
    case .unavailable: "This connection is no longer available. Choose another provider."
    case .restricted: "The data could not be opened. Verify the recipient key and file."
    }
  }
}

struct MCPServer: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = ""
  var endpoint = ""
  var account: String { "mcp." + id.uuidString + "." + endpoint }
}

enum JobAction: String, Codable, CaseIterable {
  case agent = "Run agent"
  case model = "Ask a model"
  case digest = "Project digest"
  case tool = "Run MCP tool"
  case report = "Usage report"
  var usesAI: Bool { self == .agent || self == .model || self == .digest }
}
struct JobRun: Codable, Identifiable, Equatable {
  var id = UUID()
  var started = Date()
  var finished: Date?
  var status = "Running"
  var output: UUID?
}
struct Schedule: Identifiable, Codable, Equatable {
  enum Cadence: String, Codable, CaseIterable {
    case once = "Once"
    case daily = "Daily"
    case weekly = "Weekly"
    case hourly = "Hourly"
    case weekdays = "Weekdays"
  }
  var id = UUID()
  var title = ""
  var prompt = ""
  var due = Date().addingTimeInterval(3600)
  var cadence: Cadence = .once
  var active = true
  var auto = false
  var service: UUID?
  var endpoint: String?
  var model: String?
  var approvedBackups: [AgentBackup]?
  var lastRun: Date?
  var result: String?
  var action: JobAction?
  var agentID: UUID?
  var projectID: UUID?
  var serverID: UUID?
  var tool: String?
  var history: [JobRun]?
  var kind: JobAction { action ?? .model }
  mutating func advance(now: Date) {
    lastRun = now
    if cadence == .once {
      active = false
      return
    }
    let cal = Calendar.current
    let fields: Set<Calendar.Component>
    switch cadence {
    case .hourly: fields = [.minute]
    case .weekly: fields = [.weekday, .hour, .minute]
    default: fields = [.hour, .minute]
    }
    let time = cal.dateComponents(fields, from: due)
    if var next = cal.nextDate(after: now, matching: time, matchingPolicy: .nextTime) {
      if cadence == .weekdays {
        while [1, 7].contains(cal.component(.weekday, from: next)) {
          guard let day = cal.date(byAdding: .day, value: 1, to: next) else {
            active = false
            return
          }
          next = day
        }
      }
      due = next
    } else {
      active = false
    }
  }
}

struct Limits: Codable, Equatable {
  var requests = 0
  var tokens = 0
  var active: Bool { requests > 0 || tokens > 0 }
}

struct TokenReport: Equatable, Codable {
  var summary: String?
  var reasoningTokens: Int?
  var model: String?

  // Only collect explicitly public summaries. Never include signatures or opaque reasoning data.
  mutating func acceptSummary(_ line: String, api: ProviderAPI) -> Bool {
    typealias Object = [String: Any]
    guard line.hasPrefix("data:"), (summary?.utf8.count ?? 0) < 24000,
      let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? Object
    else { return false }
    var fragment = ""
    switch api {
    case .responses:
      if event["type"] as? String == "response.reasoning_summary_text.delta" {
        fragment = event["delta"] as? String ?? ""
      }
    case .gemini:
      let content = (event["candidates"] as? [Object])?.first?["content"] as? Object
      fragment = (content?["parts"] as? [Object] ?? []).filter { $0["thought"] as? Bool == true }
        .compactMap { $0["text"] as? String }.joined()
    case .chat, .claude: break
    }
    guard !fragment.isEmpty else { return false }
    summary = (summary ?? "") + String(fragment.prefix(24000))
    return true
  }
  var input: Int?
  var output: Int?
  var remaining: String?
  mutating func accept(_ line: String) {
    typealias Object = [String: Any]
    guard line.hasPrefix("data:"), line.contains("usage"),
      let obj = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? Object
    else { return }
    let inner = (obj["response"] as? Object) ?? (obj["message"] as? Object) ?? obj
    guard let usage = (inner["usage"] as? Object) ?? (inner["usageMetadata"] as? Object) else {
      return
    }
    let i =
      (usage["prompt_tokens"] as? Int) ?? (usage["input_tokens"] as? Int)
      ?? (usage["promptTokenCount"] as? Int)
    let o =
      (usage["completion_tokens"] as? Int) ?? (usage["output_tokens"] as? Int)
      ?? (usage["candidatesTokenCount"] as? Int)
    let details = (usage["output_tokens_details"] ?? usage["completion_tokens_details"]) as? Object
    if let count = (details?["reasoning_tokens"] ?? usage["thoughtsTokenCount"]) as? Int {
      reasoningTokens = max(0, count)
    }
    if let i { input = min(1_000_000_000, max(0, i)) }
    if let o { output = min(1_000_000_000, max(0, o)) }
  }
}

struct UsageEntry: Identifiable, Codable, Equatable {
  var id = UUID()
  var date = Date()
  var provider: String
  var name: String
  var model: String
  var agent: String?
  var input: Int
  var output = 0
  var estimated = true
  var duration: Double = 0
  var state = "Started"
  var remaining: String?
  var tokens: Int { input + output }
}

struct Library: Codable {
  var pendingReplies: [PendingReply]?
  var defaultAgentID: UUID?
  var collections: [CollectionItem] = []
  var historyGrants: Set<UUID>?
  var diagnostics: [DiagnosticEntry]?
  var tasks: [Schedule] = []
  var servers: [MCPServer] = []
  var cards: [Card] = [.activity, .conversations, .schedule, .projects, .agents, .graph]
  var limits: [String: Limits] = [:]
  var usage: [UsageEntry] = []
  var snippets: [GraphNote]?
  func check(service: Connection?, now: Date = Date()) throws {
    let id = service?.id.uuidString ?? "local"
    for key in ["all", id] {
      guard let limit = limits[key], limit.active else { continue }
      let today = usage.filter {
        (key == "all" || $0.provider == key) && Calendar.current.isDate($0.date, inSameDayAs: now)
      }
      if (limit.requests > 0 && today.count >= limit.requests)
        || (limit.tokens > 0 && today.reduce(0) { $0 + $1.tokens } >= limit.tokens)
      {
        throw FeatureIssue.limit(key == "all" ? "all models" : service?.label ?? "On device")
      }
    }
  }
}

enum OrbMood: String, CaseIterable, Codable {
  case calm = "Calm"
  case happy = "Happy"
  case curious = "Curious"
  case focused = "Focused"
  case sleepy = "Sleepy"
  case playful = "Playful"
  case shy = "Shy"
  case amazed = "Amazed"
  case kitty = "Kitty"
  case sunny = "Sunny"
  case giggle = "Giggle"
  case mellow = "Mellow"
  case pixel = "Pixel"
  case star = "Star"
}

enum OrbTint: String, CaseIterable, Codable {
  case silver = "Silver"
  case sky = "Sky"
  case lilac = "Lilac"
  case rose = "Rose"
  case peach = "Peach"
  case honey = "Honey"
  case lime = "Lime"
  case mint = "Mint"
  case pearl = "Pearl"
  case smoke = "Smoke"
  case lagoon = "Lagoon"
  case coral = "Coral"
  var rgb: Int {
    switch self {
    case .silver: 0xE2E2E2
    case .sky: 0x78BEFF
    case .lilac: 0xBAA1FF
    case .rose: 0xFF92B8
    case .peach: 0xFF9979
    case .honey: 0xFFD16F
    case .lime: 0xC4EB71
    case .mint: 0x71E6BD
    case .pearl: 0xFFF9EC
    case .smoke: 0x989CA6
    case .lagoon: 0x56CFD8
    case .coral: 0xFF8071
    }
  }
}

// The same 100-unit drawing space is used by list cells and the large live preview.
struct OrbGeometry {
  let mood: OrbMood
  let t: Double
  let energy: Double
  let speaking: Bool
  var beat: Double { speaking ? 0.5 + 0.5 * sin(t * 10 + sin(t * 4)) : 0 }
  var lift: Double { energy * sin(t * 2.1) }
  func edge(_ index: Int) -> CGPoint {
    let a = Double(index) * .pi / 48
    let base: Double
    switch mood {
    case .shy: base = 42 - 3 * sin(3 * a)
    case .amazed: base = 42 - 4 * cos(2 * a)
    case .kitty:
      let ear = abs(cos(a)) - 0.64
      base = 41 + 3 * cos(2 * a) + (sin(a) < 0 ? 12 * exp(-65 * ear * ear) : 0)
    case .sunny: base = 42 + 4 * cos(9 * a + lift * 0.4)
    case .giggle: base = 42 + 3 * sin(4 * a + lift)
    case .mellow: base = 41 + 4 * cos(2 * a) - 2 * cos(6 * a)
    case .pixel: base = 42 / pow(pow(cos(a), 6) + pow(sin(a), 6), 1.0 / 6)
    case .star: base = 40 - 7 * sin(5 * a)
    case .calm: base = 45
    case .happy: base = 42 + 3.4 * sin(3 * a)
    case .curious: base = 42 + 3.7 * cos(3 * a + 0.65)
    case .focused: base = 43 - 3.2 * cos(4 * a)
    case .sleepy: base = 41 + 4.5 * cos(2 * a)
    case .playful: base = 40 + 4 * cos(5 * a + 0.55 + 0.4 * lift)
    }
    let wave = sin(3 * a + 1.4 * t) + 0.65 * cos(4 * a - 1.9 * t)
    let r = base + energy * wave + beat * 1.25 * sin(5 * a + t)
    let squeeze = lift * 0.018 + 0.043 * beat
    // Ease the outermost four units into the margin during a strong speech pulse.
    func inset(_ d: Double) -> Double {
      if abs(d) <= 45 { return 50 + d }
      let extent = 45 + 4 * tanh((abs(d) - 45) / 4)
      return 50 + (d < 0 ? -extent : extent)
    }
    return CGPoint(
      x: inset(cos(a) * r * (1 - squeeze)), y: inset(sin(a) * r * (1 + squeeze) - lift))
  }
  // A rounded stroke per eye can fold into an arc, a wink or a blink.
  func eye(_ side: Double) -> [CGPoint] {
    let cycle = t.truncatingRemainder(dividingBy: 4.9)
    let blink = energy == 0 ? 0 : max(0, 1 - abs(cycle - 3.75) / 0.105)
    var h = 13.0
    var w = 0.0
    var arc = 0.0
    var slope = 0.0
    var dy = 0.0
    switch mood {
    case .shy:
      h = 6
      dy = 4
    case .amazed:
      h = 18 + beat * 3
      dy = -5
    case .kitty:
      h = 9
      dy = -3
    case .sunny:
      h = 4
      dy = -4
    case .giggle:
      h = 0
      w = 11
      arc = -9
      dy = -3
    case .mellow:
      h = 0
      w = 13
      arc = 3
      slope = side * 3
    case .pixel:
      h = 10
      dy = -2
    case .star:
      h = 12
      dy = -2
    case .calm: break
    case .happy:
      h = 0
      w = 14
      arc = -14
      dy = 3
    case .curious:
      h = side > 0 ? 18 : 8
      dy = -3 * side
    case .focused:
      h = 0
      w = 12
      slope = -6 * side
    case .sleepy:
      h = 0
      w = 12
      arc = 7
      dy = 2
    case .playful:
      if side > 0 {
        h = 0
        w = 13
        arc = -11
        dy = 2
      }
    }
    let x = 50 + side * 13 + energy * 2.5 * tanh(2 * sin(t * 0.93))
    let y = 50 + dy - lift * 1.6 - beat * 2
    let spread = w + blink * (10 - w)
    let rise = (h + slope) * (1 - blink)
    return [
      CGPoint(x: x - spread / 2, y: y - rise / 2), CGPoint(x: x, y: y + arc * (1 - blink)),
      CGPoint(x: x + spread / 2, y: y + rise / 2),
    ]
  }
  var width: Double { mood == .calm || mood == .curious ? 9 : 7.2 }
}

struct Portrait: Codable, Equatable {
  var symbol: String?
  var mood: OrbMood?
  var tint: OrbTint?
  var orbMood: OrbMood {
    mood ?? (expression == "Joy" ? .happy : expression == "Focused" ? .focused : .calm)
  }
  var orbTint: OrbTint { tint ?? .silver }
  var photo: Data?
  var hair = "Waves"
  var expression = "Soft"
  var glasses = false
  var freckles = true
  var shade = 0.87
  var zoom = 1.0
  var x = 0.0
  var y = 0.0
}

struct AgentStyle: Codable, Equatable {
  var portrait: Portrait?
  var motion = "Natural"
  var model = ""
  var greeting = ""
  var memory = ""
  var examples = ""
  var temperature: Double?
  var context: Int?
  var maxTokens: Int?
  var toolIDs: [UUID] = []
}

extension Agent {
  var systemPrompt: String {
    [instructions, style?.memory ?? "", style?.examples ?? ""].filter { !$0.isEmpty }.joined(
      separator: "\n\n")
  }
  func overrides(_ service: Connection) -> Connection {
    guard let style else { return service }
    var result = service
    if !style.model.isEmpty && providerID == service.id { result.model = style.model }
    result.temperature = style.temperature ?? service.temperature
    result.contextMessages = style.context ?? service.contextMessages
    result.outputLimit = style.maxTokens ?? service.outputLimit
    return result
  }
}

struct PendingReply: Codable, Identifiable {
  var id: UUID
  let chat: UUID
  let prompt: UUID
  let provider: UUID
  let endpoint: String
  let model: String
  let author: Agent.Attribution
  let remote: String
  let date: Date
}

enum ComposerEditing {
  enum ReturnAction { case line, send, ignore }
  static func route(
    shift: Bool, command: Bool, other: Bool, focused: Bool, composing: Bool,
    returnSends: Bool
  ) -> ReturnAction {
    guard focused, !composing, !other else { return .ignore }
    if shift { return .line }
    return command || returnSends ? .send : .line
  }

  static func insertLine(_ value: inout String, at selection: Range<String.Index>?) -> String.Index
  {
    let range = selection ?? value.endIndex..<value.endIndex
    let offset = value.distance(from: value.startIndex, to: range.lowerBound)
    value.replaceSubrange(range, with: "\n")
    return value.index(value.startIndex, offsetBy: offset + 1, limitedBy: value.endIndex)
      ?? value.endIndex
  }
}

enum SidebarSwipe {
  static func accepts(
    start: CGFloat, width: CGFloat, delta: CGSize, predicted: CGFloat,
    opening: Bool, rtl: Bool
  ) -> Bool {
    let sign: CGFloat = opening != rtl ? 1 : -1
    let edge = sign > 0 ? start : width - start
    let travel = delta.width * sign
    // Leave the system's back gesture alone. Reject vertical scrolls and short jitter.
    guard width > 0, edge >= (opening ? 20 : 0), edge <= min(120, width * 0.32),
      travel > 32, travel > abs(delta.height) * 2
    else { return false }
    return travel > min(100, width * 0.22) || predicted * sign > width * 0.45
  }
}

enum OrbMotion: String, CaseIterable {
  case natural = "Natural"
  case float = "Float"
  case orbit = "Orbit"
  case bounce = "Bounce"
  case rock = "Rock"
  case nod = "Nod"
  case pulse = "Pulse"
  case glide = "Glide"
  case still = "Still"

  struct Pose: Equatable {
    var x = 0.0, y = 0.0, angle = 0.0, width = 1.0, height = 1.0
  }
  func pose(at t: Double) -> Pose {
    let wave = sin(2 * t)
    switch self {
    case .natural: return Pose(height: 1 + wave * 0.012)
    case .float: return Pose(y: 0.045 * wave, angle: 3 * cos(t))
    case .orbit: return Pose(x: cos(2 * t) * 0.05, y: wave * 0.05, angle: wave * 6)
    case .bounce:
      let jump = abs(sin(3 * t))
      let squash = pow(1 - jump, 3)
      return Pose(y: 0.045 - jump * 0.11, width: 0.96 + squash * 0.09, height: 1 - squash * 0.13)
    case .rock: return Pose(angle: 13 * wave)
    case .nod:
      let dip = pow(max(0, cos(2.5 * t)), 4)
      return Pose(y: 0.04 * dip, angle: 4 * dip, height: 1 - 0.1 * dip)
    case .pulse:
      let scale = 0.97 + 0.055 * sin(4 * t)
      return Pose(width: scale, height: scale)
    case .glide: return Pose(x: 0.055 * wave, y: 0.025 * sin(4 * t), angle: -7 * cos(2 * t))
    case .still: return Pose()
    }
  }
}
