import Foundation

enum PersonalChecks {
  static func modelChoices() throws {
    let a = Connection(endpoint: "https://a.test/v1", model: "default-a", models: ["one", "two"])
    let b = Connection(endpoint: "https://b.test/v1", model: "default-b", models: ["one", "three"])
    let providers = ProviderLibrary(services: [a, b], selected: b.id)
    let original = Agent(
      name: "Reviewer", instructions: "Review", style: AgentStyle(greeting: "Hello"))
    var draft = original
    precondition(draft.assignModel(AgentBackup(a, model: "one"), at: nil, in: providers) == nil)
    precondition(draft.providerID == a.id && draft.style?.model == "one")
    precondition(draft.style?.greeting == "Hello" && original.providerID == nil)
    precondition(draft.assignModel(AgentBackup(a, model: "two"), at: 0, in: providers) == nil)
    precondition(draft.assignModel(AgentBackup(b, model: "one"), at: 1, in: providers) == nil)
    let saved = draft
    precondition(draft.assignModel(AgentBackup(a, model: "one"), at: 1, in: providers) != nil)
    precondition(draft.assignModel(AgentBackup(a, model: "two"), at: 1, in: providers) != nil)
    precondition(draft.assignModel(AgentBackup(b, model: "three"), at: 5, in: providers) != nil)
    precondition(
      draft.assignModel(AgentBackup(b, model: "three"), at: nil, in: ProviderLibrary()) != nil)
    precondition(draft == saved)
    precondition(draft.assignModel(AgentBackup(b, model: ""), at: 1, in: providers) == nil)
    precondition(draft.backups?.last?.resolve(in: providers)?.model == "default-b")
    precondition(draft.assignModel(AgentBackup(a, model: "two"), at: nil, in: providers) == nil)
    precondition(draft.backups == [AgentBackup(b, model: "")])
    let restored = try JSONDecoder().decode(Agent.self, from: JSONEncoder().encode(draft))
    precondition(restored == draft && restored.overrides(a).model == "two")
    precondition(providers.active == b)
  }

