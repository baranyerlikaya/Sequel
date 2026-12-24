import FoundationModels
import SwiftUI

struct SettingsView: View {
  let store: Workspace
  @Environment(\.dismiss) private var dismiss
  @AppStorage("chatScale") private var font = 1.0
  @AppStorage("spacing") private var spacing = 5.0
  @AppStorage("follow") private var follow = true
  @AppStorage("touch") private var touch = true
  @AppStorage("calm") private var calm = false
  @AppStorage("graphTags") private var tags = true
  @AppStorage("graphDots") private var dots = true
  @State private var picking = false
  @AppStorage("graphNames") private var labels = true

  var body: some View {
    NavigationStack {
      Form {
        Section("Intelligence") {
          SettingsPageLink {
            DiagnosticsPage(store: store)
          } label: {
            Label("Connection diagnostics", systemImage: "stethoscope")
          }
          SettingsPageLink {
            SyncSettings()
          } label: {
            Label("Device sync", systemImage: "arrow.triangle.2.circlepath")
          }
          SettingsPageLink {
            ProvidersView(store: store)
          } label: {
            LabeledContent {
              Text(store.providers.services.count.description)
            } label: {
              Label("Providers", systemImage: "server.rack")
            }
          }
          SettingsPageLink {
            Accounts(store: store)
          } label: {
            Label("Subscriptions", systemImage: "person.crop.circle")
          }
          SettingsPageLink {
            UsagePage(store: store)
          } label: {
            Label("Usage and limits", systemImage: "chart.bar")
          }
          Button {
            picking = true
          } label: {
            LabeledContent("Active model", value: store.model).lineLimit(1)
          }
          LabeledContent(
            "Apple Intelligence",
            value: SystemLanguageModel.default.isAvailable ? "Ready" : "Unavailable")
        }
        Section("Automation") {
          SettingsPageLink {
            SchedulePage(store: store)
          } label: {
            Label("Scheduled jobs", systemImage: "calendar")
          }
          SettingsPageLink {
            MCPPage(store: store)
          } label: {
            Label("MCP servers", systemImage: "wrench.and.screwdriver")
          }
        }
        #if !SWIFT_PACKAGE
          PrivacySettings()
        #endif
        Section("Conversation") {
          Picker("Text size", selection: $font) {
            Text("Small").tag(0.9)
            Text("Default").tag(1.0)
            Text("Large").tag(1.15)
            Text("Extra large").tag(1.3)
          }
          Picker("Line spacing", selection: $spacing) {
            Text("Compact").tag(2.0)
            Text("Standard").tag(5.0)
            Text("Relaxed").tag(8.0)
          }
          Toggle("Follow streaming replies", isOn: $follow)
        }
        Section("Motion and feedback") {
          Toggle("Reduce animations", isOn: $calm)
          Toggle("Haptic feedback", isOn: $touch)
        }
        Section("Graph") {
          Toggle("Dotted grid", isOn: $dots)
          Toggle("Show labels", isOn: $labels)
          Toggle("Connect shared hashtags", isOn: $tags)
        }
        Section {
          LabeledContent("Saved conversations", value: String(store.chats.count))
          LabeledContent("Agents", value: String(store.agents.count))
          if !store.chats.isEmpty {
            ShareLink(
              item: store.chats.map { "# " + $0.title + "\n\n" + $0.transcript }.joined(
                separator: "\n\n")
            ) {
              Label("Export chat text", systemImage: "square.and.arrow.up")
            }
          }
        } header: {
          Text("Local data")
        } footer: {
          Text(
            "Export includes saved chat and channel text. Photos, temporary chats, API keys and graph notes are excluded."
          )
        }
        LabeledContent(
          "Sequel",
          value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "")
      }.navigationTitle("Settings").sequelSheet(isPresented: $picking) {
        ModelPicker(store: store).halfPage()
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
  }
}

private struct SettingsPageLink<Content: View, Title: View>: View {
  @ViewBuilder var destination: () -> Content
  @ViewBuilder var label: () -> Title
  @State private var active = false
  var body: some View {
    Button {
      active = true
    } label: {
      HStack {
        label()
        Spacer()
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
      .fullScreenCover(isPresented: $active) {
        NavigationStack {
          destination().toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { active = false } }
          }
        }
      }
  }
}

struct ProvidersView: View {
  let store: Workspace
  @State private var adding = false
  @State private var pending: Connection?
  @State private var editing: Connection?
  var body: some View {
    List {
      NavigationLink {
        Accounts(store: store)
      } label: {
        Label("Subscriptions", systemImage: "person.crop.circle")
      }
      if store.providers.services.contains(where: { $0.subscription == nil }) {
        Section("Saved providers") {
          ForEach(store.providers.services.filter { $0.subscription == nil }) { service in
            Button {
              editing = service
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 4) {
                  Text(service.label).font(.headline)
                  Text(
                    service.available.isEmpty
                      ? "No models loaded" : "\(service.available.count) models"
                  ).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if service.id == store.providers.selected { Image(systemName: "checkmark") }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }
      }
      Section {
        Button("Add provider", systemImage: "plus") { adding = true }
      } footer: {
        Text(
          "Each selected provider receives conversation context and attachments when you send or retry. Agents can have a separate provider. Keys stay in Keychain."
        )
      }
    }.navigationTitle("Providers")
      .sequelSheet(
        isPresented: $adding,
        onDismiss: {
          editing = pending
          pending = nil
        }
      ) {
        Presets(store: store) { provider in
          pending = provider
          adding = false
        }
      }
      .sequelSheet(item: $editing) { provider in
        NavigationStack { ProviderEditor(store: store, service: provider) }
      }
  }
}

private struct Presets: View {
  let store: Workspace
  let select: (Connection) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var presets = Connection.presets
  @State private var search = ""
  var body: some View {
    NavigationStack {
      List {
        ProviderSignIns(store: store, query: search)
        Section("API keys") {
          ForEach(
            presets.filter {
              search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.name.isEmpty
            }
          ) { provider in
            Button {
              select(provider)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(provider.name.isEmpty ? "Custom provider" : provider.name).font(.headline)
                Text(provider.base?.host ?? "Use your own HTTPS endpoint").font(.subheadline)
                  .foregroundStyle(.secondary)
              }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }
      }.navigationTitle("Add provider").searchable(text: $search, prompt: "Find provider")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", systemImage: "xmark") { dismiss() }
          }
        }
    }
  }
}

struct ProviderEditor: View {
  let store: Workspace
  @State var service: Connection
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var initialized = false
  @State private var keyUnavailable = false
  @State private var loading = false
  @State private var report = ""
  @State private var confirming = false
  @State private var activate = true
  @State private var saving = false
  @State private var offline = false

  private var saved: Connection? { store.providers.services.first { $0.id == service.id } }
  private var valid: Bool { service.base != nil && !loading && !keyUnavailable && !store.busy }
  var body: some View {
    Form {
      Section("Connection") {
        TextField("Provider name", text: $service.name)
        Picker("API", selection: $service.api) {
          ForEach(ProviderAPI.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        TextField("HTTPS base URL", text: $service.endpoint).keyboardType(.URL)
          .onChange(of: service.endpoint) { _, _ in
            key = ""
            report = ""
            service.models = []
          }
        SecureField(service.planKey == true ? "Plan key" : "API key", text: $key)
      }.disabled(loading)
      Section {
        if loading {
          HStack {
            ProgressView()
            Text("Loading models…")
          }
        } else if !report.isEmpty {
          Label(report, systemImage: "exclamationmark.circle").font(.footnote)
        } else if let saved {
          LabeledContent("Available models", value: saved.available.count.formatted())
        }
        if offline && saved == nil {
          Button("Save without models") { persist(activate: false) }
        }
      } footer: {
        Text(
          offline
            ? "Retry or save an inactive provider. You can refresh or add IDs later in Models."
            : "Models load automatically. Switch models from your chat or agent settings.")
      }
      Section("Generation") {
        TextField("System instructions (optional)", text: $service.instructions, axis: .vertical)
          .lineLimit(2...10)
          .textInputAutocapitalization(.sentences)
        Toggle(
          "Custom temperature",
          isOn: Binding(
            get: { service.temperature != nil }, set: { service.temperature = $0 ? 0.7 : nil }))
        if let value = service.temperature {
          HStack {
            Slider(
              value: Binding(
                get: { service.temperature ?? 0.7 }, set: { service.temperature = $0 }), in: 0...1,
              step: 0.05)
            Text(value, format: .number.precision(.fractionLength(2))).monospacedDigit()
          }
        }
        Picker("Max output tokens", selection: $service.outputLimit) {
          Text("Default").tag(nil as Int?)
          ForEach([512, 1024, 2048, 4096, 8192, 16384, 32768], id: \.self) {
            Text(String($0)).tag(Optional($0))
          }
        }
        Picker("Chat history", selection: $service.contextMessages) {
          Text("Full conversation").tag(nil as Int?)
          ForEach([4, 8, 16, 32, 64, 128], id: \.self) {
            Text("Last \($0) messages").tag(Optional($0))
          }
        }
      }
      if saved?.id != store.providers.selected || saved == nil {
        Toggle("Use for new replies", isOn: $activate)
      }
      if let saved {
        let assigned = store.agents.filter { $0.providerID == saved.id }.map(\.name)
        if !assigned.isEmpty {
          Text(
            "Used by " + assigned.joined(separator: ", ")
              + ". Removing this profile pauses their replies until you choose another provider."
          ).font(.footnote).foregroundStyle(.secondary)
        }
        Button("Remove provider") { confirming = true }
          .disabled(store.busy)
          .confirmationDialog(
            "Remove this provider and its saved key?", isPresented: $confirming,
            titleVisibility: .visible
          ) {
            Button("Remove", role: .destructive) {
              do {
                try store.remove(saved)
                dismiss()
              } catch { failure(error) }
            }
          }
      }
      if store.busy { Text("Wait for the current reply before saving.").font(.footnote) }
    }
    .autocorrectionDisabled().textInputAutocapitalization(.never)
    .navigationTitle(saved == nil ? "New provider" : "Edit provider")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel", systemImage: "xmark") { dismiss() }.disabled(loading)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save", systemImage: "checkmark") { saving = true }.disabled(!valid || saving)
      }
    }
    .disabled(loading)
    .interactiveDismissDisabled(loading)
    .task(id: saving) {
      if saving {
        await save()
        saving = false
      }
    }
    .onChange(of: key) {
      offline = false
      report = ""
    }
    .onChange(of: service.api) {
      offline = false
      report = ""
    }
    .onAppear {
      guard !initialized else { return }
      initialized = true
      activate = saved == nil || store.providers.selected == service.id
      if saved != nil {
        do { key = try Keychain.read(service.account) } catch {
          keyUnavailable = true
          failure(error)
        }
      }
    }
  }

  private func failure(_ error: Error) {
    report = error.localizedDescription
  }
  private func persist(activate: Bool) {
    service.name = service.name.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      try store.configure(
        service, key: key.trimmingCharacters(in: .whitespacesAndNewlines), activate: activate)
      dismiss()
    } catch { failure(error) }
  }

  private func save() async {
    guard valid else { return }
    let secret = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if let saved, service.endpoint == saved.endpoint, service.api == saved.api,
      service.url != nil, (try? Keychain.read(saved.account)) == secret
    {
      persist(activate: activate)
      return
    }
    loading = true
    offline = false
    defer { loading = false }
    do {
      let ids = try await Reply.discover(service, key: secret)
      try Task.checkCancellation()
      try service.loadCatalog(ids)
      persist(activate: activate)
    } catch {
      if !Task.isCancelled {
        failure(error)
        offline = saved == nil
      }
    }
  }
}

struct DiagnosticsPage: View {
  let store: Workspace
  @State private var testing: UUID?
  @State private var result = ""
  var body: some View {
    List {
      Section {
        ForEach(store.providers.services) { service in
          VStack(alignment: .leading, spacing: 6) {
            Text(service.label).font(.headline)
            Text(service.model).font(.caption).foregroundStyle(.secondary)
            Button(testing == service.id ? "Testing…" : "Test connection") {
              testing = service.id
              result = ""
              Task {
                defer { testing = nil }
                do {
                  var probe = Chat()
                  probe.append(Message(text: "Reply only OK.", fromUser: true))
                  _ = try await store.measured(
                    probe, using: service, agent: nil, purpose: "Connection test"
                  ) { _ in }
                  result = service.label + " · Model responded"
                } catch { result = service.label + " · " + ProviderIssue.describe(error) }
              }
            }.disabled(testing != nil)
          }
        }
        if !result.isEmpty { Text(result).textSelection(.enabled) }
      } header: {
        Text("Test a saved model")
      } footer: {
        Text("Sends one short test prompt without chat history. Provider charges may apply.")
      }
      Section("Recent failures") {
        ForEach(store.library.diagnostics ?? []) { entry in
          VStack(alignment: .leading, spacing: 6) {
            Text(store.providers.services.first { $0.id == entry.provider }?.label ?? "Provider")
              .bold()
            Text(entry.report).font(.footnote).textSelection(.enabled)
          }
        }
        if let entries = store.library.diagnostics, !entries.isEmpty {
          Button("Copy sanitized report") {
            UIPasteboard.general.string = entries.map(\.report).joined(separator: "\n\n")
          }
          Button("Clear history", role: .destructive) { store.update { $0.diagnostics = nil } }
        }
      }
    }.navigationTitle("Diagnostics")
  }
}
