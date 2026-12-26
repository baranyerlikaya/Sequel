import FoundationModels
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct Attachments: View {
  let store: Workspace
  @Binding var panel: Panel?
  @State private var photo: PhotosPickerItem?
  @State private var importing = false
  @State private var error: String?
  @State private var job: Schedule?

  var body: some View {
    NavigationStack {
      List {
        Section {
          PhotosPicker(selection: $photo, matching: .images) {
            Label("Photo", systemImage: "photo")
          }.disabled(store.needsDevice)
          if !store.temporary {
            NavigationLink {
              ChannelContextPicker(store: store, close: { panel = nil })
            } label: {
              Label("Channel context", systemImage: "number")
            }
          }
          Button("PDF or text file", systemImage: "doc") { importing = true }
          NavigationLink {
            InsertText(store: store, notes: true, close: { panel = nil })
          } label: {
            Label("Graph note", systemImage: "point.3.connected.trianglepath.dotted")
          }
        }
        Section {
          Button("Expand draft", systemImage: "arrow.up.left.and.arrow.down.right") {
            panel = .draft
          }
          NavigationLink {
            InsertText(store: store, notes: false, close: { panel = nil })
          } label: {
            Label("Saved snippets", systemImage: "text.quote")
          }
          Button("Use a tool", systemImage: "wrench.and.screwdriver") { panel = .tools }
          if !store.draft.isEmpty && !store.temporary {
            Button("Create job from draft", systemImage: "calendar.badge.plus") {
              job = Schedule(
                title: String(store.draft.prefix(40)), prompt: store.draft, action: .model)
            }
          }
        }
        if store.needsDevice {
          Text("Choose a connected vision model for photos.").font(.footnote).foregroundStyle(
            .secondary)
        }
        if let error { Text(error).foregroundStyle(.primary) }
      }
      .scrollContentBackground(.hidden)
      .navigationTitle("Add to chat").navigationBarTitleDisplayMode(.inline)
      .sequelSheet(item: $job) { item in
        JobEditor(store: store, item: item) { saved in
          AppSession.refresh(store.library.tasks)
          Task { await ScheduleRunner.notify(saved, requestPermission: true) }
          panel = nil
        }
      }
      .fileImporter(
        isPresented: $importing,
        allowedContentTypes: [.plainText, .json, .commaSeparatedText, .pdf]
      ) { result in
        do {
          let url = try result.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          if url.pathExtension.lowercased() == "pdf" {
            guard let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              bytes <= 15_000_000,
              let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount <= 200
            else {
              error = "Choose an unlocked PDF up to 15 MB and 200 pages."
              return
            }
            var text = ""
            for page in 0..<pdf.pageCount {
              text += "\n" + (pdf.page(at: page)?.string ?? "")
              if text.utf8.count > 100_000 {
                error = "Choose a shorter PDF with up to 100 KB of text."
                return
              }
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
              error = "This PDF has no selectable text."
              return
            }
            store.draft += "\n" + url.lastPathComponent + text
            panel = nil
            return
          }
          let file = try FileHandle(forReadingFrom: url)
          defer { try? file.close() }
          let data = try file.read(upToCount: 100_001) ?? Data()
          guard data.count <= 100_000, let text = String(data: data, encoding: .utf8) else {
            error = String(localized: "Choose a UTF-8 text file under 100 KB.")
            return
          }
          store.draft += "\n" + url.lastPathComponent + "\n" + text
          panel = nil
        } catch { self.error = error.localizedDescription }
      }
      .task(id: photo) {
        guard let photo else { return }
        do {
          guard let data = try await photo.loadTransferable(type: Data.self),
            let image = UIImage(data: data),
            let thumbnail = await image.byPreparingThumbnail(
              ofSize: CGSize(width: 1440, height: 1440)),
            let jpeg = thumbnail.jpegData(compressionQuality: 0.82)
          else {
            error = String(localized: "Couldn’t load photo.")
            return
          }
          try Task.checkCancellation()
          store.photo = jpeg
          panel = nil
        } catch { self.error = error.localizedDescription }
      }
    }.tint(.white)
  }
}

