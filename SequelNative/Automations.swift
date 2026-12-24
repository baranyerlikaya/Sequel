import SwiftUI
import UserNotifications

@MainActor @Observable final class ScheduleRunner {
  static let shared = ScheduleRunner()
  private(set) var running = Set<UUID>()
  func check(_ store: Workspace) async {
    for item in store.library.tasks where item.active && item.auto && item.due <= Date() {
      if Task.isCancelled { return }
      await run(item, store: store)
    }
  }
  func run(_ original: Schedule, store: Workspace) async {
    guard store.library.tasks.contains(original), running.insert(original.id).inserted else {
      return
    }
    defer { running.remove(original.id) }
    var item = original
    var run = JobRun()
    if item.active && item.due <= run.started {
      item.advance(now: run.started)
    } else {
      item.lastRun = run.started
    }
    item.result = "Running"
    item.history = Array(([run] + (item.history ?? [])).prefix(30))
    guard
      store.update({ lib in if let i = lib.tasks.firstIndex(of: original) { lib.tasks[i] = item } })
    else { return }
    AppSession.refresh(store.library.tasks)
    await Self.notify(item, requestPermission: false)
    do {
      try Task.checkCancellation()
      let chat = try await perform(item, store: store)
      store.save(chat)
      guard store.chats.contains(where: { $0.id == chat.id }) else { throw FeatureIssue.restricted }
      run.output = chat.id
      run.status = "Completed"
    } catch {
      run.status = Task.isCancelled ? "Interrupted" : "Failed · " + error.localizedDescription
    }
    let finalID = run.id
    run.finished = Date()
    store.update { lib in
      guard let i = lib.tasks.firstIndex(where: { $0.id == item.id }),
        let j = lib.tasks[i].history?.firstIndex(where: { $0.id == finalID })
      else { return }
      lib.tasks[i].history?[j] = run
      lib.tasks[i].result = run.status
    }
  }

  private func perform(_ item: Schedule, store: Workspace) async throws -> Chat {
    var chat = Chat(title: item.title, category: "Jobs")
    switch item.kind {
    case .report:
      let rows = store.library.usage.filter { $0.date >= Date().addingTimeInterval(-7 * 86400) }
      let groups = Dictionary(grouping: rows, by: { $0.model })
      var lines = [
        "Last seven days", "\(rows.count) requests · \(rows.reduce(0){$0+$1.tokens}) tokens",
      ]
      for name in groups.keys.sorted() {
        let batch = groups[name] ?? []
        lines.append("\(name) · \(batch.count) requests · \(batch.reduce(0){$0+$1.tokens}) tokens")
      }
      if rows.contains(where: { $0.estimated }) { lines.append("Includes estimated token counts.") }
      chat.messages = [Message(text: lines.joined(separator: "\n"), fromUser: false)]
    case .tool:
      guard let server = store.library.servers.first(where: { $0.id == item.serverID }),
        server.endpoint == item.endpoint
      else { throw FeatureIssue.unavailable }
      let client = MCPClient(server)
      let list = try await client.discover()
      guard let tool = list.first(where: { $0.id == item.tool }) else {
        throw FeatureIssue.unavailable
      }
      try Task.checkCancellation()
      let output = try await client.call(tool, arguments: item.prompt, rejectFailure: true)
      chat.messages = [
        Message(text: server.name + " · " + tool.id, fromUser: true),
        Message(text: output, fromUser: false),
      ]
    case .agent, .model, .digest:
      var prompt = item.prompt
      var agent: Agent?
      if item.kind == .agent {
        guard let profile = store.agents.first(where: { $0.id == item.agentID }),
          profile.providerID == nil || profile.providerID == item.service
        else { throw FeatureIssue.unavailable }
        agent = profile
      }
      var service = store.providers.services.first { $0.id == item.service }
      guard service?.id == item.service, service?.endpoint == item.endpoint else {
        throw FeatureIssue.unavailable
      }
      if let model = item.model { service?.model = model }
      if let agent, let original = service {
        service = agent.overrides(original)
        service?.model = item.model ?? original.model
      }
      if item.kind == .digest {
        guard
          let project = store.library.collections.first(where: {
            $0.id == item.projectID && $0.project
          })
        else { throw FeatureIssue.unavailable }
        let source = store.chats.filter { $0.projectID == project.id && $0.category != "Jobs" }
          .prefix(12)
        let context = source.map { $0.title + "\n" + String($0.transcript.suffix(2400)) }.joined(
          separator: "\n\n")
        prompt +=
          "\n\nProject: " + project.name + "\n" + project.brief + "\n\nReference material:\n"
          + context
        chat.projectID = project.id
      }
      let input = Chat(messages: [Message(text: prompt, fromUser: true)])
      let approved = Set(item.approvedBackups ?? [])
      let backups = (agent?.resolvedBackups(in: store.providers, excluding: service) ?? []).filter {
        approved.contains(AgentBackup($0, model: $0.model))
      }
      let answer = try await store.routed(
        input.request(for: agent), using: service, backups: backups, agent: agent, purpose: "Job"
      ) { _ in }
      chat.messages = [
        Message(text: item.prompt, fromUser: true),
        Message(
          text: answer.text, fromUser: false, agent: agent?.attribution, backupUsed: answer.backup),
      ]
    }
    return chat
  }

