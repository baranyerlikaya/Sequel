import SwiftUI

struct Organizer: View {
  let store: Workspace
  var open: (Chat) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var editing: CollectionItem?
  @State private var share = false
  var body: some View {
    NavigationStack {
      List {
        ForEach([false, true], id: \.self) { projects in
          Section(projects ? "Projects" : "Folders") {
            ForEach(store.library.collections.filter { $0.project == projects }) { item in
              NavigationLink {
                CollectionContents(store: store, item: item, open: open)
              } label: {
                Label(item.name, systemImage: item.symbol)
              }.swipeActions { Button("Edit") { editing = item } }
            }
            if projects {
              Button("New project", systemImage: "plus") {
                editing = CollectionItem(project: true, symbol: "square.stack.3d.up")
              }
            } else if !store.library.collections.contains(where: { !$0.project }) {
              Text("Use Move to folder in a chat’s menu to create a folder.").foregroundStyle(
                .secondary)
            }
          }
        }
        let categories = Set(store.chats.compactMap(\.category)).sorted()
        if !categories.isEmpty {
          Section("Categories") {
            ForEach(categories, id: \.self) { category in
              NavigationLink {
                List(store.chats.filter { $0.category == category }) { chat in
                  Button(chat.title) { open(chat) }
                }.navigationTitle(category)
              } label: {
                Label(category, systemImage: "tag")
              }
            }
          }
        }
        Button("Receive project", systemImage: "lock.shield") { share = true }
      }.navigationTitle("Library")
        .sequelSheet(item: $editing) { CollectionEditor(store: store, item: $0) }
        .sequelSheet(isPresented: $share) { ProjectTransfer(store: store) }
    }
  }
}

struct CollectionContents: View {
  let store: Workspace
  let item: CollectionItem
  let open: (Chat) -> Void
  @State private var share = false
  @State private var adding = false
  @State private var query = ""
  private func contains(_ chat: Chat) -> Bool {
    (item.project ? chat.projectID : chat.folderID) == item.id
  }
  var body: some View {
    List {
      if !item.brief.isEmpty { Text(item.brief).foregroundStyle(.secondary) }
      Button("New chat", systemImage: "square.and.pencil") {
        var chat = Chat()
        if item.project { chat.projectID = item.id } else { chat.folderID = item.id }
        open(chat)
      }
      Button("Manage chats", systemImage: "plus.circle") { adding = true }
      if item.project {
        Button("Share encrypted copy", systemImage: "lock.shield") { share = true }
      }
      Section("Chats") {
        ForEach(store.chats.filter { contains($0) && $0.matches(query) }) { chat in
          Button {
            open(chat)
          } label: {
            Label(chat.title, systemImage: chat.members == nil ? "bubble.left" : "number")
          }
        }
      }
    }.navigationTitle(item.name).searchable(text: $query)
      .sequelSheet(isPresented: $share) { ProjectTransfer(store: store, project: item) }
      .sequelSheet(isPresented: $adding) {
        NavigationStack {
          List(store.chats) { chat in
            Button {
              var updated = chat
              let id = contains(chat) ? nil : item.id
              if item.project { updated.projectID = id } else { updated.folderID = id }
              store.save(updated)
            } label: {
              HStack {
                Text(chat.title).lineLimit(2)
                Spacer()
                if contains(chat) { Image(systemName: "checkmark") }
              }
            }
          }.navigationTitle("Manage chats").toolbar { Button("Done") { adding = false } }
        }
      }
  }
}

struct CollectionEditor: View {
  let store: Workspace
  @State var item: CollectionItem
  var onSave: ((CollectionItem) -> Void)? = nil
  @Environment(\.dismiss) private var dismiss
  @State private var confirm = false
  var body: some View {
    NavigationStack {
      Form {
        TextField("Name", text: $item.name)
        IconGrid(selection: $item.symbol)
        if item.project {
          TextField("Project description", text: $item.brief, axis: .vertical).lineLimit(3...10)
        }
        if store.library.collections.contains(where: { $0.id == item.id }) {
          Button("Delete and keep chats") { confirm = true }.confirmationDialog(
            "Remove this collection?", isPresented: $confirm, titleVisibility: .visible
          ) {
            Button("Delete", role: .destructive) {
              for var chat in store.chats
              where item.id == chat.folderID || item.id == chat.projectID {
                if item.project { chat.projectID = nil } else { chat.folderID = nil }
                store.save(chat)
              }
              if store.update({ $0.collections.removeAll { $0.id == item.id } }) { dismiss() }
            }
          }
        }
      }.navigationTitle(item.project ? "Project" : "Folder")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", systemImage: "xmark") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save", systemImage: "checkmark") {
              item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
              if store.update({ lib in
                lib.collections.removeAll { $0.id == item.id }
                lib.collections.append(item)
              }) {
                onSave?(item)
                dismiss()
              }
            }.disabled(item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
    }
  }
}

struct ClassifyChat: View {
  let store: Workspace
  @State var chat: Chat
  @Environment(\.dismiss) private var dismiss
  @State private var adding: CollectionItem?
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Project", selection: $chat.projectID) {
            Text("None").tag(nil as UUID?)
            ForEach(store.library.collections.filter { $0.project }) { item in
              Text(item.name).tag(Optional(item.id))
            }
          }
          Button("Create project") {
            adding = CollectionItem(project: true, symbol: "square.stack.3d.up")
          }
        }
        Section("Category") {
          TextField(
            "Category name",
            text: Binding(get: { chat.category ?? "" }, set: { chat.category = $0 }))
          ForEach(Set(store.chats.compactMap(\.category)).sorted(), id: \.self) { tag in
            Button(tag) { chat.category = tag }
          }
        }
      }.navigationTitle("Project and category").sequelSheet(item: $adding) {
        CollectionEditor(store: store, item: $0, onSave: { chat.projectID = $0.id })
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", systemImage: "xmark") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", systemImage: "checkmark") {
            if var latest = store.chats.first(where: { $0.id == chat.id }) {
              latest.projectID = chat.projectID
              let value = chat.category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
              latest.category = value.isEmpty ? nil : value
              store.save(latest)
            }
            dismiss()
          }
        }
      }
    }
  }
}

struct IconGrid: View {
  @Binding var selection: String
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  @Namespace private var space
  private static let symbols = [
    "number", "folder", "square.stack.3d.up", "briefcase", "book", "globe", "bookmark", "star",
    "house", "brain", "pencil", "leaf", "heart", "lightbulb", "sparkles", "bolt", "moon",
    "sun.max", "camera", "paintpalette", "music.note", "film", "gamecontroller",
    "laptopcomputer", "terminal", "curlybraces", "chart.bar", "graduationcap", "flask",
    "cross.case", "airplane", "map", "car", "figure.run", "fork.knife", "gift",
    "person.2", "lock", "flag", "target", "cloud", "waveform", "cpu",
  ]
  var body: some View {
    DisclosureGroup {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 4) {
        ForEach(Self.symbols, id: \.self) { symbol in
          Button {
            withAnimation(reduced || calm ? nil : .snappy(duration: 0.25)) { selection = symbol }
          } label: {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(.circle)
              .background {
                if selection == symbol {
                  Circle().fill(.primary.opacity(0.15)).matchedGeometryEffect(
                    id: "picked", in: space)
                }
              }
          }.buttonStyle(.plain).accessibilityAddTraits(selection == symbol ? .isSelected : [])
        }
      }.padding(.vertical, 6)
    } label: {
      Label("Icon", systemImage: selection)
        .contentTransition(reduced || calm ? .identity : .symbolEffect(.replace))
    }
  }
}
