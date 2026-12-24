import UIKit

@MainActor final class ReplyTime {
  private var id: UIBackgroundTaskIdentifier = .invalid
  init() {
    id = UIApplication.shared.beginBackgroundTask(withName: "Finish Sequel reply") { [weak self] in
      Task { @MainActor in self?.end() }
    }
  }
  func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}

extension Connection {
  var supportsContinuation: Bool {
    api == .responses && base?.host?.lowercased() == "api.openai.com" && !usesPlan
  }
}

@MainActor
extension Workspace {
  private func fetchResponse(_ request: URLRequest) async throws -> [String: Any] {
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw ChatFailure.connection }
    guard (200..<300).contains(http.statusCode) else {
      throw ProviderIssue.server(http.statusCode, data, "Background response")
    }
    guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw ChatFailure.empty
    }
    return result
  }

  func submitBackground(_ chat: Chat, service: Connection, agent: Agent) async throws {
    guard let prompt = current.messages.last?.id else { throw FeatureIssue.invalid }
    try library.check(service: service)
    var request = try await AccountSession.shared.request(service)
    let raw = try service.body(for: chat.messages, agent: agent)
    guard var body = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
      throw FeatureIssue.invalid
    }
    body["background"] = true
    body["store"] = true
    body["stream"] = false
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    try Task.checkCancellation()
    let reply = try await fetchResponse(request)
    guard let remote = reply["id"] as? String, remote.hasPrefix("resp_"),
      remote.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
    else { throw ChatFailure.empty }
    let ticket = PendingReply(
      id: responseID, chat: chat.id, prompt: prompt, provider: service.id,
      endpoint: service.endpoint, model: service.model, author: agent.attribution, remote: remote,
      date: Date())
    guard !Task.isCancelled, current.id == chat.id, current.messages.last?.id == prompt else {
      await cancelRemote(ticket)
      return
    }
    try change {
      $0.pendingReplies = ($0.pendingReplies ?? []) + [ticket]
      $0.usage.append(
        UsageEntry(
          id: ticket.id, provider: service.id.uuidString, name: service.label, model: service.model,
          agent: agent.name, input: max(raw.count / 4, 1)))
    }
  }

  private func lookup(_ ticket: PendingReply, cancel: Bool = false) async throws -> [String: Any] {
    guard
      var service = providers.services.first(where: {
        $0.id == ticket.provider && $0.endpoint == ticket.endpoint && $0.supportsContinuation
      })
    else { throw FeatureIssue.unavailable }
    service.model = ticket.model
    var req = try await AccountSession.shared.request(service)
    req.url = service.url?.appendingPathComponent(ticket.remote)
    req.httpMethod = cancel ? "POST" : "GET"
    if cancel { req.url?.appendPathComponent("cancel") }
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    return try await fetchResponse(req)
  }

  private func cancelRemote(_ ticket: PendingReply) async {
    _ = try? await lookup(ticket, cancel: true)
  }
  func cancelContinuation(_ ticket: PendingReply) {
    finish(ticket, state: "Stopped")
    Task { await cancelRemote(ticket) }
  }
  private func finish(_ ticket: PendingReply, state: String, usage: [String: Any]? = nil) {
    update { lib in
      lib.pendingReplies?.removeAll { $0.id == ticket.id }
      guard let index = lib.usage.firstIndex(where: { $0.id == ticket.id }) else { return }
      lib.usage[index].state = state
      lib.usage[index].duration = Date().timeIntervalSince(ticket.date)
      if let input = usage?["input_tokens"] as? Int, let output = usage?["output_tokens"] as? Int {
        lib.usage[index].input = input
        lib.usage[index].output = output
        lib.usage[index].estimated = false
      }
    }
  }

  func pollReplies() async {
    while !Task.isCancelled {
      for ticket in library.pendingReplies ?? [] {
        do {
          let result = try await lookup(ticket)
          try Task.checkCancellation()
          guard library.pendingReplies?.contains(where: { $0.id == ticket.id }) == true else {
            continue
          }
          guard let status = result["status"] as? String else { throw ChatFailure.empty }
          if status == "queued" || status == "in_progress" { continue }
          guard status == "completed", let items = result["output"] as? [[String: Any]] else {
            throw ChatFailure.empty
          }
          let text = items.filter { $0["type"] as? String == "message" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
          guard !text.isEmpty else { throw ChatFailure.empty }
          if var chat = chats.first(where: { $0.id == ticket.chat }),
            chat.messages.last?.id == ticket.prompt
          {
            var visible = text
            if current.id == chat.id,
              let agent = agents.first(where: { $0.id == ticket.author.id }),
              let action = ActionRequest(text, source: chat.id, message: ticket.id, agent: agent)
            {
              pendingAction = action
              visible = "Permission requested · " + action.label + " " + action.name
            }
            var report = TokenReport(model: ticket.model)
            if let data = try? JSONSerialization.data(withJSONObject: result) {
              report.accept("data: " + String(decoding: data, as: UTF8.self))
            }
            let summaries = items.filter { $0["type"] as? String == "reasoning" }.flatMap {
              $0["summary"] as? [[String: Any]] ?? []
            }.compactMap { $0["text"] as? String }
            if !summaries.isEmpty {
              report.summary = String(summaries.joined(separator: "\n").prefix(24000))
            }
            chat.append(
              Message(
                id: ticket.id, text: visible, fromUser: false, agent: ticket.author, report: report)
            )
            save(chat)
            guard chats.contains(chat) else { continue }
          }
          finish(ticket, state: "Finished", usage: result["usage"] as? [String: Any])
        } catch {
          if Task.isCancelled { return }
          let status = (error as? ProviderIssue)?.status ?? 0
          if Date().timeIntervalSince(ticket.date) < 3600
            && (error is URLError || status == 429 || (500...599).contains(status))
          {
            continue
          }
          finish(ticket, state: "Failed")
          self.error = "Background reply · " + error.localizedDescription
        }
      }
      do { try await Task.sleep(for: .seconds(3)) } catch { return }
    }
  }
}
