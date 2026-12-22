#if os(Linux)
  import Foundation
  extension String {
    init(localized value: String) { self = value }
  }
  enum Keychain {
    static func save(_ key: String, for endpoint: String) throws {}
  }
  enum ChatFailure: Error { case photo, connection }
  enum Reply {
    static func stream(
      _ chat: Chat, using service: Connection?, agent: Agent?,
      update: @escaping @MainActor (String) -> Void
    ) async throws -> String {
      try Task.checkCancellation()
      await update("Test")
      return "Test response"
    }
  }
#endif
