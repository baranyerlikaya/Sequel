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
                VStack(alignment: .leading, spacing: 5) {
                  Text(agent.name).font(.headline)
                  Text(agent.instructions).lineLimit(2).font(.subheadline).foregroundStyle(
                    .secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
          }.listStyle(.plain)
        }
      }
      .background(Color.black)
      .navigationTitle("Agents")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        if !store.agents.isEmpty {
          ToolbarItem(placement: .primaryAction) {
            Button("New agent", systemImage: "plus") { editing = Agent() }
          }
        }
      }
      .sheet(item: $editing) { agent in
        AgentEditor(store: store, agent: agent)
      }
    }
  }
}

struct AgentEditor: View {
  let store: Workspace
  @State var agent: Agent
  var onSave: (Agent) -> Void = { _ in }
  @Environment(\.dismiss) private var dismiss
  @State private var error: String?
  @State private var confirming = false
  private var exists: Bool { store.agents.contains { $0.id == agent.id } }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") { TextField("Agent name", text: $agent.name).submitLabel(.done) }
        Section {
          TextField("What should this agent do?", text: $agent.instructions, axis: .vertical)
            .lineLimit(5...16)
        } header: {
          Text("Instructions")
        } footer: {
          Text(
            "These instructions are used whenever the agent responds. With a connected model they are sent to your provider."
          )
        }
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
      .background(Color.black)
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
  @State private var adding = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduced

  init(store: Workspace, creating: Bool) {
    self.store = store
    self.creating = creating
    _name = State(initialValue: creating ? "" : store.current.title)
    _selected = State(initialValue: creating ? [] : store.team.map(\.id))
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Channel name") {
          TextField("Name", text: $name).submitLabel(.done)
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
                Text(agent.name)
                Spacer()
                if let index = selected.firstIndex(of: agent.id) {
                  Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .accessibilityLabel("Reply position \(index + 1)")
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
              "Agents reply in the order you select them. Each reads earlier replies and uses one request to the selected model. Type @ to address one agent."
            )
          }
        }
        LabeledContent("Model", value: store.model)
      }
      .scrollContentBackground(.hidden)
      .background(Color.black)
      .navigationTitle(creating ? "New channel" : "Channel settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark") {
            store.configureChannel(name, members: selected, creating: creating)
            dismiss()
          }.disabled(
            selected.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || store.busy)
        }
      }
      .sheet(isPresented: $adding) {
        AgentEditor(store: store, agent: Agent()) { agent in selected.append(agent.id) }
      }
    }
  }
}
