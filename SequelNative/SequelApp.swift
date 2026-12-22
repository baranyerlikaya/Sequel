import SwiftUI

@main
struct SequelApp: App {
  var body: some Scene {
    WindowGroup {
      ChatWindow().preferredColorScheme(.dark).environment(\.locale, Locale(identifier: "en")).tint(
        .white)
    }
  }
}

enum Panel: String, Identifiable {
  case settings, models, attachments, channel, participants, agents, editor
  var id: String { rawValue }
}

struct ChatWindow: View {
  @State private var store = Workspace(
    archive: Archive(folder: URL.applicationSupportDirectory.appending(path: "Conversations")))
  @State private var panel: Panel?
  @State private var columns: NavigationSplitViewVisibility = .all
  @State private var compactColumn: NavigationSplitViewColumn = .detail
  @State private var rename: Chat?
  @State private var title = ""
  @State private var deletion: Chat?
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var typing: Bool

  var body: some View {
    @Bindable var state = store
    NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
      history.navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
    } detail: {
      conversation
    }
    .navigationSplitViewStyle(.balanced)
    .onChange(of: store.current.id) { _, _ in showConversation() }
    #if SEQUEL_CAPTURE && targetEnvironment(simulator)
      .task {
        switch ProcessInfo.processInfo.environment["SEQUEL_SCREEN"] {
        case "agents": panel = .agents
        case "editor": panel = .editor
        case "history": compactColumn = .sidebar
        case "channel", "members", "mention":
          if let chat = store.chats.first {
            store.open(chat)
            if ProcessInfo.processInfo.environment["SEQUEL_SCREEN"] == "members" {
              panel = .participants
            } else if ProcessInfo.processInfo.environment["SEQUEL_SCREEN"] == "mention" {
              store.address(store.team.last)
              typing = true
            }
          }
        default: break
        }
        if ProcessInfo.processInfo.environment["SEQUEL_SCREEN"] != nil {
          let ready = URL.cachesDirectory.appending(path: "capture-ready")
          try? Data().write(to: ready)
        }
      }
    #endif
    .tint(.white)
    .sheet(item: $panel) { item in
      switch item {
      case .editor: AgentEditor(store: store, agent: Agent())
      case .agents: AgentLibrary(store: store)
      case .channel, .participants:
        ChannelSheet(store: store, creating: item == .channel)
          .presentationDetents([.fraction(0.78), .large]).presentationDragIndicator(.visible)
      case .settings: SettingsView(store: store)
      case .models:
        ModelPicker(store: store, panel: $panel)
          .presentationDetents([.height(310), .large])
          .presentationDragIndicator(.visible)
      case .attachments:
        Attachments(store: store, panel: $panel)
          .presentationDetents([.medium, .large])
          .presentationDragIndicator(.visible)
      }
    }
    .alert("Rename chat", isPresented: present($rename)) {
      TextField("Title", text: $title)
      Button("Cancel", role: .cancel) {}
      Button("Save") {
        if let id = rename?.id, var chat = store.chats.first(where: { $0.id == id }) {
          chat.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
          store.save(chat)
        }
      }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .alert("Delete this chat?", isPresented: present($deletion)) {
      Button("Cancel", role: .cancel) {}
      Button("Delete", role: .destructive) { if let deletion { store.delete(deletion) } }
    }
    .alert("Sequel", isPresented: present($state.error)) {
      Button("OK", role: .cancel) {}
      Button("Settings") { panel = .settings }
    } message: {
      Text(store.error ?? "")
    }
  }

