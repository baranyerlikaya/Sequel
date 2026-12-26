import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

enum ProviderAPI: String, CaseIterable, Codable {
  case chat = "Chat Completions"
  case responses = "OpenAI Responses"
  case claude = "Anthropic Messages"
  case gemini = "Google Gemini"
}

enum Subscription: String, Codable, CaseIterable, Identifiable {
  case codex = "ChatGPT / Codex"
  case kimi = "Kimi Code"
  case grok = "Grok"
  case oauth = "Registered OAuth app"
  var id: String { rawValue }
  var endpoint: String {
    if self == .grok { return "https://api.x.ai/v1" }
    return self == .codex
      ? "https://chatgpt.com/backend-api/codex" : "https://api.kimi.com/coding/v1"
  }
  var client: String {
    if self == .grok { return "b1a00492-073a-47ea-816f-4c329264a828" }
    return self == .codex ? "app_EMoamEEZ73f0CkXaXp7hrann" : "17e5f671-d194-4dfb-9706-5516cb48c098"
  }
  var tokenURL: String {
    if self == .grok { return "https://auth.x.ai/oauth2/token" }
    return self == .codex
      ? "https://auth.openai.com/oauth/token" : "https://auth.kimi.com/api/oauth/token"
  }
}
struct OAuthRegistration: Codable, Equatable {
  var client = ""
  var authorization = ""
  var token = ""
  var scopes = ""
  var quotaProject: String?
  static let google = OAuthRegistration(
    authorization: "https://accounts.google.com/o/oauth2/v2/auth",
    token: "https://oauth2.googleapis.com/token",
    scopes:
      "https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/generative-language.retriever",
    endpoint: "https://generativelanguage.googleapis.com/v1beta")
  var googleRedirect: String? {
    let suffix = ".apps.googleusercontent.com"
    guard client.hasSuffix(suffix) else { return nil }
    let prefix = client.dropLast(suffix.count)
    guard !prefix.isEmpty,
      prefix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    else { return nil }
    return "com.googleusercontent.apps." + prefix + ":/oauthredirect"
  }
  var endpoint = ""
  var valid: Bool {
    !client.isEmpty
      && [authorization, token, endpoint].allSatisfy { Connection(endpoint: $0).base != nil }
  }
}
struct Connection: Codable, Equatable, Identifiable {
  var id = UUID()
  var name = ""
  var endpoint = ""
  var model = ""
  var api: ProviderAPI = .chat
  var models: [String] = []
  var temperature: Double?
  var outputLimit: Int?
  var contextMessages: Int?
  var instructions = ""
  var subscription: Subscription?
  var registration: OAuthRegistration?
  var planKey: Bool?
  var requestedEffort: ThinkingEffort?
  var subscriptionHost: String? {
    subscription == .oauth ? registration?.endpoint : subscription?.endpoint
  }
  var usesPlan: Bool { subscription != nil || planKey == true }
  static var plans: [Connection] {
    [
      Connection(
        name: "Z.ai GLM Coding Plan", endpoint: "https://api.z.ai/api/coding/paas/v4", planKey: true
      ),
      Connection(
        name: "Zhipu GLM Coding Plan", endpoint: "https://open.bigmodel.cn/api/coding/paas/v4",
        planKey: true),
      Connection(
        name: "Alibaba Cloud Coding Plan",
        endpoint: "https://coding-intl.dashscope.aliyuncs.com/v1", planKey: true),
      Connection(
        name: "DashScope Coding Plan", endpoint: "https://coding.dashscope.aliyuncs.com/v1",
        planKey: true),
      Connection(name: "MiniMax Coding Plan", endpoint: "https://api.minimax.io/v1", planKey: true),
      Connection(name: "Kimi Code", endpoint: "https://api.kimi.com/coding/v1", planKey: true),
      Connection(name: "OpenCode Go", endpoint: "https://opencode.ai/zen/go/v1", planKey: true),
    ]
  }
  var account: String { "profile." + id.uuidString + "." + endpoint }
  var label: String { name.isEmpty ? (base?.host ?? "Provider") : name }
  var available: [String] {
    var seen = Set<String>()
    return ([model] + models).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
      !$0.isEmpty && seen.insert($0).inserted
    }
  }

  static var presets: [Connection] {
    [
      Connection(name: "OpenAI", endpoint: "https://api.openai.com/v1"),
      Connection(name: "Anthropic", endpoint: "https://api.anthropic.com/v1", api: .claude),
      Connection(
        name: "Google Gemini", endpoint: "https://generativelanguage.googleapis.com/v1beta",
        api: .gemini),
      Connection(name: "DeepSeek", endpoint: "https://api.deepseek.com"),
      Connection(name: "OpenRouter", endpoint: "https://openrouter.ai/api/v1"),
      Connection(name: "xAI", endpoint: "https://api.x.ai/v1"),
      Connection(name: "Mistral", endpoint: "https://api.mistral.ai/v1"),
      Connection(name: "Groq", endpoint: "https://api.groq.com/openai/v1"),
      Connection(name: "Perplexity", endpoint: "https://api.perplexity.ai"),
      Connection(name: "Moonshot", endpoint: "https://api.moonshot.ai/v1"),
      Connection(name: "Moonshot China", endpoint: "https://api.moonshot.cn/v1"),
      Connection(name: "Together AI", endpoint: "https://api.together.xyz/v1"),
      Connection(name: "Fireworks AI", endpoint: "https://api.fireworks.ai/inference/v1"),
      Connection(name: "Cerebras", endpoint: "https://api.cerebras.ai/v1"),
      Connection(name: "Hugging Face", endpoint: "https://router.huggingface.co/v1"),
      Connection(name: "Cohere", endpoint: "https://api.cohere.ai/compatibility/v1"),
      Connection(name: "Qwen", endpoint: "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"),
      Connection(name: "DashScope", endpoint: "https://dashscope.aliyuncs.com/compatible-mode/v1"),
      Connection(name: "GitHub Models", endpoint: "https://models.github.ai/inference"),
      Connection(name: "NVIDIA", endpoint: "https://integrate.api.nvidia.com/v1"),
      Connection(name: "Vercel AI Gateway", endpoint: "https://ai-gateway.vercel.sh/v1"),
      Connection(name: "SiliconFlow", endpoint: "https://api.siliconflow.cn/v1"),
      Connection(name: "Z.ai", endpoint: "https://api.z.ai/api/paas/v4"),
      Connection(name: "Zhipu", endpoint: "https://open.bigmodel.cn/api/paas/v4"),
      Connection(name: "MiniMax", endpoint: "https://api.minimax.io/v1"),
      Connection(name: "ModelScope", endpoint: "https://api-inference.modelscope.cn/v1"),
      Connection(name: "BytePlus", endpoint: "https://ark.ap-southeast.bytepluses.com/api/v3"),
      Connection(name: "Volcengine", endpoint: "https://ark.cn-beijing.volces.com/api/v3"),
      Connection(name: "AIHubMix", endpoint: "https://aihubmix.com/v1"),
      Connection(name: "SambaNova", endpoint: "https://api.sambanova.ai/v1"),
      Connection(name: "Ollama Cloud", endpoint: "https://ollama.com/v1"),
      Connection(name: "OpenCode Zen", endpoint: "https://opencode.ai/zen/v1"),
      Connection(),
    ]
  }

  var base: URL? {
    guard let u = URL(string: endpoint), u.scheme?.lowercased() == "https",
      let host = u.host, !host.isEmpty, u.user == nil, u.password == nil,
      u.query == nil, u.fragment == nil
    else { return nil }
    return u
  }

  var url: URL? {
    guard let base, !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    switch api {
    case .chat: return base.appendingPathComponent("chat/completions")
    case .responses: return base.appendingPathComponent("responses")
    case .claude: return base.appendingPathComponent("messages")
    case .gemini:
      guard model.allSatisfy({ $0.isLetter || $0.isNumber || "-._".contains($0) }) else {
        return nil
      }
      return base.appendingPathComponent("models/\(model):streamGenerateContent")
        .appending(queryItems: [URLQueryItem(name: "alt", value: "sse")])
    }
  }

  enum Failure: LocalizedError {
    case invalid, stream, noModels
    var errorDescription: String? {
      switch self {
      case .invalid: "Check the HTTPS base URL and model ID."
      case .stream:
        "The provider returned an error. Check the model, credentials and generation settings."
      case .noModels: "No compatible models returned. Enter a model ID manually."
      }
    }
  }

  func request(key: String, list: Bool = false) throws -> URLRequest {
    if subscription != nil, endpoint != subscriptionHost { throw Failure.invalid }
    guard let target = list ? base?.appendingPathComponent("models") : url else {
      throw Failure.invalid
    }
    let github = endpoint == "https://models.github.ai/inference"
    let address = github && list ? URL(string: "https://models.github.ai/catalog/models")! : target
    var r = URLRequest(url: address, timeoutInterval: list ? 20 : 120)
    if github { r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version") }
    if subscription == .oauth, endpoint == OAuthRegistration.google.endpoint,
      let project = registration?.quotaProject, !project.isEmpty
    {
      r.setValue(project, forHTTPHeaderField: "x-goog-user-project")
    }
    r.httpMethod = list ? "GET" : "POST"
    r.setValue(list ? "application/json" : "text/event-stream", forHTTPHeaderField: "Accept")
    if !list { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    if api == .claude { r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version") }
    if !key.isEmpty && subscription == .oauth {
      r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    } else if !key.isEmpty {
      switch api {
      case .chat, .responses: r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      case .claude: r.setValue(key, forHTTPHeaderField: "x-api-key")
      case .gemini: r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
      }
    }
    return r
  }

  func modelList(_ data: Data) throws -> [String] {
    let raw = try JSONSerialization.jsonObject(with: data)
    let payload = raw as? [String: Any]
    let rows =
      (raw as? [[String: Any]])
      ?? (payload?[api == .gemini ? "models" : "data"] as? [[String: Any]]) ?? []
    let names = rows.compactMap { row -> String? in
      if api == .gemini {
        if let methods = row["supportedGenerationMethods"] as? [String],
          !methods.contains("generateContent")
        {
          return nil
        }
        guard let name = row["name"] as? String else { return nil }
        return name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
      }
      return row["id"] as? String
    }
    let unique = Set(names.filter { !$0.isEmpty }).sorted()
    return unique
  }

  func nextPage(_ data: Data) throws -> URLQueryItem? {
    let page = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    if let token = page?["nextPageToken"] as? String, !token.isEmpty {
      return URLQueryItem(name: "pageToken", value: token)
    }
    if page?["has_more"] as? Bool == true {
      guard let id = page?["last_id"] as? String, !id.isEmpty else { throw Failure.invalid }
      return URLQueryItem(name: "after_id", value: id)
    }
    return nil
  }

  mutating func loadCatalog(_ ids: [String]) throws {
    let all = Set(
      ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    ).sorted()
    guard !all.isEmpty else { throw Failure.noModels }
    let preferred = [
      model, "gpt-4.1-mini", "gpt-4o-mini", "gemini-2.5-flash", "deepseek-chat",
      "claude-sonnet-4-5", "openai/gpt-4.1-mini",
    ]
    let chat = all.filter { id in
      ![
        "embed", "audio", "tts", "image", "realtime", "whisper", "moderation", "rerank", "transcri",
        "video",
      ].contains { id.lowercased().contains($0) }
    }
    let candidates = preferred.filter { all.contains($0) } + chat + all
    var copy = self
    for id in candidates {
      copy.model = id
      if copy.url != nil {
        model = id
        models = all
        return
      }
    }
    throw Failure.noModels
  }

  func body(for messages: [Message], agent: Agent? = nil) throws -> Data {
    typealias Object = [String: Any]
    let system = [instructions, agent?.systemPrompt ?? ""].filter { !$0.isEmpty }.joined(
      separator: "\n\n")
    var rows = [Object]()
    var context = messages.suffix(contextMessages ?? messages.count)
    if api == .claude || api == .gemini {
      while context.first?.fromUser == false { context = context.dropFirst() }
    }
    for m in context {
      let text = m.attributedText
      let role = m.fromUser ? "user" : "assistant"
      let encoded = m.photo?.base64EncodedString()
      var parts = [Object]()
      switch api {
      case .claude:
        if let encoded {
          parts.append([
            "type": "image",
            "source": ["type": "base64", "media_type": "image/jpeg", "data": encoded],
          ])
        }
        parts.append(["type": "text", "text": text])
        rows.append(["role": role, "content": parts])
      case .gemini:
        if let encoded {
          parts.append(["inlineData": ["mimeType": "image/jpeg", "data": encoded]])
        }
        parts.append(["text": text])
        rows.append(["role": m.fromUser ? "user" : "model", "parts": parts])
      case .chat, .responses:
        if let encoded {
          let uri = "data:image/jpeg;base64," + encoded
          if api == .responses {
            parts = [
              ["type": "input_text", "text": text], ["type": "input_image", "image_url": uri],
            ]
          } else {
            parts = [
              ["type": "text", "text": text], ["type": "image_url", "image_url": ["url": uri]],
            ]
          }
          rows.append(["role": role, "content": parts])
        } else {
          rows.append(["role": role, "content": text])
        }
      }
    }
    var result: Object = ["model": model, "stream": true]
    if let temperature { result["temperature"] = temperature }
    switch api {
    case .chat:
      if !system.isEmpty { rows.insert(["role": "system", "content": system], at: 0) }
      if base?.host == "api.openai.com" || base?.host == "openrouter.ai" {
        result["stream_options"] = ["include_usage": true]
      }
      result["messages"] = rows
      if let outputLimit { result["max_tokens"] = outputLimit }
    case .claude:
      if !system.isEmpty { result["system"] = system }
      result["messages"] = rows
      result["max_tokens"] = outputLimit ?? 4096
    case .responses:
      result["input"] = rows
      result["store"] = false
      if !system.isEmpty { result["instructions"] = system }
      if let outputLimit { result["max_output_tokens"] = outputLimit }
      if subscription == .codex {
        result["instructions"] = system
        result["temperature"] = nil
        result["max_output_tokens"] = nil
      }
    case .gemini:
      result = ["contents": rows]
      if !system.isEmpty { result["systemInstruction"] = ["parts": [["text": system]]] }
      var options = Object()
      if let temperature { options["temperature"] = temperature }
      if let outputLimit { options["maxOutputTokens"] = outputLimit }
      if !options.isEmpty { result["generationConfig"] = options }
    }
    if let requestedEffort { applyThinking(requestedEffort, to: &result) }
    return try JSONSerialization.data(withJSONObject: result)
  }

  static func token(_ line: String, api: ProviderAPI = .chat) throws -> String? {
    guard line.hasPrefix("data:") else { return "" }
    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
    if payload == "[DONE]" { return nil }
    typealias Object = [String: Any]
    guard let event = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? Object else {
      throw Failure.stream
    }
    let type = event["type"] as? String
    if event["error"] != nil || type == "error" || type == "response.failed" {
      throw Failure.stream
    }
    switch api {
    case .chat:
      let choice = (event["choices"] as? [Object])?.first
      return (choice?["delta"] as? Object)?["content"] as? String ?? ""
    case .claude:
      if type == "message_stop" { return nil }
      return (event["delta"] as? Object)?["text"] as? String ?? ""
    case .responses:
      if type == "response.completed" { return nil }
      return type == "response.output_text.delta" ? event["delta"] as? String ?? "" : ""
    case .gemini:
      let content = (event["candidates"] as? [Object])?.first?["content"] as? Object
      let parts = content?["parts"] as? [Object] ?? []
      return parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }
        .joined()
    }
  }
}

struct ProviderLibrary: Codable {
  var services: [Connection] = []
  var selected: UUID?
  var active: Connection? { services.first { $0.id == selected } }
}

// Never persist request bodies, credentials, URLs or arbitrary provider text.
struct ProviderIssue: LocalizedError {
  let status: Int
  let code: String
  let stage: String
  let hint: String
  var errorDescription: String? {
    let http = status > 0 ? "HTTP \(status) · " : ""
    return "\(stage) · \(http)\(code)\n\(hint)"
  }
  static func server(_ status: Int, _ data: Data, _ stage: String) -> Self {
    let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let payload = (root?["response"] as? [String: Any]) ?? root
    let error = (payload?["error"] as? [String: Any]) ?? payload
    let diagnostic = ["code", "type", "message", "status"].compactMap { error?[$0] as? String }
      .joined(separator: " ").lowercased()
    let known = [
      "invalid_api_key", "insufficient_quota", "model_not_found", "context_length_exceeded",
      "rate_limit_exceeded", "invalid_request_error", "authentication_error", "permission_denied",
      "resource_exhausted", "overloaded_error", "invalid_grant", "unsupported_parameter",
      "invalid model", "model not found", "invalid api key", "too many requests", "quota exceeded",
    ]
    let code = known.first { diagnostic.contains($0) } ?? "Provider error"
    let hint: String
    switch (status, code) {
    case (_, "context_length_exceeded"): hint = "Reduce conversation length or start a new chat."
    case (_, "insufficient_quota"), (_, "quota exceeded"):
      hint = "Check the provider’s billing and quota."
    case (_, "model_not_found"), (_, "invalid model"), (_, "model not found"):
      hint = "Refresh models and choose an available model ID."
    case (401, _), (_, "authentication_error"), (_, "invalid_api_key"), (_, "invalid api key"),
      (_, "invalid_grant"):
      hint = "Renew sign-in or replace the API key."
    case (403, _): hint = "Check model permissions and account access."
    case (404, _): hint = "Check the base URL, API version and model ID."
    case (429, _), (_, "rate_limit_exceeded"): hint = "Wait for the provider’s rate limit to reset."
    case (500...599, _): hint = "Provider temporarily unavailable. Retry or switch providers."
    default: hint = "Check API type, model and supported request options."
    }
    return Self(status: status, code: code, stage: stage, hint: hint)
  }
  static func describe(_ error: Error) -> String {
    switch error {
    case let issue as ProviderIssue: return issue.localizedDescription
    case ChatFailure.response(let n):
      return server(n, Data(), "Authorization or request").localizedDescription
    case let e as URLError:
      let reason: String
      switch e.code {
      case .timedOut: reason = "Timeout. Check latency or retry."
      case .cannotFindHost, .dnsLookupFailed:
        reason = "DNS lookup failed. Verify the provider hostname."
      case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot:
        reason = "TLS verification failed. Check the server certificate and device clock."
      case .notConnectedToInternet: reason = "Offline. Check Wi-Fi or cellular access."
      default: reason = "Transport failed. Check the connection and endpoint."
      }
      return "Network \(e.errorCode) · \(reason)"
    case ChatFailure.empty:
      return "Response · No text received. Verify model and streaming support."
    case ChatFailure.key: return "Credentials · Could not access Keychain."
    case Connection.Failure.stream: return "Stream · Invalid response. Check the provider API type."
    case Connection.Failure.invalid: return "Endpoint · Check the HTTPS URL and model ID."
    default:
      return "Request failed · \(String(describing:type(of:error))) (\((error as NSError).code))"
    }
  }
}
struct DiagnosticEntry: Identifiable, Codable, Equatable {
  var id = UUID()
  var time = Date()
  let provider: UUID
  let api: String
  let message: String
  var report: String {
    "\(time.ISO8601Format()) · \(api) · \(provider.uuidString.prefix(8))\n\(message)"
  }
}

enum ThinkingEffort: String, CaseIterable, Codable {
  case auto, low, medium, high
}

extension Connection {
  var efforts: [ThinkingEffort] {
    let id = model.lowercased()
    if api == .gemini {
      if id.contains("gemini-3") && id.contains("pro") { return [.auto, .low, .high] }
      if !id.contains("gemini-2.5") && !id.contains("gemini-3") { return [.auto] }
    }
    if api == .claude && !id.contains("4-6") && !id.contains("4-7") && !id.contains("4.6")
      && !id.contains("4.7")
    {
      return [.auto]
    }
    if base?.host == "api.openai.com" && !isReasoningModel { return [.auto] }
    return ThinkingEffort.allCases
  }
  private var isReasoningModel: Bool {
    let id = model.lowercased()
    return ["gpt-5", "o3", "o4"].contains(where: id.hasPrefix) && !id.contains("chat-latest")
  }
  func applyThinking(_ choice: ThinkingEffort, to body: inout [String: Any]) {
    let selected = efforts.contains(choice) && choice != .auto
    switch api {
    case .responses:
      var config = [String: String]()
      if selected { config["effort"] = choice.rawValue }
      if isReasoningModel || selected || subscription == .codex { config["summary"] = "auto" }
      if !config.isEmpty { body["reasoning"] = config }
    case .chat:
      if selected { body["reasoning_effort"] = choice.rawValue }
    case .gemini:
      guard efforts.count > 1 else { return }
      var options = body["generationConfig"] as? [String: Any] ?? [:]
      var thinking: [String: Any] = ["includeThoughts": true]
      if selected {
        if model.lowercased().contains("gemini-3") {
          thinking["thinkingLevel"] = choice.rawValue.uppercased()
        } else {
          thinking["thinkingBudget"] = choice == .low ? 1024 : choice == .medium ? 4096 : 8192
        }
      }
      options["thinkingConfig"] = thinking
      body["generationConfig"] = options
    case .claude:
      if selected {
        body["thinking"] = ["type": "adaptive"]
        body["output_config"] = ["effort": choice.rawValue]
        body.removeValue(forKey: "temperature")
      }
    }
  }
}
