import AuthenticationServices
import CryptoKit
import SwiftUI

private typealias Object = [String: Any]
private struct Pass: Codable {
  let access: String
  let refresh: String?
  let expiry: Date
  let device: String
  init(_ data: Object, device: String, previous: String? = nil, permanent: Bool = false) throws {
    guard let access = data["access_token"] as? String, !access.isEmpty else {
      throw FeatureIssue.unavailable
    }
    self.access = access
    self.device = device
    refresh = data["refresh_token"] as? String ?? previous
    expiry =
      permanent && data["expires_in"] == nil
      ? .distantFuture : Date().addingTimeInterval(data["expires_in"] as? Double ?? 3600)
  }
  var encoded: String {
    get throws { String(decoding: try JSONEncoder().encode(self), as: UTF8.self) }
  }
  // This optional identifier is only a routing hint for the issuing host.
  var account: String? {
    let parts = access.split(separator: ".")
    guard parts.count == 3 else { return nil }
    var part = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    while part.count % 4 != 0 { part += "=" }
    guard let data = Data(base64Encoded: part),
      let payload = try? JSONSerialization.jsonObject(with: data) as? Object,
      let auth = payload["https://api.openai.com/auth"] as? Object
    else { return nil }
    return auth["chatgpt_account_id"] as? String
  }
}

private struct DeviceFlow {
  static func identify(_ request: inout URLRequest, device: String, kind: Subscription) {
    request.setValue("Sequel/2.1", forHTTPHeaderField: "User-Agent")
    if kind == .kimi {
      request.setValue(device, forHTTPHeaderField: "X-Msh-Device-Id")
      request.setValue("Sequel", forHTTPHeaderField: "X-Msh-Device-Name")
      request.setValue("iOS", forHTTPHeaderField: "X-Msh-Device-Model")
    }
  }
  static func read(_ request: URLRequest, poll: Bool = false) async throws -> Object {
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw ChatFailure.connection }
    let value = (try? JSONSerialization.jsonObject(with: data) as? Object) ?? [:]
    if poll {
      if request.url?.host == "auth.openai.com" && [403, 404].contains(http.statusCode) {
        return [:]
      }
      if let error = value["error"] as? String,
        ["slow_down", "authorization_pending"].contains(error)
      {
        return value
      }
    }
    guard (200..<300).contains(http.statusCode) else { throw ChatFailure.response(http.statusCode) }
    return value
  }

  let kind: Subscription
  var device = UUID().uuidString.replacingOccurrences(of: "-", with: "")
  func post(_ url: String, _ fields: [String: String], json: Bool = false, poll: Bool = false)
    async throws -> Object
  {
    var request = URLRequest(url: URL(string: url)!, timeoutInterval: 25)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    Self.identify(&request, device: device, kind: kind)
    request.setValue(
      json ? "application/json" : "application/x-www-form-urlencoded",
      forHTTPHeaderField: "Content-Type")
    if json {
      request.httpBody = try JSONSerialization.data(withJSONObject: fields)
    } else {
      let parts = fields.map { key, value in
        key + "=" + (value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
      }
      request.httpBody = Data(parts.joined(separator: "&").utf8)
    }
    return try await Self.read(request, poll: poll)
  }
  func signIn(prompt: @escaping @MainActor (String, URL) -> Void) async throws -> Pass {
    let codex = kind == .codex
    let base = "https://auth.openai.com/api/accounts/deviceauth/"
    guard kind != .oauth else { throw FeatureIssue.invalid }
    let grok = kind == .grok
    let deviceURL =
      grok
      ? "https://auth.x.ai/oauth2/device/code"
      : "https://auth.kimi.com/api/oauth/device_authorization"
    var fields = ["client_id": kind.client]
    if grok { fields["scope"] = "openid profile offline_access grok-cli:access api:access" }
    let start = try await post(codex ? base + "usercode" : deviceURL, fields, json: codex)
    guard let code = start["user_code"] as? String,
      let id = start[codex ? "device_auth_id" : "device_code"] as? String,
      let url = URL(
        string: codex
          ? "https://auth.openai.com/codex/device"
          : ((start["verification_uri_complete"] ?? start["verification_uri"]) as? String ?? "")),
      url.scheme == "https", let host = url.host,
      url.user == nil, url.password == nil,
      codex
        ? host == "auth.openai.com"
        : grok
          ? ["auth.x.ai", "accounts.x.ai", "grok.com", "x.ai", "auth.grok.com"].contains(host)
          : host == "kimi.com" || host.hasSuffix(".kimi.com")
    else { throw FeatureIssue.invalid }
    await prompt(code, url)
    var seconds = min(60, max(5, Int(String(describing: start["interval"] ?? 5)) ?? 5))
    let until = Date().addingTimeInterval(min(900, start["expires_in"] as? Double ?? 900))
    while Date() < until {
      try await Task.sleep(for: .seconds(seconds))
      let data = try await post(
        codex ? base + "token" : kind.tokenURL,
        codex
          ? ["device_auth_id": id, "user_code": code]
          : [
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code", "client_id": kind.client,
            "device_code": id,
          ], json: codex, poll: true)
      if data.isEmpty || data["error"] as? String == "authorization_pending" { continue }
      if data["error"] as? String == "slow_down" {
        seconds += 5
        continue
      }
      if !codex { return try Pass(data, device: device) }
      guard let authorization = data["authorization_code"] as? String,
        let verifier = data["code_verifier"] as? String
      else { throw FeatureIssue.invalid }
      let payload = try await post(
        kind.tokenURL,
        [
          "client_id": kind.client, "grant_type": "authorization_code", "code": authorization,
          "code_verifier": verifier, "redirect_uri": "https://auth.openai.com/deviceauth/callback",
        ])
      return try Pass(payload, device: device)
    }
    throw URLError(.timedOut)
  }
}

