import SwiftUI

enum Panel: String, Identifiable {
  case settings, models, attachments, channel, participants, agents, editor, usage,
    library, schedule, tools
  var id: String { rawValue }
}

struct ChatWindow: View {
  #if SWIFT_PACKAGE
    @Binding private var phoneWidth: Bool

    init(phoneWidth: Binding<Bool>) {
      _phoneWidth = phoneWidth
    }
  #endif
  @State private var store = AppSession.store
  @State private var panel: Panel?
  @State private var showingGraph = false
  @State private var dashboard = false
  @State private var afterDashboard: Panel?
  @State private var pendingGraph = false
  @State private var columns: NavigationSplitViewVisibility = .all
  @State private var compactColumn: NavigationSplitViewColumn = .detail
  @State private var rename: Chat?
  @State private var title = ""
  @State private var deletion: Chat?
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.accessibilityReduceMotion) private var systemMotion
  @AppStorage("calm") private var calm = false
  private var reduced: Bool { systemMotion || calm }
  @FocusState private var typing: Bool

  @State private var classify: Chat?
  @Environment(\.scenePhase) private var phase
  #if SWIFT_PACKAGE
    private let locked = false
  #else
    @AppStorage("lockApp") private var locked = false
  #endif
  @State private var unlocked = false

  var body: some View {
    Group {
      if let issue = store.storageIssue {
        ContentUnavailableView(
          "Workspace unavailable", systemImage: "lock", description: Text(issue))
      } else {
        main
          .disabled(locked && !unlocked)
          .accessibilityHidden(locked && !unlocked)
          .background(
            PrivacyShield(
              visible: phase != .active || (locked && !unlocked), locked: locked && !unlocked,
              unlocked: $unlocked)
          )
          .onChange(of: phase) { _, value in if value == .background { unlocked = false } }
          .onChange(of: locked) { _, _ in
            unlocked = true
            AppSession.refresh(store.library.tasks)
          }
          .onChange(of: phase) { _, value in
            if value == .background { AppSession.refresh(store.library.tasks) }
          }
          .task(id: phase == .active && (!locked || unlocked)) {
            while phase == .active && (!locked || unlocked) && !Task.isCancelled {
              await ScheduleRunner.shared.check(store)
              do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
          }
          .onOpenURL { url in
            guard url.scheme == "sequel", panel == nil, !showingGraph, !dashboard else { return }
            switch url.host {
            case "new": if !store.busy { newChat() }
            case "graph": showingGraph = true
            case "dashboard": dashboard = true
            case "agents": panel = .agents
            case "library": panel = .library
            case "usage": panel = .usage
            case "schedule": panel = .schedule
            default: break
            }
          }
      }
    }
  }
  private func openFromLibrary(_ chat: Chat) {
    panel = nil
    showConversation()
    if chat.id != store.current.id { store.open(chat) }
  }
  @ViewBuilder private var main: some View {
    @Bindable var state = store
    NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
      history.navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
    } detail: {
      conversation
    }
    .navigationSplitViewStyle(.balanced)
    .onChange(of: store.current.id) { _, _ in showConversation() }
    #if SWIFT_PACKAGE
      .onChange(of: phoneWidth) { _, narrow in
        typing = false
        compactColumn = .detail
        if !narrow { columns = .all }
      }
    #endif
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
    .fullScreenCover(isPresented: $showingGraph) {
      GraphView(store: store) { chat in
        showConversation()
        if store.current.id != chat.id { store.open(chat) }
      }
    }
    .sequelSheet(item: $classify) { ClassifyChat(store: store, chat: $0) }
    .fullScreenCover(
      isPresented: $dashboard,
      onDismiss: {
        if pendingGraph {
          pendingGraph = false
          showingGraph = true
        } else if let destination = afterDashboard {
          afterDashboard = nil
          panel = destination
        }
      }
    ) {
      Dashboard(
        store: store,
        open: { chat in
          dashboard = false
          openFromLibrary(chat)
        },
        route: { next in
          afterDashboard = next
          dashboard = false
        },
        graph: {
          pendingGraph = true
          dashboard = false
        })
    }
    .sequelSheet(item: $panel) { item in
      switch item {
      case .library: Organizer(store: store, open: openFromLibrary)
      case .usage:
        NavigationStack { UsagePage(store: store).toolbar { Button("Done") { panel = nil } } }
      case .schedule:
        NavigationStack { SchedulePage(store: store).toolbar { Button("Done") { panel = nil } } }
      case .tools:
        NavigationStack {
          MCPPage(store: store, close: { panel = nil }).toolbar { Button("Done") { panel = nil } }
        }
      case .editor: AgentEditor(store: store, agent: Agent())
      case .agents: AgentLibrary(store: store)
      case .channel, .participants:
        ChannelSheet(store: store, creating: item == .channel)
          .halfPage()
      case .settings: SettingsView(store: store)
      case .models: ModelPicker(store: store).halfPage()
      case .attachments:
        Attachments(store: store, panel: $panel)
          .halfPage()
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
      showGraph: { showingGraph = true }, showDashboard: { dashboard = true },
      select: { chat in
        showConversation()
        if store.current.id != chat.id { store.open(chat) }
      },
      actions: { chat in
        chatActions(chat)
      })
  }

  @ViewBuilder private func chatActions(_ chat: Chat) -> some View {
    Button("Organize", systemImage: "folder") { classify = chat }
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
                    ? "Temporary · " + store.model : store.connected ? store.model : "Choose model"
                )
                .font(.headline).lineLimit(1)
              }
              Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
            }.foregroundStyle(.primary).frame(minHeight: 44)
              .contentTransition(.opacity)
              .animation(reduced ? nil : .smooth(duration: 0.24), value: store.model)
          }.buttonStyle(MetalPress(compact: true))
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button("New chat", systemImage: "square.and.pencil", action: newChat)
            .keyboardShortcut("n")
          Menu {
            Button("New channel", systemImage: "number") { panel = .channel }
            Button("Scheduled jobs", systemImage: "calendar") { panel = .schedule }
            Button("Dashboard", systemImage: "square.grid.2x2") { dashboard = true }
            Button("Library", systemImage: "folder") { panel = .library }
            Button("Agents", systemImage: "person.2") { panel = .agents }
            Button("Graph", systemImage: "point.3.connected.trianglepath.dotted") {
              showingGraph = true
            }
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
            #if SWIFT_PACKAGE
              Section("Playground") {
                Toggle(isOn: $phoneWidth) {
                  Label("Phone width", systemImage: "iphone")
                }
              }
            #endif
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
  let showGraph: () -> Void
  let showDashboard: () -> Void
  let select: (Chat) -> Void
  let actions: (Chat) -> Actions
  @State private var query = ""
  @State private var editing: CollectionItem?
  @State private var selected: CollectionItem?
  private func collections(_ project: Bool) -> some View {
    let title = project ? "Projects" : "Folders"
    let rows = store.library.collections.filter {
      $0.project == project && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
    }
    return DisclosureGroup {
      ForEach(rows) { item in
        let chats = store.chats.filter { (project ? $0.projectID : $0.folderID) == item.id }
        DisclosureGroup {
          Button("New chat", systemImage: "square.and.pencil") {
            var chat = Chat()
            if project { chat.projectID = item.id } else { chat.folderID = item.id }
            select(chat)
          }
          ForEach(chats) { chat in
            Button {
              select(chat)
            } label: {
              Text(chat.title).lineLimit(1)
            }
            .contextMenu { actions(chat) }
          }
          Button("Manage", systemImage: "ellipsis.circle") { selected = item }
        } label: {
          HStack {
            Label(item.name, systemImage: item.symbol).lineLimit(1)
            Spacer()
            Text(chats.count.formatted()).font(.caption).foregroundStyle(.secondary)
          }
          .contextMenu {
            Button("Edit") { editing = item }
            Button("Manage chats") { selected = item }
          }
        }
      }
      Button(project ? "New project" : "New folder", systemImage: "plus") {
        editing = CollectionItem(
          project: project, symbol: project ? "square.stack.3d.up" : "folder")
      }.foregroundStyle(.secondary)
    } label: {
      Label(title, systemImage: project ? "square.stack.3d.up" : "folder")
    }
  }

  var body: some View {
    let matches = store.chats.filter {
      $0.matches(query) || ($0.category ?? "").localizedCaseInsensitiveContains(query)
    }
    List {
      Button(action: newChat) { Label("New chat", systemImage: "square.and.pencil") }
      Button("Dashboard", systemImage: "square.grid.2x2") { showDashboard() }
      Button("Scheduled jobs", systemImage: "calendar") { panel = .schedule }
      Button("Agents", systemImage: "person.2") { panel = .agents }
      Button("Graph", systemImage: "point.3.connected.trianglepath.dotted", action: showGraph)
      Section("Chats") {
        collections(false)
        collections(true)
        Button("All collections", systemImage: "tray.full") { panel = .library }
      }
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
                  .fill(.white.opacity(chat.id == store.current.id ? 0.10 : 0)).overlay {
                    if chat.id == store.current.id {
                      SilverSkin(radius: 15, phase: 0.7, strength: 0.55)
                    }
                  }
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
    .background {
      Rectangle().fill(.black.opacity(0.65)).glassEffect(.regular, in: .rect(cornerRadius: 0))
        .ignoresSafeArea()
    }
    .toolbarBackground(.hidden, for: .navigationBar)
    .sequelSheet(item: $editing) { CollectionEditor(store: store, item: $0) }
    .sequelSheet(item: $selected) { item in
      NavigationStack {
        CollectionContents(
          store: store, item: item,
          open: { chat in
            selected = nil
            select(chat)
          }
        )
        .toolbar { Button("Done") { selected = nil } }
      }
    }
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
