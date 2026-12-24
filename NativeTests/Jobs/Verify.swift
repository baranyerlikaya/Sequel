import Foundation

enum AppSession {
  static func refresh(_ items: [Schedule]) {}
}
struct Tool { var id: String }
struct MCPClient {
  let server: MCPServer
  init(_ server: MCPServer) { self.server = server }
  func discover() async throws -> [Tool] { [Tool(id: "inspect")] }
  func call(_ tool: Tool, arguments: String, rejectFailure: Bool) async throws -> String {
    precondition(arguments == "{}" && rejectFailure)
    return "Local test output"
  }
}
@main enum Verify {
  @MainActor static func main() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let archive = Archive(folder: dir)
    let store = Workspace(archive: archive)
    let runner = ScheduleRunner.shared
    let overdue = Date().addingTimeInterval(-7200)
    let profile = try store.saveAgent(Agent(name: "Test", instructions: "Review"))
    let project = CollectionItem(name: "Research", project: true)
    let server = MCPServer(name: "Test", endpoint: "https://example.test/mcp")
    let review = Schedule(
      title: "Manual", prompt: "Check", due: overdue, auto: false, action: .model)
    let paused = Schedule(title: "Paused", due: overdue, active: false, auto: true, action: .report)
    let report = Schedule(
      title: "Totals", due: overdue, cadence: .hourly, auto: true, action: .report)
    let tool = Schedule(
      title: "Check", prompt: "{}", due: overdue, auto: true, endpoint: server.endpoint,
      action: .tool, serverID: server.id, tool: "inspect")
    let digest = Schedule(
      title: "Report", prompt: "Summarize", due: overdue, auto: true, action: .digest,
      projectID: project.id)
    let agent = Schedule(
      title: "Review", prompt: "Review", due: overdue, auto: true, action: .agent,
      agentID: profile.id)
    let missing = Schedule(
      title: "Missing", prompt: "No call", due: overdue, auto: true, service: UUID(), action: .model
    )
    try store.change {
      $0.collections = [project]
      $0.servers = [server]
      $0.tasks = [review, paused, report, tool, digest, agent, missing]
    }
    await runner.check(store)
    await runner.check(store)
    precondition(store.chats.count == 4 && store.library.usage.count == 2)
    let tasks = store.library.tasks
    precondition(tasks[0].lastRun == nil && tasks[1].lastRun == nil)
    precondition(tasks[2].due > Date() && tasks[2].history?.count == 1)
    precondition(tasks[6].result?.hasPrefix("Failed") == true)
    precondition(store.chats.contains { $0.messages.last?.agent?.id == profile.id })
    precondition(store.chats.contains { $0.projectID == project.id })
    precondition(store.chats.contains { $0.messages.last?.text == "Local test output" })
    await runner.run(review, store: store)
    await runner.run(review, store: store)
    let reloaded = Workspace(archive: archive)
    precondition(reloaded.chats.count == 5 && reloaded.library.tasks[0].history?.count == 1)
    let primary = Connection(endpoint: "https://primary.test", model: "p")
    let alternate = Connection(endpoint: "https://alternate.test", model: "a")
    try store.configure(primary, key: "test")
    try store.configure(alternate, key: "test", activate: false)
    let backup = AgentBackup(alternate, model: "a")
    let routed = try store.saveAgent(
      Agent(name: "Routing", instructions: "Help", providerID: primary.id, backups: [backup]))
    let pinned = Schedule(
      title: "With backup", prompt: "Review", service: primary.id, endpoint: primary.endpoint,
      model: "p", approvedBackups: [backup], action: .agent, agentID: routed.id)
    let legacy = Schedule(
      title: "No approval", prompt: "Review", service: primary.id, endpoint: primary.endpoint,
      model: "p", action: .agent, agentID: routed.id)
    try store.change { $0.tasks += [legacy, pinned] }
    Reply.models = []
    Reply.fail = ["p": ChatFailure.response(503)]
    await runner.run(legacy, store: store)
    precondition(
      Reply.models == ["p"]
        && store.library.tasks.first { $0.id == legacy.id }?.result?.hasPrefix("Failed") == true)
    await runner.run(pinned, store: store)
    precondition(Reply.models == ["p", "p", "a"])
    precondition(
      store.chats.contains { $0.title == "With backup" && $0.messages.last?.backupUsed != nil })
    print("Job checks passed")
  }
}