  static func run() throws {
    for send in [true, false] {
      for shift in [true, false] {
        for command in [true, false] {
          for focused in [true, false] {
            for marked in [true, false] {
              for other in [true, false] {
                let result = ComposerEditing.route(
                  shift: shift, command: command, other: other, focused: focused, composing: marked,
                  returnSends: send)
                if marked || !focused || other {
                  precondition(result == .ignore)
                } else if shift || (!command && !send) {
                  precondition(result == .line)
                } else {
                  precondition(result == .send)
                }
              }
            }
          }
        }
      }
    }
    var draftLine = "👩🏽‍💻silİkinci"
    let range = draftLine.range(of: "sil")!
    let insertion = ComposerEditing.insertLine(&draftLine, at: range)
    precondition(draftLine == "👩🏽‍💻\nİkinci" && draftLine[insertion...] == "İkinci")
    _ = ComposerEditing.insertLine(&draftLine, at: insertion..<insertion)
    _ = ComposerEditing.insertLine(&draftLine, at: nil)
    precondition(draftLine == "👩🏽‍💻\n\nİkinci\n")
    for rtl in [true, false] {
      for opening in [true, false] {
        let sign: CGFloat = rtl != opening ? 1 : -1
        func accept(_ x: CGFloat, _ y: CGFloat, _ prediction: CGFloat, edge: CGFloat = 56) -> Bool {
          SidebarSwipe.accepts(
            start: sign > 0 ? edge : 390 - edge, width: 390,
            delta: CGSize(width: sign * x, height: y), predicted: sign * prediction,
            opening: opening, rtl: rtl)
        }
        precondition(accept(96, 5, 100) && accept(46, 5, 220))
        precondition(!accept(46, 5, 60) && !accept(80, 120, 240) && !accept(-110, 0, -210))
        precondition(!accept(160, 5, 250, edge: 195))
        if opening { precondition(!accept(150, 0, 200, edge: 5)) }
      }
    }
    for motion in OrbMotion.allCases {
      let frames = (0...160).map { motion.pose(at: Double($0) / 24) }
      precondition(
        frames.allSatisfy {
          abs($0.x) < 0.1 && abs($0.y) < 0.1 && abs($0.angle) < 15 && (0.8...1.1).contains($0.width)
            && (0.8...1.1).contains($0.height)
        })
      precondition(frames.allSatisfy { $0 == frames[0] } == (motion == .still))
    }
    try modelChoices()
    let duplicate = Connection(model: "a", models: ["b", "b", "a", "", " c "])
    precondition(duplicate.available == ["a", "b", "c"], "Duplicate catalog rows")
    let oldStyle = try JSONDecoder().decode(
      AgentStyle.self,
      from: Data(
        #"{"symbol":"leaf.fill","motion":"Orbit","model":"","greeting":"","memory":"","examples":"","toolIDs":[]}"#
          .utf8))
    precondition(oldStyle.portrait == nil)
    let face = Portrait(photo: Data([1, 2]), hair: "Bun", glasses: true)
    let decodedFace = try JSONDecoder().decode(Portrait.self, from: JSONEncoder().encode(face))
    precondition(face == decodedFace)
    precondition(decodedFace.orbMood == .calm && decodedFace.orbTint == .silver)
    let legacy = try JSONDecoder().decode(
      Portrait.self,
      from: Data(
        #"{"expression":"Joy","hair":"Bob","glasses":false,"freckles":true,"shade":0.87,"zoom":1,"x":0,"y":0}"#
          .utf8))
    precondition(legacy.orbMood == .happy)
    for mood in OrbMood.allCases {
      for tint in OrbTint.allCases {
        let saved = Portrait(mood: mood, tint: tint)
        let restored = try JSONDecoder().decode(Portrait.self, from: JSONEncoder().encode(saved))
        precondition(restored == saved)
      }
      for step in 0...160 {
        let shape = OrbGeometry(mood: mood, t: Double(step) / 24, energy: 1.5, speaking: true)
        for side in [-1.0, 1.0] {
          let eye = shape.eye(side)
          precondition(
            eye.count == 3
              && eye.allSatisfy { (0...100).contains($0.x) && (0...100).contains($0.y) })
        }
        for i in 0..<96 {
          let point = shape.edge(i)
          precondition((0...100).contains(point.x) && (0...100).contains(point.y))
        }
      }
    }
    var google = OAuthRegistration.google
    google.client = "123-test.apps.googleusercontent.com"
    google.quotaProject = "my-project"
    precondition(google.googleRedirect == "com.googleusercontent.apps.123-test:/oauthredirect")
    var gem = Connection(
      endpoint: google.endpoint, api: .gemini, subscription: .oauth, registration: google)
    let list = try gem.request(key: "token", list: true)
    precondition(list.value(forHTTPHeaderField: "Authorization") == "Bearer token")
    precondition(list.value(forHTTPHeaderField: "x-goog-user-project") == "my-project")
    let first = Data(
      #"{"models":[{"name":"models/embedding","supportedGenerationMethods":["embedContent"]}],"nextPageToken":"more"}"#
        .utf8)
    let next = try gem.nextPage(first)
    let empty = try gem.modelList(first)
    precondition(empty.isEmpty && next?.value == "more")
    try gem.loadCatalog(["gemini-2.5-flash", "abc", "abc", "xyz"])
    precondition(gem.model == "gemini-2.5-flash" && gem.available.count == 3)
    let gemRequest = try gem.request(key: "token")
    precondition(gemRequest.url?.path.contains("gemini-2.5-flash") == true)
    let claude = try gem.nextPage(Data(#"{"has_more":true,"last_id":"cursor"}"#.utf8))
    precondition(claude?.name == "after_id" && claude?.value == "cursor")
    var github = Connection(endpoint: "https://models.github.ai/inference")
    let catalog = try github.request(key: "", list: true)
    precondition(catalog.url?.path == "/catalog/models")
    let ids = try github.modelList(Data(#"[{"id":"a-embedding"},{"id":"b-chat"}]"#.utf8))
    try github.loadCatalog(ids)
    precondition(github.model == "b-chat" && github.available.count == 2)
    let oldJob = try JSONDecoder().decode(
      Schedule.self,
      from: Data(
        #"{"id":"00112233-4455-6677-8899-001122334455","title":"Old","prompt":"Draft","due":1,"cadence":"Daily","active":true,"auto":false}"#
          .utf8))
    precondition(oldJob.kind == .model && !oldJob.auto && oldJob.history == nil)
    let friday = Calendar.current.date(
      from: DateComponents(year: 2026, month: 5, day: 15, hour: 18, minute: 5))!
    var workday = Schedule(due: friday, cadence: .weekdays, action: .report)
    workday.advance(now: friday)
    precondition(Calendar.current.component(.weekday, from: workday.due) == 2)
    precondition(Calendar.current.component(.hour, from: workday.due) == 18)
    precondition(
      Connection.plans.count == 7 && Connection.plans.allSatisfy { $0.usesPlan && $0.base != nil })
    precondition(Connection.presets.filter { $0.base != nil }.count == 32)
    var app = Connection(
      endpoint: "https://inference.test", model: "model", api: .claude, subscription: .oauth,
      registration: OAuthRegistration(
        client: "public", authorization: "https://auth.test/login",
        token: "https://auth.test/token", endpoint: "https://inference.test"))
    let oauth = try app.request(key: "test")
    precondition(
      oauth.value(forHTTPHeaderField: "Authorization") == "Bearer test"
        && oauth.value(forHTTPHeaderField: "x-api-key") == nil)
    app.endpoint = "https://other.test"
    precondition((try? app.request(key: "test")) == nil)
    let cards = try Card.parse(#"["Graph","Pinned","Activity"]"#)
    precondition(cards == [.graph, .favorites, .activity])
    for invalid in ["[]", #"["Graph","Graph"]"#, #"["External"]"#, "{}"] {
      precondition((try? Card.parse(invalid)) == nil)
    }
    var report = TokenReport()
    report.accept(#"data: {"response":{"usage":{"input_tokens":97,"output_tokens":15}}}"#)
    precondition(report.input == 97 && report.output == 15)
    report.accept(#"data: {"usageMetadata":{"promptTokenCount":14,"candidatesTokenCount":9}}"#)
    precondition(report.input == 14 && report.output == 9)
    report.accept(#"data: {"message":{"usage":{"input_tokens":70}}}"#)
    report.accept(#"data: {"usage":{"output_tokens":21}}"#)
    precondition(report.input == 70 && report.output == 21)
    var library = Library()
    let today = Date()
    library.usage = [
      UsageEntry(
        date: today, provider: "local", name: "Device", model: "Local", input: 10, output: 5)
    ]
    library.limits["local"] = Limits(tokens: 15)
    let service = Connection(endpoint: "https://example.org", model: "demo")
    try library.check(service: service, now: today)
    do {
      try library.check(service: nil, now: today)
      fatalError("Token cap")
    } catch FeatureIssue.limit(_) {}
    library.limits["all"] = Limits(requests: 1)
    do {
      try library.check(service: service, now: today)
      fatalError("Global cap")
    } catch FeatureIssue.limit(_) {}
    try library.check(
      service: nil, now: Calendar.current.date(byAdding: .day, value: 1, to: today)!)
    for frequency in Schedule.Cadence.allCases {
      var task = Schedule(due: today.addingTimeInterval(-900000), cadence: frequency)
      task.advance(now: today)
      precondition(
        task.lastRun == today
          && (frequency == .once ? !task.active : task.active && task.due > today))
      library.tasks.append(task)
    }
    library.cards = cards
    let saved = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library))
    precondition(
      saved.tasks == library.tasks && saved.cards == cards && saved.usage.first?.tokens == 15)
    var codex = Connection(
      endpoint: Subscription.codex.endpoint, model: "demo", api: .responses, subscription: .codex)
    let request = try codex.request(key: "dummy")
    precondition(request.url?.absoluteString == "https://chatgpt.com/backend-api/codex/responses")
    let body =
      try JSONSerialization.jsonObject(
        with: codex.body(for: [Message(text: "hello", fromUser: true)])) as! [String: Any]
    precondition(body["store"] as? Bool == false && body["instructions"] as? String == "")
    codex.endpoint = "https://example.org"
    precondition((try? codex.request(key: "dummy")) == nil)
    let profile = Agent(
      name: "My agent", instructions: "One", providerID: service.id,
      style: AgentStyle(model: "alternate", memory: "Two", examples: "Three", context: 5))
    precondition(profile.systemPrompt == "One\n\nTwo\n\nThree")
    precondition(
      profile.overrides(service).model == "alternate"
        && profile.overrides(service).contextMessages == 5)
    precondition(profile.overrides(codex).model == codex.model)
  }
}
