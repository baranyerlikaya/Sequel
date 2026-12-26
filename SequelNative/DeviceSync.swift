import CloudKit
import SwiftUI

@Observable @MainActor final class DeviceSync {
  static let shared = DeviceSync()
  private(set) var enabled = UserDefaults.standard.bool(forKey: "cloud.enabled")
  private(set) var status = ""
  private(set) var working = false
  private var requested = true
  private var operation: Task<Void, Error>?
  private var running = false
  private init() {}

  func setEnabled(_ value: Bool) {
    enabled = value
    UserDefaults.standard.set(value, forKey: "cloud.enabled")
    operation?.cancel()
    AppSession.refresh(AppSession.store.library.tasks)
    status = ""
    requested = true
  }
  func refresh() { requested = true }

  #if !SWIFT_PACKAGE && !SEQUEL_UNSIGNED
    private let exchange = CloudExchange()
    private var journal: CloudJournal?
    private var revision = -1
    private var prefs = [String: Double]()
    private var mayRecreate = false
    func restoreMissing() {
      mayRecreate = true
      refresh()
    }
    private(set) var missing = false

    private func ready(_ store: Workspace) -> Bool {
      !store.busy && store.pendingAction == nil && ScheduleRunner.shared.running.isEmpty
        && store.storageIssue == nil
    }

    private func sync(_ store: Workspace) async throws {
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
    }
  #endif

  func run(_ store: Workspace, once: Bool = false) async {
    #if !SWIFT_PACKAGE && !SEQUEL_UNSIGNED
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
            next = Date().addingTimeInterval(12)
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
              next = retry
            }
          }
          operation = nil
          working = false
        }
        if once { return }
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
      }
    #endif
  }
}

struct SyncSettings: View {
  private let sync = DeviceSync.shared
  @State private var confirm = false
  var body: some View {
    Form {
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
              get: { sync.enabled },
              set: { on in
                if on { confirm = true } else { sync.setEnabled(false) }
              })
          ) { Label("Sync this device", systemImage: "icloud") }
          if sync.enabled {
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
        Section("Encrypted in iCloud") {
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
      #endif
    }.navigationTitle("iCloud Sync")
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