struct DraftEditor: View {
  @Bindable var store: Workspace
  var finish: () -> Void = {}
  @Environment(\.dismiss) private var dismiss
  @FocusState private var typing: Bool
  @State private var speech = Dictation()
  @State private var issue = ""
  @State private var confirm = false
  @State private var saving = false
  @State private var name = ""
  @Environment(\.scenePhase) private var phase
  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 12) {
        TextEditor(text: $store.draft).focused($typing).scrollContentBackground(.hidden)
          .font(.body).lineSpacing(5).disabled(speech.listening)
        if !issue.isEmpty { Text(issue).font(.footnote) }
        HStack {
          Text("\(store.draft.count) characters").font(.caption).monospacedDigit().foregroundStyle(
            .secondary)
          Spacer()
          Button(
            speech.listening ? "Stop" : "Dictate",
            systemImage: speech.listening ? "stop.fill" : "mic"
          ) {
            if speech.listening {
              speech.stop()
            } else {
              let original = store.draft + (store.draft.isEmpty ? "" : " ")
              speech.start {
                store.draft = original + $0
              } failure: {
                issue = $0
              }
            }
          }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
          Menu {
            if !store.temporary {
              Button("Save snippet", systemImage: "bookmark") { saving = true }
            }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = store.draft }
            Button("Clear", systemImage: "trash", role: .destructive) { confirm = true }
          } label: {
            Label("Draft actions", systemImage: "ellipsis").labelStyle(.iconOnly).frame(
              width: 30, height: 30)
          }
          .buttonStyle(.glass).disabled(store.draft.isEmpty || speech.listening)
        }
      }.padding(.horizontal, 20).padding(.bottom, 10).background(.black)
        .navigationTitle("Draft").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          Button("Done") {
            speech.stop()
            finish()
          }.keyboardShortcut(.escape, modifiers: [])
        }
        .onAppear { typing = true }.onDisappear { speech.stop() }
        .onChange(of: phase) { _, next in if next != .active { speech.stop() } }
        .confirmationDialog("Clear the draft?", isPresented: $confirm, titleVisibility: .visible) {
          Button("Clear", role: .destructive) { store.draft = "" }
        }
        .alert("Save snippet", isPresented: $saving) {
          TextField("Name", text: $name)
          Button("Cancel", role: .cancel) {}
          Button("Save") {
            let note = GraphNote(
              title: name.isEmpty ? String(store.draft.prefix(35)) : name, text: store.draft)
            if store.update({ $0.snippets = [note] + ($0.snippets ?? []) }) {
              issue = "Saved to snippets."
            }
          }
        }
    }
  }
}

private struct InsertText: View {
  let store: Workspace
  let notes: Bool
  let close: () -> Void
  @State private var graphNotes: [GraphNote] = []
  @State private var query = ""
  @State private var issue = ""
  var body: some View {
    let source = notes ? graphNotes : store.library.snippets ?? []
    let rows = source.filter {
      query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        || $0.text.localizedCaseInsensitiveContains(query)
    }
    List {
      if !issue.isEmpty { Text(issue) }
      if rows.isEmpty {
        Text(
          notes
            ? "No matching notes. Add a note in Graph."
            : "No matching snippets. Expand a draft to save one."
        ).foregroundStyle(.secondary)
      }
      ForEach(rows) { note in
        Button {
          let prefix = store.draft.isEmpty ? "" : "\n\n"
          store.draft += prefix + (notes ? note.title + "\n" : "") + note.text
          close()
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            Text(note.title).font(.headline)
            Text(note.text).lineLimit(3).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
          .swipeActions {
            if !notes {
              Button("Delete", role: .destructive) {
                store.update { $0.snippets?.removeAll { $0.id == note.id } }
              }
            }
          }
      }
    }.navigationTitle(notes ? "Insert note" : "Insert snippet").searchable(text: $query)
      .task {
        if notes {
          do { graphNotes = try GraphDocument.read(at: store.graphFile).notes } catch {
            issue = error.localizedDescription
          }
        }
      }
  }
}

private struct ChannelContextPicker: View {
  let store: Workspace
  let close: () -> Void
  var body: some View {
    let channels = store.chats.filter { $0.members != nil }
    List(channels) { channel in
      NavigationLink {
        let names = store.resolve(channel.members ?? []).map(\.name).joined(separator: ", ")
        let lines = channel.messages.suffix(12).map {
          $0.author + ": " + String($0.text.prefix(420))
        }
        let preview = (["#" + channel.title, "Agents (lead first) · " + names] + lines).joined(
          separator: "\n")
        ScrollView {
          Text(verbatim: preview).textSelection(.enabled).frame(
            maxWidth: .infinity, alignment: .leading
          ).padding()
        }
        .safeAreaInset(edge: .bottom) {
          VStack {
            Text("This text will be part of your message when you send it.").font(.footnote)
              .foregroundStyle(.secondary)
            Button("Insert into draft") {
              store.draft += (store.draft.isEmpty ? "" : "\n\n") + preview + "\n"
              close()
            }.buttonStyle(.glass)
          }.padding().frame(maxWidth: .infinity).background(.regularMaterial)
        }.navigationTitle("Preview")
      } label: {
        Label(channel.title, systemImage: channel.symbol ?? "number")
      }
    }.navigationTitle("Channel context")
      .overlay {
        if channels.isEmpty { ContentUnavailableView("No channels", systemImage: "number") }
      }
  }
}
