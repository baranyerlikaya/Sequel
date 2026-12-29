import Foundation
import FoundationModels
import Security

enum Keychain {
  private static func query(_ endpoint: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Sequel.chat",
      kSecAttrAccount as String: endpoint,
    ]
  }

  static func read(_ endpoint: String) throws -> String {
    var request = query(endpoint)
    request[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &item)
    if status == errSecItemNotFound { return "" }
    guard status == errSecSuccess, let data = item as? Data else { throw ChatFailure.key }
    return String(decoding: data, as: UTF8.self)
  }

  static func save(_ key: String, for endpoint: String) throws {
    var request = query(endpoint)
    let status: OSStatus
    if key.isEmpty {
      status = SecItemDelete(request as CFDictionary)
      if status == errSecItemNotFound { return }
    } else {
      let attrs = [kSecValueData as String: Data(key.utf8)]
      let update = SecItemUpdate(request as CFDictionary, attrs as CFDictionary)
      if update == errSecItemNotFound {
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        request[kSecValueData as String] = Data(key.utf8)
        status = SecItemAdd(request as CFDictionary, nil)
      } else {
        status = update
      }
    }
    guard status == errSecSuccess else { throw ChatFailure.key }
  }
}

enum ChatFailure: LocalizedError {
  case key, unavailable, photo, connection
  case response(Int)
  case empty
  var errorDescription: String? {
    switch self {
    case .key: String(localized: "Couldn’t access the saved key.")
    case .unavailable:
      String(localized: "Apple Intelligence is unavailable. Choose a connected model in Settings.")
    case .photo: String(localized: "Choose a connected vision model for photos.")
    case .connection: String(localized: "Check the connection, provider URL and model in Settings.")
    case .response(let code):
      String(localized: "The server returned HTTP \(code). Check your model and key.")
    case .empty: String(localized: "No text received. Try again.")
    }
  }
}

final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

enum Reply {
  static func discover(_ service: Connection, key: String) async throws -> [String] {
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let initial = try service.request(key: key, list: true)
    var request = initial
    var seen = Set<String>()
    var ids = Set<String>()
    while true {
      try Task.checkCancellation()
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse else { throw ChatFailure.connection }
      guard (200..<300).contains(http.statusCode) else {
        throw ProviderIssue.server(http.statusCode, data, "Model discovery")
      }
      ids.formUnion(try service.modelList(data))
      guard let next = try service.nextPage(data) else { break }
      guard seen.insert(next.value ?? "").inserted, seen.count <= 500 else {
        throw Connection.Failure.invalid
      }
      request.url = initial.url?.appending(queryItems: [next])
    }
    guard !ids.isEmpty else { throw Connection.Failure.noModels }
    return ids.sorted()
  }

  static func stream(
    _ chat: Chat, using service: Connection?, agent: Agent?,
    report: @escaping @MainActor (TokenReport) -> Void,
    update: @escaping @MainActor (String) -> Void
  ) async throws -> String {
    var answer = ""
    let clock = ContinuousClock()
    var nextUpdate = clock.now
    var pending = false
    if let service {
      var request = try await AccountSession.shared.request(service)
      request.httpBody = try service.body(for: chat.messages, agent: agent)
      let session = URLSession(
        configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
      defer { session.invalidateAndCancel() }
      let (bytes, response) = try await session.bytes(for: request)
      guard let http = response as? HTTPURLResponse else { throw ChatFailure.connection }
      guard (200..<300).contains(http.statusCode) else {
        var body = Data()
        for try await byte in bytes.prefix(16384) { body.append(byte) }
        throw ProviderIssue.server(http.statusCode, body, "Generation")
      }
      var metrics = TokenReport()
      metrics.remaining =
        http.value(forHTTPHeaderField: "x-ratelimit-remaining-requests")
        ?? http.value(forHTTPHeaderField: "anthropic-ratelimit-requests-remaining")
      await report(metrics)
      for try await line in bytes.lines {
        if (line.contains("reasoning_summary_text") || line.contains("thought"))
          && metrics.acceptSummary(line, api: service.api)
        {
          await report(metrics)
        }
        if line.contains("usage") {
          metrics.accept(line)
          await report(metrics)
        }
        try Task.checkCancellation()
        let token: String
        do {
          guard let next = try Connection.token(line, api: service.api) else { break }
          token = next
        } catch {
          throw ProviderIssue.server(0, Data(line.dropFirst(5).utf8), "Stream")
        }
        if !token.isEmpty {
          answer += token
          if clock.now >= nextUpdate {
            await update(answer)
            nextUpdate = clock.now.advanced(by: .milliseconds(33))
            pending = false
          } else {
            pending = true
          }
        }
      }
    } else {
      guard SystemLanguageModel.default.isAvailable else { throw ChatFailure.unavailable }
      guard chat.messages.last?.photo == nil else { throw ChatFailure.photo }
      let session = LanguageModelSession {
        agent?.systemPrompt
          ?? "Reply to the last user message in their language. Use concise paragraphs."
      }
      for try await partial in session.streamResponse(to: Prompt { chat.devicePrompt }) {
        try Task.checkCancellation()
        answer = partial.content
        await update(answer)
      }
    }
    if pending { await update(answer) }
    guard !answer.isEmpty else { throw ChatFailure.empty }
    return answer
  }
}
