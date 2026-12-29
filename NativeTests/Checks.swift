import Foundation

@main
struct Checks {
  static func checkFiles(in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("report.txt")
    defer { try? FileManager.default.removeItem(at: url) }
    func reject(_ urls: [URL], existing: [ChatFile] = []) throws {
      do {
        _ = try DocumentReader.read(urls, existing: existing)
        preconditionFailure("Accepted invalid documents")
      } catch is DocumentReader.Issue {}
    }
    try Data("İstanbul".utf8).write(to: url)
    let files = try DocumentReader.read([url], existing: [])
    precondition(files.count == 1 && files[0].text == "İstanbul" && files[0].name == "report.txt")
    try reject([url], existing: files)
    try reject(Array(repeating: url, count: 6))
    for bytes in [Data(), Data([255]), Data([0]), Data(repeating: 65, count: 100_001)] {
      try bytes.write(to: url)
      try reject([url])
    }
    try Data(repeating: 65, count: 100_000).write(to: url)
    let full = try DocumentReader.read([url], existing: [])
    precondition(full.first?.text.utf8.count == 100_000)
    try reject([url], existing: files)
  }

  @MainActor static func main() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = Archive(folder: folder)
    try checkFiles(in: folder)
    let initial = try archive.read()
    precondition(initial.isEmpty)
    try UpdateChecks.protocols()
    try PersonalChecks.run()
    try UpdateChecks.graph(folder: folder)
    #if os(Linux)
      try UpdateChecks.migration(
        archive: Archive(folder: folder.appendingPathComponent("migration")))
      try await UpdateChecks.routing(folder: folder)
    #endif
    var photoChat = Chat()
    photoChat.append(Message(text: "", fromUser: true, photo: Data([1])))
    precondition(photoChat.title == "Photo")
    var chat = Chat()
    chat.append(Message(text: "A  day\nin Istanbul", fromUser: true))
    chat.append(Message(text: "Try the ferry.", fromUser: false))
    chat.pinned = true
    precondition(chat.title == "A day in" && chat.matches("FERRY"))
    precondition(chat.devicePrompt.hasSuffix("Assistant: Try the ferry.\nAssistant:"))
    try archive.save(chat)
    let restored = try archive.read()
    precondition(restored == [chat])
    chat.messages = []
    try archive.save(chat)
    let deleted = try archive.read()
    precondition(deleted.isEmpty)

