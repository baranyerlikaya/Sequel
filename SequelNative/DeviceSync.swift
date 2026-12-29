import CloudKit
import SwiftUI

@Observable @MainActor final class DeviceSync {
  static let shared = DeviceSync()
  private(set) var relayEnabled = UserDefaults.standard.bool(forKey: "relay.enabled")
  #if !SWIFT_PACKAGE && !SEQUEL_UNSIGNED
    private(set) var cloudEnabled = UserDefaults.standard.bool(forKey: "cloud.enabled")
  #else
    private(set) var cloudEnabled = false
  #endif
  var enabled: Bool { relayEnabled || cloudEnabled }
  private var relay: RelayExchange?
  private var revision = -1
  private var prefs = [String: Double]()
  private(set) var missing = false
  private(set) var status = ""
  private(set) var working = false
  private var requested = true
  private var operation: Task<Void, Error>?
  private var running = false
  private init() {}

  func setEnabled(_ value: Bool) {
    cloudEnabled = value
    if value {
      relayEnabled = false
      UserDefaults.standard.set(false, forKey: "relay.enabled")
      relay = nil
    }
    revision = -1
    UserDefaults.standard.set(value, forKey: "cloud.enabled")
    operation?.cancel()
    AppSession.refresh(AppSession.store.library.tasks)
    status = ""
    requested = true
  }
  func setRelay(_ config: RelayConfig?) throws {
    if let config {
      try config.save()
      setEnabled(false)
    }
    operation?.cancel()
    relay = nil
    relayEnabled = config != nil
    UserDefaults.standard.set(relayEnabled, forKey: "relay.enabled")
    revision = -1
    requested = true
    status = ""
    AppSession.refresh(AppSession.store.library.tasks)
  }

  func refresh() { requested = true }

  #if !SWIFT_PACKAGE && !SEQUEL_UNSIGNED
    private let exchange = CloudExchange()
    private var journal: CloudJournal?
    private var mayRecreate = false
    func restoreMissing() {
      mayRecreate = true
      refresh()
    }

  #endif

  private func ready(_ store: Workspace) -> Bool {
    !store.busy && store.pendingAction == nil && ScheduleRunner.shared.running.isEmpty
      && store.storageIssue == nil
  }

  private func sync(_ store: Workspace) async throws {
    if relayEnabled {
      if relay == nil {
        relay = RelayExchange(config: try RelayConfig.load(), folder: store.syncFolder)
      }
      guard let relay else { throw RelayIssue.settings }
      let (base, remote) = try await relay.fetch()
      try Task.checkCancellation()
      guard ready(store) else {
        requested = true
        return
      }
      if remote?.tag == base?.tag, remote != nil, revision == store.cloudRevision,
        prefs == CloudWorkspace.preferences(in: .standard)
      {
        status = "Last checked " + Date().formatted(date: .abbreviated, time: .standard)
        return
      }
      let local = try store.exportWorkspace()
      let merged = try local.merged(
        with: remote?.workspace ?? CloudWorkspace(),
        since: base?.workspace ?? CloudWorkspace())
      try store.importWorkspace(merged, replacing: local)
      if merged.tasks != local.tasks { AppSession.refresh(store.library.tasks) }
      let version = store.cloudRevision
      try await relay.commit(merged, replacing: remote)
      try Task.checkCancellation()
      revision = version
      prefs = merged.preferences
      status = "Last synced " + Date().formatted(date: .abbreviated, time: .standard)
      return
    }
    #if !SWIFT_PACKAGE && !SEQUEL_UNSIGNED
      let file = store.syncFolder.appendingPathComponent("icloud-v1.data")
      if journal == nil { journal = try await exchange.loadJournal(file) }
      let owner = UserDefaults.standard.string(forKey: "cloud.owner")
      let remote: CloudExchange.Remote
      do { remote = try await exchange.fetch(since: journal, owner: owner) } catch CloudIssue
        .missingRecord where mayRecreate
      {
        remote = try await exchange.fetch(since: nil, owner: owner)
      }
      try Task.checkCancellation()
      mayRecreate = false
      missing = false
      guard ready(store) else {
        requested = true
        return
      }
      UserDefaults.standard.set(remote.account, forKey: "cloud.owner")
      let local = try store.exportWorkspace()
      let original =
        remote.journal == nil ? CloudWorkspace() : journal?.workspace ?? CloudWorkspace()
      let merged = try local.merged(with: remote.workspace, since: original)
      try store.importWorkspace(merged, replacing: local)
      if merged.tasks != local.tasks { AppSession.refresh(store.library.tasks) }
      let version = store.cloudRevision
      // After applying incoming edits, a failed upload must still use the just-read
      // server state as the next common ancestor.
      if let received = remote.journal, received.tag != journal?.tag {
        try await exchange.saveJournal(received, file: file)
        journal = received
      }
      if remote.workspace != merged || remote.journal == nil {
        try Task.checkCancellation()
        let saved = try await exchange.upload(merged, replacing: remote)
        try await exchange.saveJournal(saved, file: file)
        journal = saved
      }
      revision = version
      prefs = merged.preferences
      status = "Last synced " + Date().formatted(date: .abbreviated, time: .standard)
    #endif
  }

