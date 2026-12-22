import FoundationModels
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ModelPicker: View {
  let store: Workspace
  @Binding var panel: Panel?

  var body: some View {
    NavigationStack {
      List {
        Button {
          store.selectModel(remote: false)
          panel = nil
        } label: {
          row(
            "On device", "apple.logo", !store.connected,
            SystemLanguageModel.default.isAvailable
              ? "Apple Intelligence" : String(localized: "Unavailable on this device"))
        }
        if let url = store.connection.url {
          Button {
            store.selectModel(remote: true)
            panel = nil
          } label: {
            row(
              LocalizedStringKey(store.connection.model), "cloud", store.connected, url.host ?? "")
          }
        }
        Button {
          panel = .settings
        } label: {
          Label("Model settings", systemImage: "slider.horizontal.3")
        }
      }.scrollContentBackground(.hidden).navigationTitle("Choose a model")
        .navigationBarTitleDisplayMode(.inline)
    }.tint(.white)
  }

  private func row(_ title: LocalizedStringKey, _ icon: String, _ active: Bool, _ detail: String)
    -> some View
  {
    HStack {
      Image(systemName: icon).frame(width: 30)
      VStack(alignment: .leading) {
        Text(title)
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      if active { Image(systemName: "checkmark") }
    }
  }
}

struct SettingsView: View {
  let store: Workspace
  @State private var service = Connection()
  @State private var key = ""
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Label("Apple Intelligence", systemImage: "apple.logo")
          Text(
            SystemLanguageModel.default.isAvailable
              ? "Ready on this device" : "Unavailable on this device"
          )
          .font(.footnote).foregroundStyle(.secondary)
        }
        Section {
          TextField(
            "HTTPS base URL", text: $service.endpoint, prompt: Text("https://example.com/v1")
          )
          .keyboardType(.URL)
          .onChange(of: service.endpoint) { oldValue, newValue in
            if oldValue == store.connection.endpoint && newValue != oldValue { key = "" }
          }
          TextField("Model ID", text: $service.model)
          SecureField("API key (optional)", text: $key)
        } header: {
          Text("Connected model")
        } footer: {
          Text(
            "Use a Chat Completions endpoint. When selected, this provider receives the conversation and attachments with each request. Keys stay in Keychain."
          )
        }
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        if let error { Text(error).foregroundStyle(.primary) }
        Button("Save and use model") {
          do {
            try store.configure(service, key: key)
            dismiss()
          } catch { self.error = error.localizedDescription }
        }.disabled(service.url == nil)
        if store.connection.url != nil {
          Button("Remove connection", role: .destructive) {
            do {
              try store.disconnect()
              dismiss()
            } catch { self.error = error.localizedDescription }
          }
        }
      }.scrollContentBackground(.hidden).background(Color.black).navigationTitle("Settings")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
          }
        }
    }
    .onAppear {
      service = store.connection
      do { key = try Keychain.read(service.endpoint) } catch {
        self.error = error.localizedDescription
      }
    }
  }
}

struct Attachments: View {
  let store: Workspace
  @Binding var panel: Panel?
  @State private var photo: PhotosPickerItem?
  @State private var importing = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      List {
        PhotosPicker(selection: $photo, matching: .images) {
          Label("Add photo", systemImage: "photo")
        }.disabled(!store.connected)
        Button {
          importing = true
        } label: {
          Label("Add text file", systemImage: "doc")
        }
        Button {
          panel = .models
        } label: {
          HStack {
            Label("Change model", systemImage: "slider.horizontal.3")
            Spacer()
            Text(store.model).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        if !store.connected {
          Text("Choose a connected vision model for photos.").font(.footnote).foregroundStyle(
            .secondary)
        }
        if let error { Text(error).foregroundStyle(.primary) }
      }
      .scrollContentBackground(.hidden)
      .navigationTitle("Add to chat").navigationBarTitleDisplayMode(.inline)
      .fileImporter(
        isPresented: $importing, allowedContentTypes: [.plainText, .json, .commaSeparatedText]
      ) { result in
        do {
          let url = try result.get()
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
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