    let server = Connection(endpoint: "https://example.com/v1", model: "test")
    precondition(server.url?.absoluteString == "https://example.com/v1/chat/completions")
    for endpoint in [
      "http://insecure.test", "https://example.com?key=private", "https://u:p@example.com",
    ] {
      precondition(Connection(endpoint: endpoint, model: "test").url == nil)
    }
    let data = try server.body(for: [Message(text: "Look", fromUser: true, photo: Data([1, 2, 3]))])
    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let items = json["messages"] as! [[String: Any]]
    let parts = items[0]["content"] as! [[String: Any]]
    precondition(parts.count == 2 && parts[1]["type"] as? String == "image_url")
    let file = ChatFile(name: "sample.txt", text: "hidden-document-content")
    let question = Message(text: "Review", fromUser: true, files: [file])
    let attached = Chat(messages: [question])
    precondition(
      attached.devicePrompt.contains(file.text) && !attached.transcript.contains(file.text))
    let decoded = try JSONDecoder().decode(Chat.self, from: JSONEncoder().encode(attached))
    precondition(decoded == attached)
    for api in ProviderAPI.allCases {
      var provider = server
      provider.api = api
      let payload = try provider.body(for: attached.messages)
      precondition(String(decoding: payload, as: UTF8.self).contains(file.text))
    }
    let stream = [
      ": heartbeat", #"data: {"choices":[{"delta":{"content":"Hello"}}]}"#, "data: [DONE]",
    ]
    let tokens = try stream.map { try Connection.token($0) }
    precondition(tokens == ["", "Hello", nil])
    #if os(Linux)
      let store = Workspace(archive: archive)
      let other = Chat(
        title: "Travel", messages: [Message(text: "Istanbul ferry schedule", fromUser: true)])
      store.save(other)
      store.draft = "Which ferry?"
      store.photo = Data([1, 2])
      store.toggleTemporary()
      precondition(store.temporary && store.draft.isEmpty && store.photo == nil)
      store.draft = "private"
      store.toggleTemporary()
      precondition(
        !store.temporary && store.draft == "Which ferry?" && store.photo == Data([1, 2]))
      store.open(other)
      store.openNewDraft()
      precondition(store.draft == "Which ferry?" && store.photo == Data([1, 2]))
      store.photo = nil
      store.draft = ""
      var prompt = Chat()
      prompt.append(Message(text: "Which ferry?", fromUser: true))
      precondition(
        prompt.request(for: Workspace.localAssistant).messages.map(\.text) == ["Which ferry?"])
      store.open(prompt)
      precondition(!store.contextualRequest(for: nil).transcript.contains("Istanbul"))
      store.setHistoryAccess(true)
      precondition(store.contextualRequest(for: nil).transcript.contains("Istanbul"))
      precondition(!store.current.transcript.contains("Istanbul"))
      store.setHistoryAccess(false)
      precondition(!store.contextualRequest(for: nil).transcript.contains("Istanbul"))
      store.open(temporary: true)
      store.setHistoryAccess(true)
      precondition(!store.historyAllowed)
      store.open()
      store.delete(other)
      try CloudChecks.run(in: folder)
      let issue = ProviderIssue.server(
        401, Data(#"{"error":{"code":"invalid_api_key","message":"secret abc123"}}"#.utf8),
        "Generation")
      precondition(
        issue.localizedDescription.contains("401") && !issue.localizedDescription.contains("abc123")
      )
      store.draft = "Question"
      store.send()
      while store.busy { await Task.yield() }
      precondition(store.current.messages.count == 2 && store.chats.count == 1)
      var withProject = store.current
      let project = CollectionItem(name: "Work", project: true)
      store.update { $0.collections.append(project) }
      withProject.projectID = project.id
      store.save(withProject)
      store.fileChat(withProject.id, inFolderNamed: "  Work  ")
      let filedFolderID = store.current.folderID!
      precondition(filedFolderID != project.id && store.current.projectID == project.id)
      store.fileChat(withProject.id, inFolderNamed: "work")
      store.moveChat(withProject.id, toFolder: project.id)
      precondition(store.library.collections.count == 2 && store.current.folderID == filedFolderID)
      let filed = try archive.read()
      precondition(filed.first?.folderID == filedFolderID)
      store.moveChat(withProject.id, toFolder: nil)
      precondition(store.current.folderID == nil && store.current.projectID == project.id)
      let saved = store.current
      store.draft = "Next message"
      store.open(temporary: true)
      store.draft = "Do not persist"
      store.send()
      while store.busy { await Task.yield() }
      store.fileChat(store.current.id, inFolderNamed: "Temporary")
      precondition(store.library.collections.count == 2)
      let durable = try archive.read()
      precondition(durable == [saved])
      store.open(saved)
      precondition(store.draft == "Next message")
      store.branch(at: saved.messages[0])
      precondition(store.current.messages.isEmpty && store.draft == "Question")
      store.send()
      store.stop()
      await Task.yield()
      precondition(!store.busy && store.current.messages.count == 1)
      precondition(store.agents.isEmpty)
      store.configureChannel("Empty", members: [], creating: true)
      precondition(store.current.members == nil)
      let suffix = UUID().uuidString.prefix(6)
      let first = try store.saveAgent(
        Agent(name: "One " + suffix, instructions: "Explain the question."))
      let second = try store.saveAgent(
        Agent(name: "Two " + suffix, instructions: "Review the answer."))
      do {
        try store.saveAgent(Agent(name: first.name.uppercased(), instructions: "A duplicate"))
        preconditionFailure("Duplicate name accepted")
      } catch AgentError.duplicate {}
      do {
        try store.saveAgent(Agent(name: "Empty", instructions: "  "))
        preconditionFailure("Empty instructions accepted")
      } catch AgentError.incomplete {}
      store.chooseDefault(first.id)
      store.open()
      store.draft = "My first test"
      store.send()
      while store.busy { await Task.yield() }
      precondition(store.current.messages.last?.agent == first.attribution)
      store.draft = "Tell me more"
      store.send()
      while store.busy { await Task.yield() }
      for _ in 0..<100 where store.current.titleFinal == nil { await Task.yield() }
      precondition(store.current.title == "Test response")
      let permission = ActionRequest(
        #"{"action":"createChannel","name":"Research"}"#, source: store.current.id,
        message: store.current.messages.last!.id, agent: first)!
      precondition(
        ActionRequest(
          #"{"action":"arbitraryCode"}"#, source: store.current.id, message: UUID(), agent: first)
          == nil)
      let denied = ActionRequest(
        #"{"action":"changePreference","name":"lockApp","text":"off"}"#, source: store.current.id,
        message: store.current.messages.last!.id, agent: first)!
      let previousLock = UserDefaults.standard.bool(forKey: "lockApp")
      store.pendingAction = denied
      store.approve(denied) { _ in preconditionFailure() }
      precondition(
        store.error != nil && UserDefaults.standard.bool(forKey: "lockApp") == previousLock)
      store.error = nil
      let count = store.chats.count
      store.approve(permission) { _ in preconditionFailure() }
      precondition(store.chats.count == count)
      store.pendingAction = permission
      store.approve(permission) { _ in preconditionFailure() }
      store.approve(permission) { _ in preconditionFailure() }
      precondition(
        store.current.title == "Research" && store.chats.count == count + 1 && store.lead == first)
      store.delete(store.current)
      store.configureChannel(" Launch ", members: [second.id, first.id, second.id], creating: true)
      let created = store.current
      let savedChannels = try archive.read()
      precondition(savedChannels.contains(created) && created.title == "Launch")
      precondition(store.team == [second, first])
      store.draft = "Plan the launch"
      store.send()
      while store.busy { await Task.yield() }
      let thread = store.current
      precondition(thread.messages.compactMap(\.agent) == [second.attribution])
      precondition(thread.title == "Launch" && thread.remaining.isEmpty)
      precondition(thread.transcript.contains(second.name + ": "))
      let handoff = thread.request(for: first)
      let body = try server.body(for: handoff.messages, agent: first)
      let request = try JSONSerialization.jsonObject(with: body) as! [String: Any]
      let history = request["messages"] as! [[String: Any]]
      precondition(history.first?["content"] as? String == first.instructions)
      precondition(history[2]["content"] as? String == second.name + ": Test response")
      store.draft = "@" + first.name + " Test"
      store.send()
      precondition(!store.busy && store.error != nil)
      store.error = nil
      let source = store.current
      var privateChat = Chat(
        title: "Archive", messages: [Message(text: "private note", fromUser: true)],
        members: [first.id])
      store.save(privateChat)
      let list = ActionRequest(
        #"{"action":"listChannels"}"#, source: source.id, message: source.messages.last!.id,
        agent: second)!
      let directory = store.inspection(list)!
      precondition(
        directory.preview.contains("Archive") && !directory.preview.contains("private note"))
      let inspect = ActionRequest(
        #"{"action":"inspectChannel","name":"Archive"}"#, source: source.id,
        message: source.messages.last!.id, agent: second)!
      let snapshot = store.inspection(inspect)!
      precondition(snapshot.preview.contains("private note"))
      store.pendingAction = inspect
      let calls = Reply.destinations.count
      store.approve(inspect) { _ in preconditionFailure() }
      precondition(!store.busy && Reply.destinations.count == calls)
      privateChat.append(Message(text: "changed", fromUser: true))
      store.save(privateChat)
      store.approve(inspect, reviewed: snapshot) { _ in preconditionFailure() }
      precondition(!store.busy && Reply.destinations.count == calls)
      store.error = nil
      store.approve(inspect, reviewed: store.inspection(inspect)) { _ in preconditionFailure() }
      while store.busy { await Task.yield() }
      precondition(
        Reply.destinations.count == calls + 1 && Reply.lastPrompt.contains("private note"))
      precondition(!store.current.transcript.contains("private note") && store.pendingAction == nil)
      store.delete(privateChat)
      store.save(source)
      store.draft = "Focus on launch timing"
      store.send()
      while store.busy { await Task.yield() }
      precondition(
        store.current.messages.count == 4
          && store.current.messages.last?.agent == second.attribution)
      store.branch(at: store.current.messages.last!)
      while store.busy { await Task.yield() }
      precondition(
        store.current.messages.count == 4
          && store.current.messages.last?.agent == second.attribution)
      var interrupted = thread
      interrupted.messages.removeLast()
      store.open(interrupted)
      precondition(store.remaining == [second])
      store.generate()
      while store.busy { await Task.yield() }
      precondition(
        store.current.messages.compactMap(\.agent) == [second.attribution])
      store.files = [file]
      store.draft = "Compare"
      store.open()
      precondition(store.files.isEmpty)
      store.open(thread)
      precondition(store.files == [file] && store.draft == "Compare")
      store.sendToTeam = true
      store.send()
      while store.busy { await Task.yield() }
      let collaboration = store.current
      precondition(
        collaboration.messages.suffix(2).compactMap(\.agent) == [
          first.attribution, second.attribution,
        ])
      precondition(store.files.isEmpty && !store.sendToTeam && store.remaining.isEmpty)
      precondition(
        collaboration.messages[2].text == "Compare" && collaboration.messages[2].files == [file])
      var paused = collaboration
      paused.messages.removeLast()
      store.open(paused)
      precondition(store.remaining == [second])
      let final = paused.request(for: second).messages.last!
      precondition(final.promptText.contains(file.text) && final.text.contains(first.name))
      store.generate()
      while store.busy { await Task.yield() }
      precondition(store.current.messages.count == collaboration.messages.count)
      store.open(thread)
      var renamed = first
      renamed.name = "Updated " + suffix
      try store.saveAgent(renamed)
      precondition(store.team == [second, renamed])
      let restoredStore = Workspace(archive: archive)
      precondition(restoredStore.agents == [renamed, second])
      precondition(
        restoredStore.chats.first { $0.id == created.id }?.messages.last?.agent
          == second.attribution
      )
      store.configureChannel("Review", members: [first.id], creating: false)
      precondition(store.team == [renamed])
      store.draft = "@unknown private question"
      store.send()
      precondition(store.error != nil && !store.busy)
      try store.deleteAgent(renamed)
      precondition(store.team.isEmpty && !store.canSend)
      try store.deleteAgent(second)
      precondition(Workspace(archive: archive).agents.isEmpty)
      store.delete(store.current)
      let afterRemoval = try archive.read()
      precondition(!afterRemoval.contains { $0.id == created.id })
      store.delete(saved)
      precondition(!store.chats.contains(saved))
    #endif
    print("Sequel checks passed")
  }
}
