import SwiftUI

struct AgentLibrary: View {
  let store: Workspace
  @Environment(\.dismiss) private var dismiss
  @State private var editing: Agent?

  var body: some View {
    NavigationStack {
      Group {
        if store.agents.isEmpty {
          ContentUnavailableView {
            Label("No agents yet", systemImage: "person.2")
          } description: {
            Text(
              "Give an agent a name and tell it how to respond. You can reuse it across channels.")
          } actions: {
            Button("Create agent") { editing = Agent() }
              .buttonStyle(.glass)
          }
        } else {
          List(store.agents) { agent in
            Button {
              editing = agent
            } label: {
              HStack {
                AgentAvatar(style: agent.style ?? AgentStyle())
                VStack(alignment: .leading, spacing: 5) {
                  Text(agent.name).font(.headline)
                  Text(agent.instructions).lineLimit(2).font(.subheadline).foregroundStyle(
                    .secondary)
                }
                Spacer()
                if store.defaultAgent == agent {
                  Image(systemName: "checkmark.circle.fill").accessibilityLabel("Default agent")
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
              .swipeActions(edge: .leading) {
                Button("Chat", systemImage: "bubble.left") {
                  store.start(agent)
                }
              }
              .contextMenu {
                Button("Chat", systemImage: "bubble.left") {
                  store.start(agent)
                }
                Button("Set as default", systemImage: "checkmark.circle") {
                  store.chooseDefault(agent.id)
                }
                Button("Edit", systemImage: "pencil") { editing = agent }
                Button("Duplicate", systemImage: "plus.square.on.square") {
                  var copy = agent
                  copy.id = UUID()
                  copy.name += " copy"
                  editing = copy
                }
              }
          }.listStyle(.plain)
        }
      }

      .navigationTitle("Agents")
      .toolbar {

        if !store.agents.isEmpty {
          ToolbarItem(placement: .primaryAction) {
            Button("New agent", systemImage: "plus") { editing = Agent() }
          }
        }
      }
      .navigationDestination(
        isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
      ) {
        if let agent = editing { AgentEditor(store: store, agent: agent) }
      }
    }
  }
}

private enum AgentModelTarget: Hashable {
  case primary
  case backup(Int)
  var index: Int? {
    if case .backup(let index) = self { return index }
    return nil
  }
}

struct AgentEditor: View {
  @State private var modelTarget: AgentModelTarget?
  let store: Workspace
  @State var agent: Agent
  @FocusState private var writingInstructions: Bool
  var onSave: (Agent) -> Void = { _ in }
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var confirming = false
  private var exists: Bool { store.agents.contains { $0.id == agent.id } }

  var body: some View {
    Group {
      Form {
        AgentDesign(store: store, agent: $agent)
        Section("Name") {
          TextField("Agent name", text: $agent.name).submitLabel(.next).onSubmit {
            writingInstructions = true
          }
        }
        AgentModels(store: store, agent: $agent, selection: $modelTarget)
        Section {
          TextField("What should this agent do?", text: $agent.instructions, axis: .vertical)
            .lineLimit(5...16).focused($writingInstructions)
        } header: {
          Text("Instructions")
        } footer: {
          Text(
            "These instructions are used whenever the agent responds. With a connected model they are sent to your provider."
          )
        }
        AgentOptions(store: store, agent: $agent)
        if let error { Text(error).font(.callout).accessibilityLabel("Error: \(error)") }
        if exists {
          Button("Delete agent") { confirming = true }
            .disabled(store.busy)
            .confirmationDialog(
              "Remove this agent from all channels? Earlier replies will remain.",
              isPresented: $confirming, titleVisibility: .visible
            ) {
              Button("Delete agent", role: .destructive) {
                do {
                  try store.deleteAgent(agent)
                  dismiss()
                } catch { self.error = error.localizedDescription }
              }
            }
        }
      }
      .scrollContentBackground(.hidden)

      .navigationDestination(item: $modelTarget) { target in
        let provider = store.provider(for: agent)
        let backups = agent.backups ?? []
        let current = target.index.flatMap { backups.indices.contains($0) ? backups[$0] : nil }
        let initial =
          target == .primary
          ? provider.map { AgentBackup($0, model: agent.style?.model ?? "") } : current
        ModelPicker(
          store: store, providerID: target == .primary ? provider?.id : nil,
          agentSelection: initial,
          pickerTitle: target == .primary ? "Primary model" : "Backup model",
          assign: { choice in
            var draft = agent
            if let problem = draft.assignModel(choice, at: target.index, in: store.providers) {
              return problem
            }
            agent = draft
            modelTarget = nil
            return nil
          })
      }
      .navigationBarBackButtonHidden(true)
      .navigationTitle(exists ? "Edit agent" : "New agent")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark") {
            do {
              onSave(try store.saveAgent(agent))
              dismiss()
            } catch { self.error = error.localizedDescription }
          }.disabled(
            agent.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || agent.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || (agent.providerID != nil
                && store.provider(for: agent).map { agent.overrides($0) }?.url == nil)
              || store.busy)
        }
      }
    }
  }
}