actor AccountSession {
  static let shared = AccountSession()
  private var ongoing = [String: Task<Pass, Error>]()
  private func access(_ service: Connection, _ kind: Subscription) async throws -> Pass {
    guard service.endpoint == service.subscriptionHost else { throw FeatureIssue.restricted }
    let key = service.account
    if let pending = ongoing[key] { return try await pending.value }
    let old = try Keychain.read(key)
    let pass = try JSONDecoder().decode(Pass.self, from: Data(old.utf8))
    guard pass.expiry.timeIntervalSinceNow < 90 else { return pass }
    guard let refresh = pass.refresh else { throw FeatureIssue.unavailable }
    let task = Task {
      let data = try await DeviceFlow(kind: kind, device: pass.device).post(
        service.registration?.token ?? kind.tokenURL,
        [
          "grant_type": "refresh_token", "client_id": service.registration?.client ?? kind.client,
          "refresh_token": refresh,
        ])
      let next = try Pass(data, device: pass.device, previous: refresh)
      guard try Keychain.read(key) == old else { throw FeatureIssue.unavailable }
      try Keychain.save(next.encoded, for: key)
      return next
    }
    ongoing[key] = task
    defer { ongoing[key] = nil }
    return try await task.value
  }
  func request(_ service: Connection, list: Bool = false) async throws -> URLRequest {
    guard let kind = service.subscription else {
      return try service.request(key: Keychain.read(service.account), list: list)
    }
    let pass = try await access(service, kind)
    var request = try service.request(key: pass.access, list: list)
    DeviceFlow.identify(&request, device: pass.device, kind: kind)
    if kind == .grok { request.setValue("xai-grok-cli", forHTTPHeaderField: "X-XAI-Token-Auth") }
    if kind == .codex {
      request.setValue(pass.account, forHTTPHeaderField: "chatgpt-account-id")
      request.setValue("sequel", forHTTPHeaderField: "originator")
      request.setValue("0.169.0", forHTTPHeaderField: "version")
      if list {
        request.url = service.base?.appendingPathComponent("models").appending(queryItems: [
          URLQueryItem(name: "client_version", value: "0.169.0")
        ])
      }
    }
    return request
  }
  func models(_ service: Connection) async throws -> [String] {
    if service.subscription == .oauth {
      let pass = try await access(service, .oauth)
      return try await Reply.discover(service, key: pass.access)
    }
    let data = try await DeviceFlow.read(request(service, list: true))
    let rows = (data["models"] ?? data["data"]) as? [Object] ?? []
    let ids = rows.compactMap { ($0["slug"] ?? $0["id"]) as? String }
    guard !ids.isEmpty else { throw Connection.Failure.noModels }
    return Array(Set(ids)).sorted()
  }
  func quota(_ service: Connection) async throws -> String {
    var r = try await request(service, list: true)
    if service.subscription == .codex {
      r.url = URL(string: "https://chatgpt.com/backend-api/wham/usage")
      let data = try await DeviceFlow.read(r)
      guard let limits = data["rate_limit"] as? Object else { throw FeatureIssue.unavailable }
      let lines = ["primary_window", "secondary_window"].compactMap { key -> String? in
        guard let window = limits[key] as? Object, let used = window["used_percent"] as? Double
        else { return nil }
        var line =
          (key == "primary_window" ? "Primary" : "Secondary") + " · " + used.formatted() + "% used"
        if let time = window["reset_at"] as? Double {
          line += " · resets " + Date(timeIntervalSince1970: time).formatted()
        }
        return line
      }
      return lines.isEmpty ? "No usage reported" : lines.joined(separator: "\n")
    }
    r.url = service.base?.appendingPathComponent("usages")
    let data = try await DeviceFlow.read(r)
    guard let row = data["usage"] as? Object, let total = row["limit"] as? Double else {
      throw FeatureIssue.unavailable
    }
    let used = row["used"] as? Double ?? total - (row["remaining"] as? Double ?? total)
    return used.formatted() + " / " + total.formatted() + " used this week"
  }
}

