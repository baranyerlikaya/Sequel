import SwiftUI

typealias JSONObject = [String: Any]

struct Tool: Identifiable {
  let id: String
  let description: String
  let schema: String
  init?(_ object: JSONObject) {
    guard let name = object["name"] as? String, let schema = object["inputSchema"] as? JSONObject,
      let data = try? JSONSerialization.data(
        withJSONObject: schema, options: [.prettyPrinted, .sortedKeys])
    else { return nil }
    id = name
    description = object["description"] as? String ?? ""
    self.schema = String(decoding: data, as: UTF8.self)
  }
}

final class MCPClient {
  let server: MCPServer
  private var sessionID: String?
  private var version = "2025-06-18"
  private let session = URLSession(
    configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
  init(_ server: MCPServer) { self.server = server }
  deinit { session.invalidateAndCancel() }
  private func send(_ method: String, params: JSONObject, notification: Bool = false) async throws
    -> JSONObject
  {
    guard let url = Connection(endpoint: server.endpoint).base else { throw FeatureIssue.invalid }
    let id = UUID().uuidString
    var request = URLRequest(url: url, timeoutInterval: 60)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
    if method != "initialize" {
      request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version")
    }
    let key = try Keychain.read(server.account)
    if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
    var body: JSONObject = ["jsonrpc": "2.0", "method": method, "params": params]
    if !notification { body["id"] = id }
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (bytes, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw FeatureIssue.invalid }
    guard (200..<300).contains(http.statusCode) else { throw ChatFailure.response(http.statusCode) }
    if method == "initialize" { sessionID = http.value(forHTTPHeaderField: "Mcp-Session-Id") }
    if notification { return [:] }
    func result(_ data: Data) throws -> JSONObject? {
      guard let obj = try JSONSerialization.jsonObject(with: data) as? JSONObject,
        obj["id"] as? String == id
      else { return nil }
      guard let value = obj["result"] as? JSONObject else { throw Connection.Failure.stream }
      return value
    }
    var data = Data()
    let stream = http.mimeType == "text/event-stream"
    for try await line in bytes.lines {
      try Task.checkCancellation()
      if stream && !line.hasPrefix("data:") { continue }
      data.append(contentsOf: line.dropFirst(stream ? 5 : 0).utf8)
      guard data.count <= 2_000_000 else { throw FeatureIssue.invalid }
      if stream, (try? JSONSerialization.jsonObject(with: data)) != nil {
        if let value = try result(data) { return value }
        data.removeAll()
      }
    }
    guard let value = try result(data) else { throw FeatureIssue.invalid }
    return value
  }
  func discover() async throws -> [Tool] {
    let info = try await send(
      "initialize",
      params: [
        "protocolVersion": version, "capabilities": JSONObject(),
        "clientInfo": ["name": "Sequel", "version": "2.1"],
      ])
    guard let v = info["protocolVersion"] as? String,
      ["2025-03-26", "2025-06-18", "2025-11-25"].contains(v)
    else { throw FeatureIssue.invalid }
    version = v
    _ = try await send("notifications/initialized", params: [:], notification: true)
    var tools = [Tool]()
    var params = JSONObject()
    for _ in 0..<20 {
      let page = try await send("tools/list", params: params)
      let list = page["tools"] as? [JSONObject] ?? []
      tools += list.compactMap(Tool.init)
      guard let cursor = page["nextCursor"] as? String, !cursor.isEmpty else { break }
      params["cursor"] = cursor
    }
    return tools
  }
  func call(_ tool: Tool, arguments: String, rejectFailure: Bool = false) async throws -> String {
    guard let json = try JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? JSONObject
    else { throw FeatureIssue.invalid }
    let result = try await send("tools/call", params: ["name": tool.id, "arguments": json])
    if rejectFailure && result["isError"] as? Bool == true { throw FeatureIssue.unavailable }
    let content = result["content"] as? [JSONObject] ?? []
    let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    if text.isEmpty {
      return String(
        decoding: try JSONSerialization.data(withJSONObject: result, options: .prettyPrinted),
        as: UTF8.self)
    }
    return (result["isError"] as? Bool == true ? "Tool error\n" : "") + text
  }
}

struct MCPPage: View {
  let store: Workspace
  var close: (() -> Void)? = nil
  @State private var editor: MCPServer?
  private var selected: Set<UUID> { Set(store.participants.flatMap { $0.style?.toolIDs ?? [] }) }
  var body: some View {
    List {
      Section {
        ForEach(
          store.library.servers.sorted { selected.contains($0.id) && !selected.contains($1.id) }
        ) { server in
          NavigationLink {
            ToolList(server: server) { text in
              store.draft += (store.draft.isEmpty ? "" : "\n\n") + text
              close?()
            }
          } label: {
            VStack(alignment: .leading, spacing: 5) {
              Label(
                server.name,
                systemImage: selected.contains(server.id) ? "person.crop.circle" : "server.rack")
              Text(server.endpoint).font(.caption).foregroundStyle(.secondary)
            }
          }.swipeActions {
            Button("Delete", role: .destructive) {
              if store.update({ $0.servers.removeAll { $0.id == server.id } }) {
                do { try Keychain.save("", for: server.account) } catch {
                  store.error = error.localizedDescription
                }
              }
            }
            Button("Edit") { editor = server }
          }
        }
        Button("Add server", systemImage: "plus") { editor = MCPServer() }
      } footer: {
        Text(
          "Use a trusted Streamable HTTP server. Assigned agent servers appear first. Tool calls require your approval. Review the result before adding it to a draft."
        )
      }
    }.navigationTitle("MCP servers")
      .sequelSheet(item: $editor) { item in ServerEditor(store: store, server: item) }
  }
}

private struct ServerEditor: View {
  let store: Workspace
  @State var server: MCPServer
  @State private var token = ""
  @State private var error = ""
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        TextField("Name", text: $server.name)
        TextField("https://host/mcp", text: $server.endpoint).keyboardType(.URL)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        SecureField("Bearer token (optional)", text: $token)
        if !error.isEmpty { Text(error) }
      }.navigationTitle("MCP server")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              do {
                let old = store.library.servers.first { $0.id == server.id }
                try Keychain.save(token, for: server.account)
                try store.change {
                  $0.servers.removeAll { $0.id == server.id }
                  $0.servers.append(server)
                }
                if let old, old.account != server.account {
                  try Keychain.save("", for: old.account)
                }
                dismiss()
              } catch { self.error = error.localizedDescription }
            }.disabled(server.name.isEmpty || Connection(endpoint: server.endpoint).base == nil)
          }
        }
        .onAppear { token = (try? Keychain.read(server.account)) ?? "" }
        .onChange(of: server.endpoint) { _, _ in token = "" }
    }
  }
}