struct ChannelSheet: View {
  let store: Workspace
  let creating: Bool
  @State private var name: String
  @State private var selected: [UUID]
  @State private var icon: String
  @State private var adding = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var systemMotion
  @AppStorage("calm") private var calm = false
  private var reduced: Bool { systemMotion || calm }

  init(store: Workspace, creating: Bool) {
    self.store = store
    self.creating = creating
    _icon = State(initialValue: creating ? "number" : store.current.symbol ?? "number")
    _name = State(initialValue: creating ? "" : store.current.title)
    _selected = State(initialValue: creating ? [] : store.team.map(\.id))
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Channel name") {
          TextField("Name", text: $name).submitLabel(.done)
          IconGrid(selection: $icon)
        }
        Section {
          ForEach(store.agents) { agent in
            Button {
              withAnimation(reduced ? nil : .smooth(duration: 0.2)) {
                if selected.contains(agent.id) {
                  selected.removeAll { $0 == agent.id }
                } else {
                  selected.append(agent.id)
                }
              }
            } label: {
              HStack {
                AgentAvatar(style: agent.style ?? AgentStyle(), size: 38)
                VStack(alignment: .leading, spacing: 4) {
                  Text(agent.name)
                  if agent.providerID != nil {
                    Text(
                      store.provider(for: agent).map {
                        $0.label + " · " + agent.overrides($0).model
                      } ?? "Provider removed"
                    ).font(.caption)
                      .foregroundStyle(.secondary)
                  }
                }
                Spacer()
                if let index = selected.firstIndex(of: agent.id) {
                  if index == 0 { Image(systemName: "crown.fill").accessibilityLabel("Lead") }
                  Image(systemName: "checkmark").transition(.opacity)
                }
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
          Button("Create agent", systemImage: "plus") { adding = true }
        } header: {
          Text("Agents")
        } footer: {
          if store.agents.isEmpty {
            Text("Create your first agent to start a channel.")
          } else {
            Text(
              "The lead replies by default. Turn on Team before sending to include all members and have the lead summarize."
            )
          }
        }
        if let first = selected.first {
          Picker(
            "Lead",
            selection: Binding(
              get: { selected.first ?? first },
              set: { id in
                selected.removeAll { $0 == id }
                selected.insert(id, at: 0)
              })
          ) {
            ForEach(store.resolve(selected)) { agent in Text(agent.name).tag(agent.id) }
          }
        }
      }
      .scrollContentBackground(.hidden)

      .navigationTitle(creating ? "New channel" : "Channel settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark") {
            store.configureChannel(name, members: selected, creating: creating, symbol: icon)
            dismiss()
          }.disabled(
            selected.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || store.busy)
        }
      }
      .navigationDestination(isPresented: $adding) {
        AgentEditor(store: store, agent: Agent()) { agent in selected.append(agent.id) }
      }
    }
  }
}

private struct AgentModels: View {
  let store: Workspace
  @Binding var agent: Agent
  @Binding var selection: AgentModelTarget?
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  private var choices: [AgentBackup] { agent.backups ?? [] }
  private var provider: Connection? { store.provider(for: agent) }
  private var model: String { agent.style?.model ?? "" }
  private var primaryLabel: String {
    guard let provider else {
      return agent.providerID == nil ? "On device" : "Choose provider"
    }
    if !model.isEmpty { return model }
    return provider.model.isEmpty ? "Choose model" : "Default · " + provider.model
  }