struct Accounts: View {
  let store: Workspace
  @State private var editing: Connection?
  @State private var plans = Connection.plans
  @State private var providers = Connection.presets
  @State private var query = ""
  private func matches(_ label: String) -> Bool {
    query.isEmpty || label.localizedCaseInsensitiveContains(query)
  }
  var body: some View {
    List {
      let connected = store.providers.services.filter { $0.usesPlan && matches($0.label) }
      if !connected.isEmpty {
        Section("Connected") {
          ForEach(connected) { service in
            if service.subscription != nil {
              NavigationLink {
                AccountDetail(store: store, service: service)
              } label: {
                LabeledContent(service.label, value: service.model)
              }
            } else {
              Button(service.label) { editing = service }
            }
          }
        }
      }
      ProviderSignIns(store: store, query: query)
      Section {
        ForEach(plans.filter { matches($0.label) }) { service in
          Button(service.label, systemImage: "key") {
            var new = service
            new.id = UUID()
            editing = new
          }
        }
        Button("Other plan endpoint", systemImage: "plus") { editing = Connection(planKey: true) }
      } header: {
        Text("Coding plans")
      } footer: {
        Text(
          "Use the plan key and region supplied by your provider. Consumer chat subscriptions may exclude API access."
        )
      }
      Section("Separately billed API access") {
        ForEach(providers.filter { matches($0.label) }) { service in
          Button(service.name.isEmpty ? "Custom API" : service.name, systemImage: "server.rack") {
            var new = service
            new.id = UUID()
            editing = new
          }
        }
      }
    }.navigationTitle("Subscriptions").searchable(text: $query, prompt: "Find provider or plan")
      .sequelSheet(item: $editing) { service in
        NavigationStack { ProviderEditor(store: store, service: service) }
      }
  }
}
private enum LoginMode: String, CaseIterable {
  case google = "Google Gemini"
  case github = "GitHub Models"
  case hugging = "Hugging Face"
  case custom = "Registered OAuth app"
  var registration: OAuthRegistration {
    switch self {
    case .google: return .google
    case .github:
      return OAuthRegistration(
        authorization: "https://github.com/login/device/code",
        token: "https://github.com/login/oauth/access_token", scopes: "models:read",
        endpoint: "https://models.github.ai/inference")
    case .hugging:
      return OAuthRegistration(
        authorization: "https://huggingface.co/oauth/device",
        token: "https://huggingface.co/oauth/token", scopes: "inference-api",
        endpoint: "https://router.huggingface.co/v1")
    case .custom: return OAuthRegistration()
    }
  }
}

