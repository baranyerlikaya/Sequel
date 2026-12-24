import SwiftUI

enum Panel: String, Identifiable {
  case settings, models, attachments, channel, participants, agents, editor, usage,
    library, schedule, tools
  var id: String { rawValue }
  var fullPage: Bool {
    switch self {
    case .agents, .editor, .library, .usage, .schedule, .tools: true
    default: false
    }
  }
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
  @State private var columns: NavigationSplitViewVisibility = .all
  @State private var compactColumn: NavigationSplitViewColumn = .detail
  @State private var rename: Chat?
  @State private var folderChat: UUID?
  @State private var folderName = ""
  @State private var title = ""
  @State private var deletion: Chat?
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.accessibilityReduceMotion) private var systemMotion
  @AppStorage("calm") private var calm = false
  private var reduced: Bool { systemMotion || calm }
  @FocusState private var typing: Bool

  @State private var allowHistory = false
  private func route(_ full: Bool) -> Binding<Panel?> {
    Binding(
      get: { panel?.fullPage == full ? panel : nil },
      set: { value in
        if value != nil || panel?.fullPage == full { panel = value }
      })
  }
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
            guard phase == .active && (!locked || unlocked) else { return }
            await DeviceSync.shared.run(store)
          }
          .task(id: phase == .active && (!locked || unlocked)) {
            while phase == .active && (!locked || unlocked) && !Task.isCancelled {
              await ScheduleRunner.shared.check(store)
              do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
          }
          .onOpenURL { url in
            guard url.scheme == "sequel", panel == nil, !showingGraph else { return }
            switch url.host {
            case "new": if !store.busy { newChat() }
            case "graph": showingGraph = true
            case "agents": panel = .agents
            case "library", "dashboard": panel = .library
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
  private var navigation: some View {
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
  }

  private var pages: some View {
    navigation
      .fullScreenCover(isPresented: $showingGraph) {
        GraphView(store: store) { chat in
          showConversation()
          if store.current.id != chat.id { store.open(chat) }
        }
      }
      .sequelSheet(item: $classify) { ClassifyChat(store: store, chat: $0) }
      .fullScreenCover(item: route(true)) { item in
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
        default: EmptyView()
        }
      }
      .sequelSheet(item: route(false)) { item in
        switch item {
        case .channel, .participants:
          ChannelSheet(store: store, creating: item == .channel).halfPage()
        case .settings: SettingsView(store: store).halfPage()
        case .models: ModelPicker(store: store).halfPage()
        case .attachments: Attachments(store: store, panel: $panel).halfPage()
        default: EmptyView()
        }
      }
  }

  private var main: some View {
    @Bindable var state = store
    return
      pages
      .alert("Allow access to other chats?", isPresented: $allowHistory) {
        Button("Cancel", role: .cancel) {}
        Button("Allow for this chat") { store.setHistoryAccess(true) }
      } message: {
        Text(
          "Future prompts may send matching excerpts from other saved chats to the selected model, including agents and backup providers. Temporary chats are excluded. Turn off access here at any time."
        )
      }
      .alert("New folder", isPresented: present($folderChat)) {
        TextField("Folder name", text: $folderName)
        Button("Cancel", role: .cancel) {}
        Button("Move chat") {
          if let id = folderChat { store.fileChat(id, inFolderNamed: folderName) }
        }.disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
      showGraph: { showingGraph = true },
      select: { chat in
        showConversation()
        if store.current.id != chat.id { store.open(chat) }
      },
      actions: { chat in
        chatActions(chat)
      })
  }

  @ViewBuilder private func chatActions(_ chat: Chat) -> some View {
    Menu("Move to folder", systemImage: "folder") {
      Button("New folder…", systemImage: "folder.badge.plus") {
        folderName = ""
        folderChat = chat.id
      }
      ForEach(store.library.collections.filter { !$0.project }) { folder in
        Button(folder.name) { store.moveChat(chat.id, toFolder: folder.id) }
          .disabled(chat.folderID == folder.id)
      }
      if chat.folderID != nil {
        Button("Remove from folder", systemImage: "folder.badge.minus") {
          store.moveChat(chat.id, toFolder: nil)
        }
      }
    }
    Button("Project and category", systemImage: "tag") { classify = chat }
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
              if store.historyAllowed {
                Image(systemName: "bubble.left.and.bubble.right").font(.caption).accessibilityLabel(
                  "Chat access enabled")
              }
              Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
            }.foregroundStyle(.primary).frame(minHeight: 44)
              .contentTransition(.opacity)
              .animation(reduced ? nil : .smooth(duration: 0.24), value: store.model)
          }.buttonStyle(.glass)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button("New chat", systemImage: "square.and.pencil", action: newChat)
            .keyboardShortcut("n")
          Button {
            store.open(temporary: !store.temporary)
          } label: {
            Label(
              store.temporary ? "Exit temporary chat" : "Temporary chat",
              systemImage: store.temporary
                ? "checkmark.circle.fill" : "bubble.left.and.text.bubble.right")
          }.disabled(store.busy)
          Menu {
            if !store.temporary {
              if store.historyAllowed {
                Button("Revoke chat access", systemImage: "lock.fill") {
                  store.setHistoryAccess(false)
                }
              } else {
                Button("Use other chats…", systemImage: "bubble.left.and.bubble.right") {
                  allowHistory = true
                }
              }
            }
            if store.current.members != nil {
              Button("Change model", systemImage: "cpu") { panel = .models }
            }
            if (!store.current.messages.isEmpty || store.current.members != nil) && !store.temporary
            {
              Section(store.current.title) { chatActions(store.current) }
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
  let select: (Chat) -> Void
  let actions: (Chat) -> Actions
  @State private var query = ""
  @State private var editing: CollectionItem?
  @State private var selected: CollectionItem?
  private var projects: some View {
    DisclosureGroup {
      ForEach(store.library.collections.filter { $0.project }) { project in
        Button {
          selected = project
        } label: {
          Label(project.name, systemImage: project.symbol).lineLimit(1)
        }.contextMenu { Button("Edit") { editing = project } }
      }
      Button("New project", systemImage: "plus") {
        editing = CollectionItem(project: true, symbol: "square.stack.3d.up")
      }
    } label: {
      Label("Projects", systemImage: "square.stack.3d.up")
    }
  }

  private func folder(_ item: CollectionItem, chats: [Chat]) -> some View {
    DisclosureGroup {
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
      Label(item.name, systemImage: item.symbol).lineLimit(1)
        .contextMenu { Button("Edit") { editing = item } }
    }
  }

  var body: some View {
    let matchingIDs = Set(
      store.library.collections.filter {
        !query.isEmpty && $0.name.localizedCaseInsensitiveContains(query)
      }.map(\.id))
    let matches = store.chats.filter { chat in
      chat.matches(query) || (chat.category ?? "").localizedCaseInsensitiveContains(query)
        || chat.folderID.map(matchingIDs.contains) == true
        || chat.projectID.map(matchingIDs.contains) == true
    }
    List {
      Button(action: newChat) { Label("New chat", systemImage: "square.and.pencil") }
      if query.isEmpty {
        projects
        DisclosureGroup {
          Button("Scheduled jobs", systemImage: "calendar") { panel = .schedule }
          Button("Agents", systemImage: "person.2") { panel = .agents }
          Button("Graph", systemImage: "point.3.connected.trianglepath.dotted", action: showGraph)
          Button("Library", systemImage: "tray.full") { panel = .library }
          Button(action: newChannel) { Label("New channel", systemImage: "number") }
        } label: {
          Label("Tools", systemImage: "square.grid.2x2")
        }
      }
      let folders = store.library.collections.filter { !$0.project }
      let folderIDs = Set(folders.map(\.id))
      let byFolder = Dictionary(grouping: matches) { $0.folderID }
      if query.isEmpty && !folders.isEmpty {
        Section("Chats") {
          ForEach(folders) { item in
            folder(item, chats: byFolder[item.id] ?? [])
          }
        }
      }
      let channels = matches.filter {
        $0.members != nil
          && (!query.isEmpty || $0.pinned || $0.folderID.map(folderIDs.contains) != true)
      }.sorted { $0.pinned && !$1.pinned }
      if !channels.isEmpty {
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
        } header: {
          Text("Channels")
        }
      }
      ForEach([true, false], id: \.self) { pinned in
        let group = matches.filter { chat in
          chat.members == nil && chat.pinned == pinned
            && (pinned || !query.isEmpty || chat.folderID.map(folderIDs.contains) != true)
        }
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
    .background {
      Rectangle().fill(.black.opacity(0.65)).glassEffect(.regular, in: .rect(cornerRadius: 0))
        .ignoresSafeArea()
    }
    .toolbarBackground(.hidden, for: .navigationBar)
    .sequelSheet(item: $editing) { CollectionEditor(store: store, item: $0) }
    .fullScreenCover(item: $selected) { item in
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
    .safeAreaInset(edge: .bottom) {
      HStack {
        Spacer()
        Button {
          panel = .settings
        } label: {
          Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
            .font(.body).frame(width: 44, height: 44).contentShape(Circle())
        }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
          .keyboardShortcut(",")
      }.padding(.horizontal, 16).padding(.bottom, 8)
    }
  }
}