  var body: some View {
    Section("Primary") {
      Picker(
        "Provider",
        selection: Binding(
          get: { agent.providerID },
          set: { id in
            guard id != agent.providerID else { return }
            agent.providerID = id
            agent.style?.model = ""
            if let selected = store.providers.services.first(where: { $0.id == id }),
              selected.url != nil
            {
              agent.backups = choices.filter { choice in
                choice.providerID != selected.id
                  || choice.resolve(in: store.providers)?.model != selected.model
              }
            }
          })
      ) {
        Text("On device").tag(nil as UUID?)
        if let id = agent.providerID, provider == nil { Text("Provider removed").tag(Optional(id)) }
        ForEach(store.providers.services) { service in
          Text(service.label).tag(Optional(service.id))
        }
      }
      Button {
        selection = .primary
      } label: {
        HStack {
          Text("Model")
          Spacer()
          Text(primaryLabel).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            .lineLimit(2)
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
    Section {
      ForEach(Array(choices.enumerated()), id: \.element) { index, choice in
        backupRow(index, choice)
      }
      Button("Add backup", systemImage: "plus") { selection = .backup(choices.count) }
    } header: {
      Text("Backup models")
    } footer: {
      Text(
        "If a request fails before the first word, Sequel tries backups in order. Each provider may receive instructions, chat history and attachments, and may charge for the request."
      )
    }

  }

  private func backupRow(_ index: Int, _ choice: AgentBackup) -> some View {
    let resolved = choice.resolve(in: store.providers)
    return HStack(spacing: 12) {
      Button {
        selection = .backup(index)
      } label: {
        HStack(spacing: 12) {
          Text(String(index + 1)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
          VStack(alignment: .leading, spacing: 4) {
            Text(resolved?.label ?? "Provider unavailable").font(.subheadline.weight(.medium))
            Text(
              choice.model.isEmpty
                ? "Default · " + (resolved?.model ?? "Unavailable") : choice.model
            )
            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
          }
          Spacer()
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Menu {
        Button("Change model", systemImage: "arrow.triangle.2.circlepath") {
          selection = .backup(index)
        }
        Button("Move up", systemImage: "arrow.up") { move(index, -1) }.disabled(index == 0)
        Button("Move down", systemImage: "arrow.down") { move(index, 1) }.disabled(
          index + 1 == choices.count)
        Button("Remove", systemImage: "trash", role: .destructive) {
          agent.backups = choices.filter { $0 != choice }
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
      }.accessibilityLabel("Backup \(index+1) options")
    }
  }

  private func move(_ i: Int, _ delta: Int) {
    guard choices.indices.contains(i), choices.indices.contains(i + delta) else { return }
    var list = choices
    list.swapAt(i, i + delta)
    withAnimation(reduced || calm ? nil : .snappy) { agent.backups = list }
  }

}

struct DefaultAgentMenu: View {
  let store: Workspace
  var body: some View {
    Picker(
      "Default agent", selection: Binding(get: { store.defaultAgent?.id }, set: store.chooseDefault)
    ) {
      Text("Sequel · On device").tag(nil as UUID?)
      ForEach(store.agents) { agent in Text(agent.name).tag(Optional(agent.id)) }
    }
  }
}

struct DefaultAgents: View {
  let store: Workspace
  let manage: () -> Void
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      List {
        Button {
          store.chooseDefault(nil)
          dismiss()
        } label: {
          HStack {
            Image(systemName: "iphone").frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
              Text("Sequel")
              Text("On device").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if store.defaultAgent == nil { Image(systemName: "checkmark") }
          }
        }
        ForEach(store.agents) { agent in
          Button {
            store.chooseDefault(agent.id)
            dismiss()
          } label: {
            HStack {
              AgentAvatar(style: agent.style ?? AgentStyle(), size: 36)
              VStack(alignment: .leading) {
                Text(agent.name)
                Text(
                  store.provider(for: agent).map { agent.overrides($0).model }
                    ?? (agent.providerID == nil ? "On device" : "Provider removed")
                ).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              if store.defaultAgent == agent { Image(systemName: "checkmark") }
            }
          }
        }
        Button("Manage agents", systemImage: "person.2", action: manage)
      }.navigationTitle("Default agent").navigationBarTitleDisplayMode(.inline)
    }
  }
}