struct ProviderSignIns: View {
  let store: Workspace
  let query: String
  @State private var signing: Subscription?
  private func matches(_ label: String) -> Bool {
    query.isEmpty || (label + " OAuth").localizedCaseInsensitiveContains(query)
  }
  var body: some View {
    Section("OAuth sign-in") {
      ForEach(LoginMode.allCases.filter { matches($0.rawValue) }, id: \.self) { mode in
        NavigationLink(mode.rawValue) { RegisteredSignIn(store: store, mode: mode) }
      }
      ForEach(Subscription.allCases.filter { $0 != .oauth && matches($0.rawValue) }) { kind in
        Button(kind.rawValue, systemImage: "person.crop.circle") { signing = kind }
      }
    }.sequelSheet(item: $signing) { kind in SignIn(store: store, kind: kind) }
  }
}
private struct SignIn: View {
  let store: Workspace
  let kind: Subscription
  @Environment(\.dismiss) private var dismiss
  @State private var code = ""
  @State private var address: URL?
  @State private var issue = ""
  var body: some View {
    NavigationStack {
      VStack(spacing: 22) {
        if !issue.isEmpty {
          Text(issue)
        } else if let address {
          Text("Enter this code only on your provider’s sign-in page. Return here after approval.")
            .foregroundStyle(.secondary)
          Text(code).font(.title.monospaced().bold()).textSelection(.enabled)
          Link("Open " + (address.host ?? "provider"), destination: address).buttonStyle(
            MetalPress())
          ProgressView("Waiting for approval")
        } else {
          ProgressView("Requesting a code")
        }
      }.multilineTextAlignment(.center).padding(28)
        .navigationTitle(kind.rawValue).toolbar { Button("Close") { dismiss() } }
        .task {
          do {
            let pass = try await DeviceFlow(kind: kind).signIn { value, url in
              code = value
              address = url
            }
            try Task.checkCancellation()
            let service = Connection(
              name: kind.rawValue, endpoint: kind.endpoint,
              model: kind == .codex ? "gpt-5.4" : kind == .grok ? "grok-4" : "kimi-for-coding",
              api: kind == .codex ? .responses : .chat, subscription: kind)
            try store.configure(service, key: pass.encoded)
            if let ids = try? await AccountSession.shared.models(service), !Task.isCancelled {
              try? store.catalog(
                service, ids: ids, select: ids.contains(service.model) ? nil : ids.first)
            }
            dismiss()
          } catch { issue = error.localizedDescription }
        }
    }
  }
}
private struct AccountDetail: View {
  let store: Workspace
  @State var service: Connection
  @State private var picking = false
  @State private var message = ""
  @State private var removing = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    Form {
      Section("Model") {
        Button {
          picking = true
        } label: {
          LabeledContent(
            "Choose model",
            value: store.providers.services.first(where: { $0.id == service.id })?.model
              ?? service.model)
        }
      }.sequelSheet(isPresented: $picking) {
        ModelPicker(store: store, providerID: service.id).halfPage()
      }
      if service.subscription == .kimi || service.subscription == .codex {
        Button("Check plan usage") {
          Task {
            do { message = try await AccountSession.shared.quota(service) } catch {
              message = error.localizedDescription
            }
          }
        }
      }
      if !message.isEmpty { Text(message) }
      Button("Disconnect", role: .destructive) { removing = true }
    }.navigationTitle(service.label)
      .confirmationDialog(
        "Remove this sign-in from Sequel?", isPresented: $removing, titleVisibility: .visible
      ) {
        Button("Disconnect", role: .destructive) {
          do {
            try store.remove(service)
            dismiss()
          } catch { message = error.localizedDescription }
        }
      }
  }
}

