import FoundationModels
import SwiftUI

struct ModelPicker: View {
  let store: Workspace
  var providerID: UUID? = nil
  var agentSelection: AgentBackup? = nil
  var pickerTitle = "Models"
  var assign: ((AgentBackup) -> String?)? = nil
  @Environment(\.dismiss) private var dismiss
  @State private var pending: AgentBackup?
  private var selected: AgentBackup? { pending ?? agentSelection }
  @State private var search = ""
  @State private var scope: UUID?
  @State private var issue = ""
  @State private var showError = false
  @State private var refreshing = Set<UUID>()
  @State private var manual: Connection?
  @State private var modelID = ""
  private var providers: [Connection] {
    let id = providerID ?? scope
    return store.providers.services.filter { id == nil || id == $0.id }
  }
  private func matches(_ text: String) -> Bool {
    search.isEmpty || text.localizedCaseInsensitiveContains(search)
  }
  var body: some View {
    if assign == nil {
      NavigationStack { browser }
    } else {
      browser
    }
  }
  private var browser: some View {
    List {
      if let selected, let provider = selected.resolve(in: store.providers) {
        VStack(alignment: .leading, spacing: 4) {
          Text(provider.label).font(.caption).foregroundStyle(.secondary)
          Text(selected.model.isEmpty ? "Default · " + provider.model : selected.model)
            .font(.subheadline.weight(.medium)).textSelection(.enabled)
        }
      }
      if providerID == nil {
        if !store.providers.services.isEmpty {
          Picker("Provider", selection: $scope) {
            Text("All providers").tag(nil as UUID?)
            ForEach(store.providers.services) { Text($0.label).tag(Optional($0.id)) }
          }
        }
        if assign == nil && scope == nil && matches("On device Apple Intelligence") {
          Button {
            if store.select(nil) { dismiss() }
          } label: {
            HStack {
              Label("On device", systemImage: "apple.logo")
              Spacer()
              if !SystemLanguageModel.default.isAvailable {
                Text("Unavailable").font(.caption).foregroundStyle(.secondary)
              } else if !store.connected {
                Image(systemName: "checkmark")
              }
            }.contentShape(Rectangle()).frame(minHeight: 38)
          }.buttonStyle(.plain).disabled(!SystemLanguageModel.default.isAvailable)
        }
      }
      if !issue.isEmpty { Text(issue).font(.footnote) }
      if store.providers.services.isEmpty {
        Text("Connect a provider to discover and select its models.").foregroundStyle(.secondary)
      }
      if providerID == nil && store.providers.services.isEmpty {
        Section {
          NavigationLink {
            Accounts(store: store)
          } label: {
            Label("Subscriptions", systemImage: "person.crop.circle")
          }
          NavigationLink {
            ProvidersView(store: store)
          } label: {
            Label("API providers", systemImage: "server.rack")
          }
        }
      }
      ForEach(providers) { provider in
        if search.isEmpty || matches(provider.label)
          || provider.available.contains(where: matches)
        {
          modelSection(provider)
        }
      }
    }
    .navigationTitle(pickerTitle).navigationBarTitleDisplayMode(
      .inline
    )
    .searchable(
      text: $search, placement: .navigationBarDrawer(displayMode: .always),
      prompt: "Search model or provider"
    )
    .toolbar {
      if assign == nil && providerID == nil && !store.providers.services.isEmpty {
        ToolbarItem(placement: .primaryAction) {
          NavigationLink {
            ProvidersView(store: store)
          } label: {
            Label("Manage providers", systemImage: "server.rack")
          }
        }
      }
      if assign != nil {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { confirm() }.disabled(selected == nil)
        }
      } else {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
    .alert("Choose another model", isPresented: $showError) {
      Button("OK") { issue = "" }
    } message: {
      Text(issue)
    }
    .alert(
      "Add model ID",
      isPresented: Binding(get: { manual != nil }, set: { if !$0 { manual = nil } }),
      presenting: manual
    ) { provider in
      TextField("Model ID", text: $modelID).textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Cancel", role: .cancel) {}
      Button("Add and select") {
        let id = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        choose(provider, id)
      }
    } message: { provider in
      Text("Enter the exact chat model ID from " + provider.label + ".")
    }
  }
  @ViewBuilder func modelSection(_ provider: Connection) -> some View {
    let rows = provider.available.filter { matches($0) || matches(provider.label) }
    let busy = refreshing.contains(provider.id)
    Section {
      HStack(spacing: 10) {
        Button {
          Task { await refresh(provider) }
        } label: {
          if busy { ProgressView() } else { Label("Find models", systemImage: "arrow.clockwise") }
        }.disabled(busy)
        Spacer()
        Button("Add ID", systemImage: "plus") {
          modelID = search
          manual = provider
        }
      }.buttonStyle(MetalPress(compact: true)).font(.subheadline)
      if assign != nil && provider.url != nil
        && (search.isEmpty || matches(provider.label) || matches(provider.model))
      {
        Button {
          choose(provider, "")
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text("Use provider default")
              Text(provider.model).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if selected == AgentBackup(provider, model: "") {
              Image(systemName: "checkmark.circle.fill")
            }
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if rows.isEmpty {
        Text("No matches. Refresh the list or add an ID.").font(.footnote).foregroundStyle(
          .secondary)
      }
      ForEach(rows, id: \.self) { id in
        Button {
          choose(provider, id)
        } label: {
          HStack {
            Text(id).lineLimit(2).multilineTextAlignment(.leading)
            Spacer()
            if assign != nil
              ? selected == AgentBackup(provider, model: id)
              : (store.providers.selected == provider.id && provider.model == id)
            {
              Image(systemName: "checkmark.circle.fill").accessibilityLabel("Selected")
            }
          }.frame(minHeight: 40).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    } header: {
      Text(provider.label + " · " + String(rows.count))
    }
  }
  private func choose(_ provider: Connection, _ id: String) {
    if assign != nil {
      pending = AgentBackup(provider, model: id)
      issue = ""
      return
    }
    do {
      try store.catalog(provider, ids: [id], select: id)
      dismiss()
    } catch { issue = error.localizedDescription }
  }

  private func confirm() {
    guard let assign, let selected else { return }
    do {
      guard selected.resolve(in: store.providers) != nil,
        let provider = store.providers.services.first(where: { $0.id == selected.providerID })
      else { throw FeatureIssue.invalid }
      if !selected.model.isEmpty && !provider.available.contains(selected.model) {
        try store.catalog(provider, ids: [selected.model])
      }
      if let message = assign(selected) {
        issue = message
        showError = true
      }
    } catch {
      issue = error.localizedDescription
      showError = true
    }
  }
  private func refresh(_ provider: Connection) async {
    guard refreshing.insert(provider.id).inserted else { return }
    defer { refreshing.remove(provider.id) }
    issue = ""
    do {
      let ids: [String]
      if provider.subscription != nil {
        ids = try await AccountSession.shared.models(provider)
      } else {
        ids = try await Reply.discover(provider, key: Keychain.read(provider.account))
      }
      try store.catalog(provider, ids: ids)
      issue = "Found \(ids.count) models from " + provider.label + "."
    } catch {
      issue =
        provider.label + " · " + error.localizedDescription + " You can also add the ID manually."
    }
  }
}