  private func present<T>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
  }

  private func showConversation() {
    typing = false
    if width != .regular {
      withAnimation(reduced ? nil : .smooth(duration: 0.28)) {
        compactColumn = .detail
      }
    }
  }

  private func newChat() {
    showConversation()
    store.open()
  }

  private var history: some View {
    History(
      store: store, panel: $panel, newChat: newChat,
      newChannel: { panel = .channel },
      select: { chat in
        showConversation()
        if store.current.id != chat.id { store.open(chat) }
      },
      actions: { chat in
        chatActions(chat)
      })
  }

  @ViewBuilder private func chatActions(_ chat: Chat) -> some View {
    Button("Rename", systemImage: "pencil") {
      title = chat.title
      rename = chat
    }
    Button(chat.pinned ? "Unpin" : "Pin", systemImage: chat.pinned ? "pin.slash" : "pin") {
      var changed = chat
      changed.pinned.toggle()
      store.save(changed)
    }
    ShareLink(item: chat.transcript) { Label("Share text", systemImage: "square.and.arrow.up") }
    Button("Delete", systemImage: "trash", role: .destructive) { deletion = chat }
  }

  private var conversation: some View {
    Conversation(store: store, panel: $panel, typing: $typing)
      .toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .principal) {
          Button {
            panel = store.current.members == nil ? .models : .participants
          } label: {
            HStack(spacing: 5) {
              if store.current.members != nil {
                Text("# " + store.current.title).font(.headline).lineLimit(1)
              } else {
                Text(
                  store.temporary
                    ? String(localized: "Temporary") : store.connected ? store.model : "Sequel"
                )
                .font(.headline).lineLimit(1)
              }
              Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
            }.foregroundStyle(.primary).frame(minHeight: 44)
          }.buttonStyle(.plain)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button("New chat", systemImage: "square.and.pencil", action: newChat)
            .keyboardShortcut("n")
          Menu {
            Button("New channel", systemImage: "number") { panel = .channel }
            Button("Agents", systemImage: "person.2") { panel = .agents }
            if store.current.members != nil {
              Button("Change model", systemImage: "cpu") { panel = .models }
            }
            if (!store.current.messages.isEmpty || store.current.members != nil) && !store.temporary
            {
              Section(store.current.title) { chatActions(store.current) }
            }
            Button(
              store.temporary ? "Exit temporary chat" : "Temporary chat",
              systemImage: "bubble.left.and.bubble.right"
            ) {
              store.open(temporary: !store.temporary)
            }
            Button("Settings", systemImage: "gearshape") { panel = .settings }
          } label: {
            Label("More", systemImage: "ellipsis")
          }
        }
      }
  }
}

struct History<Actions: View>: View {
  let store: Workspace
  @Binding var panel: Panel?
  let newChat: () -> Void
  let newChannel: () -> Void
  let select: (Chat) -> Void
  let actions: (Chat) -> Actions
  @State private var query = ""

  var body: some View {
    let matches = store.chats.filter { $0.matches(query) }
    List {
      Button(action: newChat) { Label("New chat", systemImage: "square.and.pencil") }
      Button("Agents", systemImage: "person.2") { panel = .agents }
      let channels = matches.filter { $0.members != nil }.sorted { $0.pinned && !$1.pinned }
      Section {
        ForEach(channels) { chat in
          Button {
            select(chat)
          } label: {
            HStack {
              Image(systemName: "number").foregroundStyle(.secondary)
              Text(chat.title).lineLimit(1)
              if chat.pinned { Image(systemName: "pin.fill").font(.caption2) }
              Spacer()
              if let count = chat.members?.count, count > 0 {
                Text("\(count)").font(.caption).foregroundStyle(.secondary).accessibilityLabel(
                  "\(count) agents")
              }
            }.contentShape(Rectangle())
          }
          .listRowBackground(
            RoundedRectangle(cornerRadius: 15).fill(
              .white.opacity(chat.id == store.current.id ? 0.11 : 0))
          )
          .contextMenu { actions(chat) }
        }
        Button(action: newChannel) { Label("New channel", systemImage: "plus") }
          .foregroundStyle(.secondary)
      } header: {
        Text("Channels")
      }
      ForEach([true, false], id: \.self) { pinned in
        let group = matches.filter { $0.members == nil && $0.pinned == pinned }
        if !group.isEmpty {
          Section {
            ForEach(group) { chat in
              Button {
                select(chat)
              } label: {
                Text(chat.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(Rectangle())
              }
              .listRowBackground(
                RoundedRectangle(cornerRadius: 15)
                  .fill(.white.opacity(chat.id == store.current.id ? 0.10 : 0))
              )
              .contextMenu { actions(chat) }
            }
          } header: {
            Text(pinned ? "Pinned" : "Recents")
          }
        }
      }
      if matches.isEmpty {
        Text(query.isEmpty ? "Your chats will appear here." : "No matching chats")
          .foregroundStyle(.secondary).font(.subheadline)
      }
    }
    .listStyle(.sidebar)
    .scrollContentBackground(.hidden)
    .background(Color.black)
    .navigationTitle("Sequel")
    .navigationBarTitleDisplayMode(.inline)
    .searchable(
      text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats"
    )
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Settings", systemImage: "gearshape") { panel = .settings }
      }
    }
  }
}