  @discardableResult static func notify(_ item: Schedule, requestPermission: Bool) async -> Bool {
    let center = UNUserNotificationCenter.current()
    let id = item.id.uuidString
    center.removePendingNotificationRequests(withIdentifiers: [id])
    guard item.active, item.due > Date() else { return true }
    do {
      if requestPermission {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
      }
      let message = UNMutableNotificationContent()
      message.title = "Sequel"
      message.body =
        item.auto
        ? "A job is due. Open Sequel to check its progress." : "A job is ready for review."
      let trigger = UNCalendarNotificationTrigger(
        dateMatching: Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: item.due), repeats: false)
      try await center.add(
        UNNotificationRequest(identifier: id, content: message, trigger: trigger))
      return true
    } catch { return false }
  }
}

struct SchedulePage: View {
  let store: Workspace
  @State private var editor: Schedule?
  @State private var pending: Schedule?
  @State private var warning = false
  @State private var inspect: Chat?
  @State private var runner = ScheduleRunner.shared
  var body: some View {
    List {
      Section {
        Button("New job", systemImage: "plus") { editor = Schedule(auto: true, action: .agent) }
        ForEach(store.library.tasks.sorted { $0.due < $1.due }) { item in
          DisclosureGroup {
            controls(item)
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Text(item.title).font(.headline)
              Text(item.kind.rawValue + " · " + item.cadence.rawValue).font(.subheadline)
              Text(
                item.active
                  ? item.due.formatted()
                  : item.lastRun != nil && item.cadence == .once ? "Finished" : "Paused"
              ).font(.caption).foregroundStyle(.secondary)
              if let result = item.result { Text(result).font(.caption) }
            }.padding(.vertical, 6)
          }.swipeActions {
            Button("Delete", role: .destructive) {
              if store.update({ $0.tasks.removeAll { $0.id == item.id } }) {
                UNUserNotificationCenter.current().removePendingNotificationRequests(
                  withIdentifiers: [item.id.uuidString])
                AppSession.refresh(store.library.tasks)
              }
            }.disabled(runner.running.contains(item.id))
          }
        }
      } footer: {
        Text(
          "Automatic jobs request background time from iOS. Timing depends on device availability. App lock requires Sequel to be open and unlocked. Missed runs catch up once. Find results in Library → Jobs."
        )
      }
    }.navigationTitle("Scheduled jobs")
      .sequelSheet(item: $editor) { item in
        JobEditor(store: store, item: item) { saved in
          AppSession.refresh(store.library.tasks)
          Task { warning = !(await ScheduleRunner.notify(saved, requestPermission: true)) }
        }
      }
      .sequelSheet(item: $inspect) { chat in
        NavigationStack {
          ScrollView { Text(chat.transcript).textSelection(.enabled).padding() }.navigationTitle(
            chat.title
          ).toolbar { Button("Done") { inspect = nil } }
        }
      }
      .alert("Notifications unavailable", isPresented: $warning) {
        Button("OK") {}
      } message: {
        Text("Saved. Enable notifications in iOS Settings to receive reminders.")
      }
      .confirmationDialog(
        "Run this job now?",
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        titleVisibility: .visible, presenting: pending
      ) { item in
        Button("Run now") { Task { await runner.run(item, store: store) } }
      } message: { item in
        let extra = (item.approvedBackups ?? []).map {
          "\nBackup · " + $0.endpoint + " · " + $0.model
        }.joined()
        Text(
          item.kind.rawValue + " · " + (item.endpoint ?? "On device") + extra + "\n" + item.prompt)
      }
  }
  @ViewBuilder func controls(_ item: Schedule) -> some View {
    if let model = item.model { Text(model).font(.subheadline) }
    Text(item.auto ? "Automatic" : "Review before running").foregroundStyle(.secondary)
    if !item.prompt.isEmpty { Text(item.prompt).lineLimit(4) }
    HStack {
      Button("Run") { pending = item }
      if !(item.cadence == .once && item.lastRun != nil && !item.active) {
        Button(item.active ? "Pause" : "Resume") {
          var next = item
          next.active.toggle()
          if store.update({ lib in if let i = lib.tasks.firstIndex(of: item) { lib.tasks[i] = next }
          }) {
            AppSession.refresh(store.library.tasks)
            Task { await ScheduleRunner.notify(next, requestPermission: false) }
          }
        }
      }
      Button("Edit") { editor = item }
    }.buttonStyle(MetalPress(compact: true)).disabled(runner.running.contains(item.id))
    if let history = item.history {
      Text("Run history").font(.headline)
      ForEach(history) { run in
        VStack(alignment: .leading, spacing: 3) {
          Text(run.started.formatted()).font(.caption).foregroundStyle(.secondary)
          if let chat = store.chats.first(where: { $0.id == run.output }) {
            Button("View result", systemImage: "doc.text") { inspect = chat }.buttonStyle(
              .borderless)
          } else {
            Text(
              run.finished == nil && !runner.running.contains(item.id) ? "Interrupted" : run.status)
          }
        }
      }
    }
  }
}

