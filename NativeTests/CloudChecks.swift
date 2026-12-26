#if os(Linux)
  import Foundation

  @MainActor enum CloudChecks {
    static func run(in folder: URL) throws {
      let id = UUID().uuidString
      let a = UserDefaults(suiteName: id + "a")!
      let b = UserDefaults(suiteName: id + "b")!
      defer {
        a.removePersistentDomain(forName: id + "a")
        b.removePersistentDomain(forName: id + "b")
      }
      let left = Workspace(
        archive: Archive(folder: folder.appendingPathComponent("left")), defaults: a)
      let archive = Archive(folder: folder.appendingPathComponent("right"))
      let right = Workspace(archive: archive, defaults: b)
      let project = CollectionItem(name: "Math", project: true)
      let group = CollectionItem(name: "Calculus")
      let server = MCPServer(name: "Notes", endpoint: "https://example.test/mcp")
      let service = Connection(endpoint: "https://example.test/api", model: "math")
      let account = Connection(
        endpoint: Subscription.codex.endpoint, model: "test", subscription: .codex)
      try left.configure(service, key: "test-api-key")
      try left.configure(account, key: "local-session")
      try Keychain.save("test-mcp-token", for: server.account)
      let agent = try left.saveAgent(
        Agent(
          name: "Tutor", instructions: "Teach", providerID: service.id,
          style: AgentStyle(portrait: Portrait(mood: .kitty))))
      let chat = Chat(
        title: "Limits",
        messages: [Message(text: "question", fromUser: true, photo: Data([1, 2]))],
        folderID: group.id, projectID: project.id)
      let channel = Chat(title: "School", members: [agent.id])
      left.save(chat)
      left.save(channel)
      left.open(chat)
      left.setHistoryAccess(true)
      left.open(temporary: true)
      left.draft = "never export"
      left.chooseDefault(agent.id)
      a.set(true, forKey: "lockApp")
      a.set(false, forKey: "returnSends")
      a.set(1.15, forKey: "chatScale")
      let note = GraphNote(title: "Limit", text: "proof")
      try GraphDocument(
        notes: [note], links: [GraphEdge("a", "b")], positions: ["a": CGPoint(x: 1, y: 3)]
      ).save(to: left.graphFile)
      try left.change {
        $0.collections = [project, group]
        $0.servers = [server]
        $0.tasks = [Schedule(title: "Quiz", auto: true)]
        $0.snippets = [note]
        $0.usage = [UsageEntry(provider: "p", name: "name", model: "m", input: 3)]
        $0.limits = ["all": Limits(requests: 20)]
        $0.diagnostics = [DiagnosticEntry(provider: service.id, api: "a", message: "offline")]
      }
      let original = try left.exportWorkspace()
      let encoded = try JSONEncoder().encode(original)
      let encoder = PropertyListEncoder()
      encoder.outputFormat = .binary
      let decoded = try PropertyListDecoder().decode(
        CloudWorkspace.self, from: encoder.encode(original))
      precondition(decoded == original && original.chats.count == 2)
      precondition(!String(decoding: encoded, as: UTF8.self).contains("local-session"))
      precondition(!String(decoding: encoded, as: UTF8.self).contains("never export"))
      Keychain.keys[service.account] = nil
      Keychain.keys[server.account] = nil
      Keychain.keys[account.account] = nil
      let existing = Chat(title: "Personal", messages: [Message(text: "hello", fromUser: true)])
      right.save(existing)
      let local = try right.exportWorkspace()
      let combined = try local.merged(with: decoded, since: CloudWorkspace())
      try right.importWorkspace(combined, replacing: local)
      precondition(right.chats.count == 3 && right.agents == [agent] && right.defaultAgent == agent)
      precondition(!right.library.tasks[0].auto && right.library.historyGrants == nil)
      precondition(!b.bool(forKey: "lockApp") && b.double(forKey: "chatScale") == 1.15)
      precondition(
        Keychain.keys[service.account] == "test-api-key"
          && Keychain.keys[server.account] == "test-mcp-token")
      let afterRestart = try Workspace(archive: archive, defaults: b).exportWorkspace()
      precondition(afterRestart == combined)
      var remote = combined
      var mine = combined
      let i = combined.chats.firstIndex { $0.id == chat.id }!
      remote.chats[i].append(Message(text: "A", fromUser: false))
      mine.chats[i].pinned = true
      let pinned = try mine.merged(with: remote, since: combined)
      precondition(
        pinned.chats.count == 3 && pinned.chats.first?.pinned == true
          && pinned.chats.first?.messages.last?.text == "A")
      mine.chats[i].append(Message(text: "B", fromUser: false))
      let branches = try mine.merged(with: remote, since: combined)
      precondition(
        branches.chats.count == 4 && branches.chats.contains { $0.title.contains("conflict") })
      remote.chats.removeAll { $0.id == chat.id }
      let deleted = try combined.merged(with: remote, since: combined)
      right.open(chat)
      right.draft = "in progress"
      do {
        try right.importWorkspace(deleted, replacing: combined)
        preconditionFailure()
      } catch CloudIssue.draft {}
      right.draft = ""
      try right.importWorkspace(deleted, replacing: combined)
      let saved = try archive.read()
      precondition(saved.count == 2 && !saved.contains(chat))
      var invalid = remote
      invalid.secrets["archive.aes.v2"] = "unexpected"
      do {
        try invalid.validate()
        preconditionFailure()
      } catch CloudIssue.invalid {}
      invalid = remote
      invalid.agents.append(agent)
      do {
        try invalid.validate()
        preconditionFailure()
      } catch CloudIssue.invalid {}
    }
  }
#endif