  func run(_ store: Workspace, once: Bool = false) async {
    if once && running { return }
    while running {
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
    }
    guard !Task.isCancelled else { return }
    running = true
    defer { running = false }
    var next = Date.distantPast
    var retry = Date.distantPast
    while !Task.isCancelled {
      if enabled && ready(store)
        && (requested
          || (Date() >= retry
            && (Date() >= next || store.cloudRevision != revision
              || CloudWorkspace.preferences(in: .standard) != prefs)))
      {
        requested = false
        working = true
        let task = Task { try await self.sync(store) }
        operation = task
        do {
          try await withTaskCancellationHandler {
            try await task.value
          } onCancel: {
            task.cancel()
          }
          next = Date().addingTimeInterval(relayEnabled ? 20 : 12)
          retry = Date().addingTimeInterval(2)
        } catch {
          if enabled && !task.isCancelled {
            let cloud = error as? CKError
            missing = (error as? CloudIssue) == .missingRecord
            switch cloud?.code {
            case .serverRecordChanged: status = "Merging changes from another device…"
            case .networkFailure, .networkUnavailable:
              status = "Offline. Sync will retry automatically."
            case .quotaExceeded: status = "iCloud storage is full."
            case .permissionFailure, .badContainer, .missingEntitlement:
              status = "This build needs iCloud access. Check signing and the CloudKit container."
            default: status = error.localizedDescription
            }
            retry = Date().addingTimeInterval(
              cloud?.retryAfterSeconds ?? (cloud?.code == .serverRecordChanged ? 1 : 15))
            if case RelayIssue.conflict = error { retry = Date().addingTimeInterval(1) }
            next = retry
          }
        }
        operation = nil
        working = false
      }
      if once { return }
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
    }
  }
}

struct SyncSettings: View {
  private let sync = DeviceSync.shared
  @State private var confirm = false
  var body: some View {
    Form {
      RelaySettings()
      #if SWIFT_PACKAGE || SEQUEL_UNSIGNED
        Section {
          Label(
            "iCloud requires a signed Sequel build with CloudKit enabled.",
            systemImage: "icloud.slash")
        }
      #else
        Section {
          Toggle(
            isOn: Binding(
              get: { sync.cloudEnabled },
              set: { on in
                if on { confirm = true } else { sync.setEnabled(false) }
              })
          ) { Label("Sync this device", systemImage: "icloud") }
          if sync.cloudEnabled {
            if sync.working {
              ProgressView("Syncing…")
            } else {
              Text(sync.status.isEmpty ? "Waiting to sync" : sync.status).foregroundStyle(
                .secondary)
            }
            if sync.missing {
              Button("Restore iCloud from this device") { sync.restoreMissing() }
            } else {
              Button("Sync now") { sync.refresh() }.disabled(sync.working)
            }
          }
        } footer: {
          Text(
            "Use the same Apple Account with iCloud Keychain enabled. Sequel syncs while open and when iOS allows background refresh on an unlocked device. Turning sync off keeps existing copies."
          )
        }
      #endif
      Section("Encrypted sync includes") {
        Label("Chats, photos and channels", systemImage: "bubble.left.and.bubble.right")
        Label("Projects, folders, notes and graph", systemImage: "folder")
        Label("Agents, providers, API keys and MCP servers", systemImage: "person.2")
        Label("Jobs, usage, limits and preferences", systemImage: "slider.horizontal.3")
      }
      Section("On this device") {
        Text(
          "Drafts, temporary chats, sign-in sessions, permissions, privacy settings and automatic run approvals stay here. Sign in again for subscription accounts."
        )
      }
    }.navigationTitle("Device Sync")
      .alert("Merge with iCloud?", isPresented: $confirm) {
        Button("Cancel", role: .cancel) {}
        Button("Enable sync") { sync.setEnabled(true) }
      } message: {
        Text(
          "Includes saved chats, API keys and MCP tokens. Changes and deletions will sync across your enabled devices."
        )
      }
  }
}