struct JobEditor: View {
  let store: Workspace
  @State var item: Schedule
  let saved: (Schedule) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var confirmation = false
  @State private var tools: [Tool] = []
  @State private var loading = false
  @State private var issue = ""
  private var agent: Agent? {
    item.kind == .agent ? store.agents.first { $0.id == item.agentID } : nil
  }
  private var server: MCPServer? { store.library.servers.first { $0.id == item.serverID } }
  private var service: Connection? {
    let id = agent?.providerID ?? item.service
    guard let selected = store.providers.services.first(where: { $0.id == id }) else { return nil }
    return agent?.overrides(selected) ?? selected
  }
  private var ready: Bool {
    guard !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, item.due > Date()
    else { return false }
    if item.kind == .report { return true }
    if item.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
    if item.kind == .tool {
      return server != nil && tools.contains { $0.id == item.tool }
        && (try? JSONSerialization.jsonObject(with: Data(item.prompt.utf8))) is JSONObject
    }
    if item.kind == .agent && agent == nil { return false }
    if item.kind == .digest
      && !store.library.collections.contains(where: { $0.project && $0.id == item.projectID })
    {
      return false
    }
    return (agent?.providerID ?? item.service) == service?.id
  }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Job name", text: $item.title)
          Picker("Action", selection: Binding(get: { item.kind }, set: { item.action = $0 })) {
            ForEach(JobAction.allCases, id: \.self) { Text($0.rawValue) }
          }
        }
        if item.kind.usesAI {
          intelligence
        } else if item.kind == .tool {
          toolSettings
        } else {
          Text(
            "Count requests and tokens by model for the past seven days. Runs entirely on this device."
          )
        }
        Section("Timing") {
          DatePicker("Next run", selection: $item.due)
          Picker("Repeat", selection: $item.cadence) {
            ForEach(Schedule.Cadence.allCases, id: \.self) { Text($0.rawValue) }
          }
          if item.cadence == .weekdays
            && [1, 7].contains(Calendar.current.component(.weekday, from: item.due))
          {
            Text("Choose Monday through Friday for the first run.").font(.footnote)
          }
          Toggle("Run automatically", isOn: $item.auto)
        }
        if !issue.isEmpty { Text(issue) }
      }.navigationTitle("Job").navigationBarTitleDisplayMode(.inline)
        .onAppear {
          if !store.library.tasks.contains(where: { $0.id == item.id }) {
            item.service = store.providers.selected
            if store.agents.isEmpty && item.kind == .agent { item.action = .report }
          }
          if item.due <= Date() { item.due = Date().addingTimeInterval(3600) }
        }
        .onChange(of: item.kind) { old, new in
          if new == .tool {
            item.prompt = "{}"
            item.auto = false
          }
          if old == .tool { item.prompt = "" }
          if new == .digest && item.prompt.isEmpty {
            item.prompt = "Summarize progress and open decisions."
          }
          issue = ""
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { confirmation = true }.disabled(
              !ready
                || (item.cadence == .weekdays
                  && [1, 7].contains(Calendar.current.component(.weekday, from: item.due)))
            )
          }
        }
        .confirmationDialog("Save this job?", isPresented: $confirmation, titleVisibility: .visible)
      {
        Button(item.auto ? "Allow automatic runs" : "Save for review") { save() }
      } message: {
        Text(disclosure)
      }
    }
  }
  private var backupChoices: [AgentBackup] {
    (agent?.resolvedBackups(in: store.providers, excluding: service) ?? []).map {
      AgentBackup($0, model: $0.model)
    }
  }
  var disclosure: String {
    let prefix =
      item.cadence.rawValue + " · "
      + (item.auto ? "Runs without asking again. " : "You approve each run. ")
    if item.kind == .report { return prefix + "Local report only." }
    if item.kind == .tool {
      return prefix + "Calls " + (item.tool ?? "") + " on " + (server?.endpoint ?? "")
        + " with the JSON shown. This can change external data."
    }
    let source =
      item.kind == .digest ? "Includes the project description and recent chat excerpts. " : ""
    let extra = backupChoices.map { "\nBackup · " + $0.endpoint + " · " + $0.model }.joined()
    return prefix + source + (service?.endpoint ?? "On device") + " · "
      + (service?.model ?? "Apple Intelligence") + ". Paid usage may apply." + extra
  }
  @ViewBuilder var intelligence: some View {
    Section {
      if item.kind == .agent {
        Picker("Agent", selection: $item.agentID) {
          Text("Choose").tag(nil as UUID?)
          ForEach(store.agents) { Text($0.name).tag(Optional($0.id)) }
        }
        if store.agents.isEmpty { Text("Create an agent first in Agents.") }
      }
      if item.kind == .digest {
        Picker("Project", selection: $item.projectID) {
          Text("Choose").tag(nil as UUID?)
          ForEach(store.library.collections.filter { $0.project }) {
            Text($0.name).tag(Optional($0.id))
          }
        }
        Text(
          "Includes the project brief and up to 12 recent conversations, each limited to the last 2,400 characters."
        ).font(.footnote)
      }
      if agent?.providerID == nil {
        Picker("Provider", selection: $item.service) {
          Text("On device").tag(nil as UUID?)
          ForEach(store.providers.services) { Text($0.label).tag(Optional($0.id)) }
        }
      }
      LabeledContent("Model", value: service?.model ?? "On device")
      TextField("Instructions", text: $item.prompt, axis: .vertical).lineLimit(3...8)
    }
  }
  @ViewBuilder var toolSettings: some View {
    Section {
      Picker("Server", selection: $item.serverID) {
        Text("Choose").tag(nil as UUID?)
        ForEach(store.library.servers) { Text($0.name).tag(Optional($0.id)) }
      }.onChange(of: item.serverID) { _, _ in
        item.tool = nil
        item.prompt = "{}"
        tools = []
      }
      if let server {
        Button(loading ? "Loading…" : "Find tools") {
          Task {
            loading = true
            issue = ""
            defer { loading = false }
            do {
              let result = try await MCPClient(server).discover()
              if item.serverID == server.id { tools = result }
            } catch { issue = error.localizedDescription }
          }
        }.disabled(loading)
        if !tools.isEmpty {
          Picker("Tool", selection: $item.tool) {
            Text("Choose").tag(nil as String?)
            ForEach(tools) { Text($0.id).tag(Optional($0.id)) }
          }
          if let tool = tools.first(where: { $0.id == item.tool }) {
            DisclosureGroup("Input schema") { Text(tool.schema).font(.caption.monospaced()) }
            TextField("JSON arguments", text: $item.prompt, axis: .vertical).lineLimit(3...8)
              .textInputAutocapitalization(.never).autocorrectionDisabled()
          }
        }
      } else {
        Text("Add a server under Settings → MCP servers.")
      }
    }
  }
  func save() {
    let destination = service
    if item.kind == .tool {
      item.endpoint = server?.endpoint
    } else {
      item.endpoint = item.kind.usesAI ? destination?.endpoint : nil
    }
    item.service = item.kind.usesAI ? destination?.id : nil
    item.model = item.kind.usesAI ? destination?.model : nil
    item.approvedBackups = item.kind == .agent ? backupChoices : nil
    if item.kind != .agent { item.agentID = nil }
    if item.kind != .digest { item.projectID = nil }
    if item.kind != .tool {
      item.serverID = nil
      item.tool = nil
    }
    if item.kind == .report { item.prompt = "" }
    item.active = true
    item.result = nil
    item.lastRun = nil
    if store.update({ lib in
      lib.tasks.removeAll { $0.id == item.id }
      lib.tasks.append(item)
    }) {
      saved(item)
      dismiss()
    }
  }
}
