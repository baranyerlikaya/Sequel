#if os(Linux)
  import Foundation
  enum Vault {
    static func write<T: Encodable>(_ value: T, to url: URL) throws {
      try JSONEncoder().encode(value).write(to: url)
    }
    static func read<T: Codable>(_ type: T.Type, from url: URL) throws -> T {
      try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
  }
  extension String {
    init(localized value: String) { self = value }
  }
  enum Keychain {
    static var keys: [String: String] = [:]
    static func read(_ account: String) throws -> String { keys[account] ?? "" }
    static func save(_ key: String, for account: String) throws { keys[account] = key }
  }
  enum ChatFailure: Error {
    case photo, connection, unavailable, empty, key
    case response(Int)
  }
  enum Reply {
    @MainActor static var models: [String] = []
    @MainActor static var fail: [String: Error] = [:]
    @MainActor static var partials = Set<String>()
    @MainActor static var lastPrompt = ""
    @MainActor static var destinations: [UUID?] = []
    @MainActor
    static func stream(
      _ chat: Chat, using service: Connection?, agent: Agent?,
      report: @escaping @MainActor (TokenReport) -> Void,
      update: @escaping @MainActor (String) -> Void
    ) async throws -> String {
      try Task.checkCancellation()
      lastPrompt = chat.transcript
      destinations.append(service?.id)
      let model = service?.model ?? "device"
      models.append(model)
      if partials.contains(model) { update("Started") }
      if let failure = fail[model] { throw failure }
      update("Test")
      return "Test response"
    }
  }
#endif