private struct ToolList: View {
  let server: MCPServer
  let insert: (String) -> Void
  @State private var client: MCPClient?
  @State private var tools: [Tool] = []
  @State private var issue = ""
  @State private var loading = false
  var body: some View {
    List {
      if loading { ProgressView("Connecting…") }
      if !issue.isEmpty { Text(issue) }
      if let client {
        ForEach(tools) { tool in
          NavigationLink(tool.id) { ToolForm(client: client, tool: tool, insert: insert) }
        }
      }
    }.navigationTitle(server.name)
      .task { await load() }.refreshable { await load() }
  }
  private func load() async {
    guard !loading else { return }
    loading = true
    issue = ""
    tools = []
    defer { loading = false }
    let next = MCPClient(server)
    do {
      tools = try await next.discover()
      client = next
      if tools.isEmpty { issue = "No tools available." }
    } catch { issue = error.localizedDescription }
  }
}
private struct ToolForm: View {
  let client: MCPClient
  let tool: Tool
  let insert: (String) -> Void
  @State private var args = "{}"
  @State private var output = ""
  @State private var issue = ""
  @State private var running = false
  @State private var confirm = false
  @State private var added = false
  var body: some View {
    Form {
      Text(tool.description)
      DisclosureGroup("Input schema") {
        Text(tool.schema).font(.caption.monospaced()).textSelection(.enabled)
      }
      Section("JSON arguments") {
        TextEditor(text: $args).font(.body.monospaced()).textInputAutocapitalization(.never)
          .autocorrectionDisabled().frame(minHeight: 120)
        Button(running ? "Running…" : "Run tool") { confirm = true }.disabled(running)
        if !issue.isEmpty { Text(issue) }
      }
      if !output.isEmpty {
        Section("Result") {
          Text(output).textSelection(.enabled)
          Button(added ? "Added to draft" : "Add to draft") {
            added = true
            insert(output)
          }.disabled(added)
        }
      }
    }.navigationTitle(tool.id)
      .confirmationDialog(
        "Send arguments to " + client.server.endpoint + "? This may change external data.",
        isPresented: $confirm, titleVisibility: .visible
      ) {
        Button("Run " + tool.id) {
          running = true
          issue = ""
          output = ""
          added = false
          Task {
            defer { running = false }
            do { output = try await client.call(tool, arguments: args) } catch {
              issue = error.localizedDescription
            }
          }
        }
      }
  }
}
