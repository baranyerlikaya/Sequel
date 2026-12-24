import Foundation

enum UpdateChecks {
  static func graph(folder: URL) throws {
    let a = Agent(name: "My agent", instructions: "Never index #private")
    let c = Chat(title: "Editorial", members: [a.id])
    var thread = Chat(title: "Pitch")
    thread.messages = [
      Message(text: "Read [[Editorial]] and #Launch", fromUser: true),
      Message(text: "#ignored [[Secret]]", fromUser: false),
    ]
    var doc = GraphDocument()
    let note = GraphNote(title: "Outline", text: "[[pitch|draft]] #launch")
    doc.notes = [note]
    let manual = GraphEdge(note.id.uuidString, c.id.uuidString)
    doc.links.insert(manual)
    doc.links.insert(GraphEdge("missing", "other"))
    doc.positions[note.id.uuidString] = CGPoint(x: 220, y: -110)
    let file = folder.appendingPathComponent("graph.data")
    try doc.save(to: file)
    let stored = try GraphDocument.read(at: file)
    func make(_ tags: Bool, _ document: GraphDocument) -> KnowledgeGraph {
      KnowledgeGraph(chats: [c, thread], agents: [a], document: document, includeTags: tags)
    }
    let g = make(true, stored)
    precondition(g.nodes.count == 5 && g.edges.count == 6)
    precondition(g.neighbors["#launch"] == [note.id.uuidString, thread.id.uuidString])
    precondition(
      g.neighbors[c.id.uuidString] == [a.id.uuidString, thread.id.uuidString, note.id.uuidString])
    precondition(g.positions[note.id.uuidString] == CGPoint(x: 220, y: -110))
    precondition(g.edges.contains(manual) && !g.automatic.contains(manual))
    precondition(g.positions.values.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    precondition(!g.nodes.contains { $0.title == "#private" || $0.title == "#ignored" })
    precondition(make(false, doc).edges.count == 4)
    doc.remove(note.id.uuidString)
    let g2 = make(true, doc)
    precondition(
      g2.nodes.count == 4 && g2.edges.count == 3 && g2.positions[note.id.uuidString] == nil)
    precondition(make(true, doc).positions == g2.positions)
    let many = (1...350).map { Chat(title: "Topic \($0) #common") }
    let cluster = KnowledgeGraph(
      chats: many, agents: [], document: GraphDocument(), includeTags: true)
    precondition(cluster.positions.count == 351 && cluster.edges.count == 350)
  }

  static func protocols() throws {
    typealias Object = [String: Any]
    func requestBody(_ api: ProviderAPI, _ model: String, _ effort: ThinkingEffort) throws -> Object
    {
      var service = Connection(endpoint: "https://provider.test/v1", model: model, api: api)
      service.requestedEffort = effort
      return try JSONSerialization.jsonObject(
        with: service.body(for: [Message(text: "Test", fromUser: true)])) as! Object
    }
    let responses = try requestBody(.responses, "gpt-5", .high)
    let options = responses["reasoning"] as! [String: String]
    precondition(options["summary"] == "auto" && options["effort"] == "high")
    let chat = try requestBody(.chat, "o3", .low)
    precondition(chat["reasoning_effort"] as? String == "low")
    let gemini = try requestBody(.gemini, "gemini-2.5-pro", .medium)
    let generation = gemini["generationConfig"] as! Object
    let thought = generation["thinkingConfig"] as! Object
    precondition(
      thought["thinkingBudget"] as? Int == 4096 && thought["includeThoughts"] as? Bool == true)
    let claude = try requestBody(.claude, "claude-sonnet-4-6", .medium)
    precondition((claude["output_config"] as? Object)?["effort"] as? String == "medium")
    let standard = try requestBody(.chat, "regular", .auto)
    precondition(standard["reasoning_effort"] == nil)
    var report = TokenReport()
    let summary = #"data: {"type":"response.reasoning_summary_text.delta","delta":"Summary"}"#
    precondition(report.acceptSummary(summary, api: .responses))
    let token = try Connection.token(summary, api: .responses)
    precondition(token == "")
    precondition(
      !report.acceptSummary(
        #"data: {"type":"response.reasoning_text.delta","delta":"ignore"}"#, api: .responses))
    precondition(
      report.acceptSummary(
        #"data: {"candidates":[{"content":{"parts":[{"thought":true,"text":" only"},{"text":"answer"}]}}]}"#,
        api: .gemini))
    report.accept(
      #"data: {"response":{"usage":{"input_tokens":300,"output_tokens":120,"output_tokens_details":{"reasoning_tokens":40}}}}"#
    )
    precondition(
      report.summary == "Summary only" && report.input == 300 && report.reasoningTokens == 40)
    let image = Message(text: "Read this", fromUser: true, photo: Data([1, 2]))
    let agent = Agent(name: "Test", instructions: "Help")
    for api in ProviderAPI.allCases {
      var s = Connection(endpoint: "https://provider.test/v1", model: "m", api: api)
      s.temperature = 0.5
      s.outputLimit = 512
      s.instructions = "Be precise"
      let list = try s.request(key: "dummy", list: true)
      precondition(list.url?.path == "/v1/models" && list.httpMethod == "GET")
      let r = try s.request(key: "dummy")
      precondition(r.httpMethod == "POST" && r.url?.absoluteString.contains("dummy") == false)
      let data = try s.body(for: [image], agent: agent)
      let obj = try JSONSerialization.jsonObject(with: data) as! Object
      let raw = String(decoding: data, as: UTF8.self)
      precondition(
        raw.contains("Be precise") && raw.contains("Help") && raw.contains("AQI=")
          && raw.contains("512"))
      let line: String
      switch api {
      case .claude:
        precondition(
          r.url?.path == "/v1/messages" && r.value(forHTTPHeaderField: "x-api-key") == "dummy")
        precondition(obj["system"] as? String == "Be precise\n\nHelp")
        line = #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#
      case .gemini:
        precondition(
          r.url?.path == "/v1/models/m:streamGenerateContent" && r.url?.query == "alt=sse")
        precondition(
          r.value(forHTTPHeaderField: "x-goog-api-key") == "dummy" && obj["contents"] != nil)
        line =
          #"data: {"candidates":[{"content":{"parts":[{"thought":true,"text":"skip"},{"text":"Hi"}]}}]}"#
      case .responses:
        precondition(
          r.url?.path == "/v1/responses" && obj["store"] as? Bool == false && obj["input"] != nil)
        line = #"data: {"type":"response.output_text.delta","delta":"Hi"}"#
      case .chat:
        precondition(
          r.value(forHTTPHeaderField: "Authorization") == "Bearer dummy" && obj["messages"] != nil)
        line = #"data: {"choices":[{"delta":{"content":"Hi"}}]}"#
      }
      let text = try Connection.token(line, api: api)
      precondition(text == "Hi")
      let models =
        api == .gemini
        ? #"{"models":[{"name":"models/a","supportedGenerationMethods":["generateContent"]},{"name":"models/b","supportedGenerationMethods":["embedContent"]}]}"#
        : #"{"data":[{"id":"a"},{"id":"a"}]}"#
      let ids = try s.modelList(Data(models.utf8))
      precondition(ids == ["a"])
      do {
        _ = try Connection.token(#"data: {"error":{"message":"bad"}}"#, api: api)
        preconditionFailure()
      } catch Connection.Failure.stream {}
    }
  }

  #if os(Linux)
    @MainActor static func routing(folder: URL) async throws {
      let suite = UUID().uuidString
      let prefs = UserDefaults(suiteName: suite)!
      defer { prefs.removePersistentDomain(forName: suite) }
      let archive = Archive(folder: folder.appendingPathComponent("routing"))
      let store = Workspace(archive: archive, defaults: prefs)
      let general = Connection(endpoint: "https://general.test/v1", model: "a")
      let dedicated = Connection(endpoint: "https://special.test/v1", model: "b")
      try store.configure(general, key: "a")
      try store.configure(dedicated, key: "b", activate: false)
      let first = try store.saveAgent(Agent(name: "First", instructions: "Plan"))
      let second = try store.saveAgent(
        Agent(name: "Second", instructions: "Review", providerID: dedicated.id))
      store.configureChannel("Delivery", members: [first.id, second.id], creating: true)
      Reply.destinations = []
      store.draft = "Plan"
      store.send()
      while store.busy { await Task.yield() }
      precondition(Reply.destinations == [nil])
      store.draft = "Check"
      store.configureChannel("Delivery", members: [second.id, first.id], creating: false)
      precondition(!store.needsDevice)
      store.send()
      while store.busy { await Task.yield() }
      precondition(Reply.destinations == [nil, dedicated.id])
      // Fixed model, then a same-provider model, then a different provider's default.
      var routed = second
      routed.style = AgentStyle(model: "fixed", temperature: 0.25)
      routed.backups = [AgentBackup(dedicated, model: "b"), AgentBackup(general, model: "")]
      let saved = try store.saveAgent(routed)
      let reloaded = Workspace(archive: archive, defaults: prefs)
      precondition(reloaded.agents.contains(saved))
      let resolved = saved.resolvedBackups(
        in: store.providers, excluding: saved.overrides(dedicated))
      precondition(
        resolved.map(\.model) == ["b", "a"] && resolved.allSatisfy { $0.temperature == 0.25 })
      var changed = general
      changed.endpoint = "https://other.test/v1"
      let remapped = ProviderLibrary(services: [dedicated, changed])
      precondition(saved.resolvedBackups(in: remapped, excluding: nil).count == 1)
      var duplicates = saved
      duplicates.backups = [
        AgentBackup(dedicated, model: "fixed"), AgentBackup(general, model: "a"),
        AgentBackup(general, model: ""),
      ]
      precondition(
        duplicates.resolvedBackups(in: store.providers, excluding: saved.overrides(dedicated)).count
          == 1)
      Reply.models = []
      Reply.fail = ["fixed": ChatFailure.response(429), "b": URLError(.timedOut)]
      store.start(saved)
      store.draft = "Fail over"
      store.send()
      while store.busy { await Task.yield() }
      precondition(Reply.models == ["fixed", "b", "a"])
      precondition(
        store.current.messages.count == 2
          && store.current.messages.last?.backupUsed == general.label + " · a")
      precondition(store.library.usage.suffix(3).map(\.state) == ["Failed", "Failed", "Finished"])
      precondition(!store.connected)
      Reply.models = []
      Reply.partials = ["fixed"]
      store.draft = "Partial"
      store.send()
      while store.busy { await Task.yield() }
      precondition(Reply.models == ["fixed"] && store.current.messages.count == 3)
      Reply.partials = []
      for error: Error in [CancellationError(), ChatFailure.response(400), FeatureIssue.restricted]
      {
        Reply.models = []
        Reply.fail = ["fixed": error]
        do {
          _ = try await store.routed(
            Chat(), using: saved.overrides(dedicated), backups: resolved, agent: saved
          ) { _ in }
          fatalError("Unexpected success")
        } catch { precondition(Reply.models == ["fixed"]) }
      }
      Reply.fail = [:]
      Reply.models = []
      store.start(saved)
      store.draft = "Primary restored"
      store.send()
      while store.busy { await Task.yield() }
      precondition(Reply.models == ["fixed"] && store.current.messages.last?.backupUsed == nil)
      var following = first
      following.backups = [AgentBackup(general, model: "")]
      let follower = try store.saveAgent(following)
      store.start(follower)
      precondition(store.needsDevice && !store.requiresAvailableDevice)
      Reply.models = []
      Reply.fail = ["device": ChatFailure.unavailable]
      store.draft = "No device model"
      store.send()
      while store.busy { await Task.yield() }
      precondition(
        Reply.models == ["device", "a"] && store.current.messages.last?.backupUsed != nil)
      Reply.fail = [:]
      store.start(saved)
      let attempts = Reply.destinations.count
      try store.remove(dedicated)
      store.draft = "Private"
      store.send()
      precondition(!store.busy && store.error != nil && Reply.destinations.count == attempts)
      let old = try JSONDecoder().decode(
        Agent.self,
        from: Data(
          #"{"id":"CB9B6A9E-5089-41BB-84F0-0E68D2D46BB7","name":"Original","instructions":"Answer"}"#
            .utf8))
      precondition(old.providerID == nil)
    }

    @MainActor static func migration(archive: Archive) throws {
      let suite = UUID().uuidString
      let prefs = UserDefaults(suiteName: suite)!
      defer { prefs.removePersistentDomain(forName: suite) }
      let endpoint = "https://old.test/v1"
      prefs.set(
        try JSONSerialization.data(withJSONObject: ["endpoint": endpoint, "model": "old"]),
        forKey: "connection")
      prefs.set(true, forKey: "connected")
      try Keychain.save("legacy-secret", for: endpoint)
      let store = Workspace(archive: archive, defaults: prefs)
      precondition(
        store.connected && store.providers.services.count == 1
          && store.defaultAgent?.style?.model == "old")
      let first = store.providers.services[0]
      precondition(Keychain.keys[first.account] == "legacy-secret" && Keychain.keys[endpoint] == "")
      let next = Connection(
        name: "Second", endpoint: endpoint, model: "two", models: ["two", "three"])
      try store.configure(next, key: "extra-secret")
      precondition(
        store.providers.services.count == 2 && Keychain.keys[next.account] == "extra-secret")
      try store.catalog(next, ids: [], select: "three")
      let reload = Workspace(archive: archive, defaults: prefs)
      precondition(
        reload.providers.services.last?.model == "three"
          && reload.defaultAgent?.providerID == first.id)
      try reload.catalog(next, ids: [" new-model ", "new-model", "two"], select: "new-model")
      let refreshed = Workspace(archive: archive, defaults: prefs)
      precondition(
        refreshed.providers.services.last?.model == "new-model"
          && refreshed.defaultAgent?.style?.model == "old")
      precondition(
        Set(refreshed.providers.services.last!.available) == Set(["two", "three", "new-model"]))
      precondition(Keychain.keys[next.account] == "extra-secret")
      do {
        var stale = next
        stale.endpoint = "https://another.example/v1"
        try reload.catalog(stale, ids: ["other"], select: "other")
        fatalError("Accepted stale model catalog")
      } catch FeatureIssue.unavailable {}
      let raw = String(
        decoding: try Data(contentsOf: archive.folder.appendingPathComponent("providers.data")),
        as: UTF8.self)
      precondition(!raw.contains("secret"))
      try reload.remove(next)
      precondition(
        reload.connected && Keychain.keys[next.account] == ""
          && Keychain.keys[first.account] == "legacy-secret")
      var changed = first
      changed.endpoint = "https://new.test/v1"
      try reload.configure(changed, key: "new-key")
      precondition(
        Keychain.keys[first.account] == "" && Keychain.keys[changed.account] == "new-key")
      reload.chooseDefault(nil)
      precondition(!Workspace(archive: archive, defaults: prefs).connected)
    }
  #endif
}