private struct RelaySettings: View {
  private let sync = DeviceSync.shared
  @State private var endpoint = ""
  @State private var user = "sequel"
  @State private var password = ""
  @State private var key = ""
  @State private var create = false
  @State private var confirm = false
  @State private var issue: String?
  @State private var copied = false
  @State private var loaded = false

  var body: some View {
    Section {
      if sync.relayEnabled {
        Label("Encrypted relay enabled", systemImage: "lock.shield")
        Text(endpoint).font(.footnote).foregroundStyle(.secondary)
        if sync.working {
          ProgressView("Syncing…")
        } else {
          Text(sync.status.isEmpty ? "Waiting to sync" : sync.status).foregroundStyle(.secondary)
        }
        Button("Sync now") { sync.refresh() }.disabled(sync.working)
        Button("Disconnect this device", role: .destructive) {
          do { try sync.setRelay(nil) } catch { issue = error.localizedDescription }
        }
      } else {
        TextField("HTTPS file URL", text: $endpoint)
          .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        TextField("Username", text: $user)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        SecureField("Server app password", text: $password)
        SecureField("Pairing key", text: $key)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        if key.isEmpty {
          Button("Generate key for first device") {
            key = RelayConfig.generateKey()
            create = true
          }
        }
        Toggle("Allow creating a new remote copy", isOn: $create)
        Button("Connect and merge") { confirm = true }
          .disabled(
            endpoint.isEmpty || user.isEmpty || password.isEmpty || key.isEmpty || sync.working)
      }
      if !key.isEmpty {
        Button(copied ? "Key copied for 2 minutes" : "Copy pairing key") {
          UIPasteboard.general.setItems(
            [["public.utf8-plain-text": key]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
          copied = true
        }
        .onChange(of: key) { _, _ in copied = false }
      }
      if !sync.relayEnabled && (!password.isEmpty || !key.isEmpty) {
        Button("Forget saved connection", role: .destructive) {
          do {
            try Keychain.save("", for: RelayConfig.account)
            password = ""
            key = ""
            create = false
            endpoint = ""
            issue = nil
          } catch { issue = error.localizedDescription }
        }
      }
      if let issue { Text(issue).foregroundStyle(.red) }
      Link(
        "Relay setup guide",
        destination: URL(string: "https://github.com/baranyerlikaya/Sequel/tree/master/Relay")!)
    } header: {
      Label("HTTPS relay or WebDAV", systemImage: "arrow.triangle.2.circlepath")
    } footer: {
      Text(
        "Use a dedicated file. Generate a key once, save it in a password manager and enter the same key on every device. Never send it to the server. Sync runs when Sequel is open and unlocked. Disconnecting keeps both copies and saved credentials."
      )
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      if let saved = try? RelayConfig.load() {
        endpoint = saved.url.absoluteString
        user = saved.user
        password = saved.password
        key = saved.key
      }
    }
    .alert("Merge with the encrypted relay?", isPresented: $confirm) {
      Button("Cancel", role: .cancel) {}
      Button("Connect") {
        do {
          let config = try RelayConfig(
            endpoint: endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            user: user, password: password,
            key: key.trimmingCharacters(in: .whitespacesAndNewlines),
            create: create)
          try sync.setRelay(config)
          key = config.key
          create = false
          issue = nil
        } catch { issue = error.localizedDescription }
      }
    } message: {
      Text(
        "This switches off iCloud sync. Saved chats, API keys and MCP tokens are encrypted before upload. Edits and deletions sync both ways. Only pair your own devices."
      )
    }
  }
}