@MainActor
private final class LoginBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
  var session: ASWebAuthenticationSession?
  private let window: UIWindow
  init(window: UIWindow) { self.window = window }
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    window
  }
  func start(_ url: URL, scheme: String) async throws -> URL {
    defer { session = nil }
    return try await withCheckedThrowingContinuation { continuation in
      let browser = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) {
        response, error in
        if let response {
          continuation.resume(returning: response)
        } else {
          continuation.resume(throwing: error ?? FeatureIssue.invalid)
        }
      }
      browser.prefersEphemeralWebBrowserSession = true
      browser.presentationContextProvider = self
      session = browser
      if !browser.start() { continuation.resume(throwing: FeatureIssue.unavailable) }
    }
  }
}

private struct RegisteredSignIn: View {
  let store: Workspace
  @Environment(\.dismiss) private var dismiss
  @State private var config = OAuthRegistration()
  @State private var profile = Connection(subscription: .oauth)
  @State private var busy = false
  @State private var issue = ""
  let mode: LoginMode
  @State private var project = ""
  @State private var pending: (Connection, Pass)?
  @State private var code = ""
  @State private var address: URL?
  @State private var job: Task<Void, Never>?
  init(store: Workspace, mode: LoginMode) {
    self.store = store
    self.mode = mode
    _config = State(initialValue: mode.registration)
    _profile = State(
      initialValue: Connection(
        name: mode == .custom ? "" : mode.rawValue, api: mode == .google ? .gemini : .chat,
        subscription: .oauth))
  }
  var redirect: String { mode == .google ? config.googleRedirect ?? "" : "sequel://oauth/callback" }
  var ready: Bool {
    config.valid
      && (mode != .google
        || (!redirect.isEmpty && !project.isEmpty
          && project.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }))
  }
  var body: some View {
    Form {
      Section {
        if mode == .custom {
          TextField("Account label", text: $profile.name)
          TextField("API base URL", text: $config.endpoint).keyboardType(.URL)
          Picker("Protocol", selection: $profile.api) {
            ForEach(ProviderAPI.allCases, id: \.self) { Text($0.rawValue) }
          }
          TextField("Authorization URL", text: $config.authorization).keyboardType(.URL)
          TextField("Token URL", text: $config.token).keyboardType(.URL)
          TextField("Scopes", text: $config.scopes)
        }
        TextField(
          mode == .google ? "Google iOS client ID" : "Public client ID", text: $config.client)
        if mode == .google {
          TextField("Google Cloud project ID", text: $project)
          LabeledContent(
            "Bundle ID", value: Bundle.main.bundleIdentifier ?? "app.sequel.nativechat"
          ).textSelection(.enabled)
          Link(
            "Google Cloud credentials",
            destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
        }
        if (mode == .google || mode == .custom) && !redirect.isEmpty {
          Text(redirect).textSelection(.enabled).font(.caption)
        }
      } footer: {
        switch mode {
        case .google:
          Text(
            "Use an iOS OAuth client for the displayed bundle ID. Enable the Generative Language API and custom URL scheme in Google Cloud. Google Cloud permissions and API billing apply separately from the Gemini app."
          )
        case .custom:
          Text(
            "Register this callback for a public PKCE client. Use only trusted endpoints. The API host receives the access token."
          )
        default:
          Text(
            "Use a public OAuth client with device flow enabled and permission for " + config.scopes
              + ".")
        }
      }.disabled(busy)
      if let address {
        Text(code).font(.title.monospaced()).textSelection(.enabled)
        Link("Enter code at " + (address.host ?? mode.rawValue), destination: address)
      }
      if busy {
        ProgressView(address == nil ? "Connecting…" : "Waiting for approval")
      } else {
        Button(mode == .google ? "Sign in with Google" : "Sign in") {
          job = Task { await connect() }
        }.disabled(!ready)
      }
      if !issue.isEmpty { Text(issue) }
      if let pending, !busy {
        Button("Save without models") {
          do {
            try store.configure(pending.0, key: pending.1.encoded, activate: false)
            dismiss()
          } catch { issue = error.localizedDescription }
        }
        Text("This provider stays inactive until you refresh or add an ID in Models.").font(
          .footnote)
      }
    }.onChange(of: config) { pending = nil }.onChange(of: project) { pending = nil }.onChange(
      of: profile
    ) { pending = nil }.textInputAutocapitalization(.never).autocorrectionDisabled()
      .navigationTitle(mode.rawValue)
      .onDisappear { job?.cancel() }
  }

  private func devicePass(_ flow: DeviceFlow) async throws -> Pass {
    let start = try await flow.post(
      config.authorization, ["client_id": config.client, "scope": config.scopes])
    guard let id = start["device_code"] as? String, let value = start["user_code"] as? String,
      let uri = start["verification_uri"] as? String, let url = URL(string: uri),
      url.scheme == "https", url.host == URL(string: config.authorization)?.host
    else { throw FeatureIssue.invalid }
    code = value
    address = url
    defer {
      address = nil
      code = ""
    }
    var delay = max(5, min(60, start["interval"] as? Int ?? 5))
    let limit = Date().addingTimeInterval(min(900, start["expires_in"] as? Double ?? 900))
    while Date() < limit {
      try await Task.sleep(for: .seconds(delay))
      let response = try await flow.post(
        config.token,
        [
          "client_id": config.client, "device_code": id,
          "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        ], poll: true)
      if response["error"] as? String == "authorization_pending" { continue }
      if response["error"] as? String == "slow_down" {
        delay += 5
        continue
      }
      return try Pass(response, device: flow.device, permanent: mode == .github)
    }
    throw URLError(.timedOut)
  }
  func connect() async {
    guard !busy && ready else { return }
    pending = nil
    busy = true
    issue = ""
    defer { busy = false }
    do {
      let flow = DeviceFlow(kind: .oauth)
      if mode == .google { config.quotaProject = project }
      let pass: Pass
      if mode == .github || mode == .hugging {
        pass = try await devicePass(flow)
      } else {
        pass = try await browserPass(flow)
      }
      try Task.checkCancellation()
      profile.registration = config
      profile.endpoint = config.endpoint
      var service = profile
      do {
        let ids = try await Reply.discover(service, key: pass.access)
        try Task.checkCancellation()
        try service.loadCatalog(ids)
      } catch {
        if !Task.isCancelled { pending = (profile, pass) }
        throw error
      }
      try store.configure(service, key: pass.encoded)
      dismiss()
    } catch { if !Task.isCancelled { issue = error.localizedDescription } }
  }

  private func browserPass(_ flow: DeviceFlow) async throws -> Pass {
    guard
      let window = UIApplication.shared.connectedScenes.compactMap({
        ($0 as? UIWindowScene)?.keyWindow
      }).first,
      var parts = URLComponents(string: config.authorization), config.valid
    else { throw FeatureIssue.invalid }
    let verifier = UUID().uuidString + UUID().uuidString
    let state = UUID().uuidString
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
      .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
    var parameters = [
      "client_id": config.client, "redirect_uri": redirect, "scope": config.scopes,
      "response_type": "code", "state": state, "code_challenge": challenge,
      "code_challenge_method": "S256",
    ]
    if mode == .google { parameters["prompt"] = "consent" }
    parts.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let url = parts.url else { throw FeatureIssue.invalid }
    guard let callback = URL(string: redirect), let scheme = callback.scheme else {
      throw FeatureIssue.invalid
    }
    let result = try await LoginBrowser(window: window).start(url, scheme: scheme)
    guard result.scheme == scheme, result.host == callback.host, result.path == callback.path,
      let query = URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems,
      query.first(where: { $0.name == "state" })?.value == state,
      let code = query.first(where: { $0.name == "code" })?.value
    else { throw FeatureIssue.invalid }
    let data = try await flow.post(
      config.token,
      [
        "grant_type": "authorization_code", "client_id": config.client, "code": code,
        "redirect_uri": redirect, "code_verifier": verifier,
      ])
    return try Pass(data, device: flow.device)
  }
}
