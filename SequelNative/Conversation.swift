import FoundationModels
import SwiftUI
import UIKit

struct Conversation: View {
  @Bindable var store: Workspace
  @Binding var panel: Panel?
  var typing: FocusState<Bool>.Binding
  @State private var nearEnd = true
  @State private var speech = Dictation()
  @State private var snapshot = ""
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.scenePhase) private var phase
  @Environment(\.isEnabled) private var active

  private var empty: Bool { store.current.messages.isEmpty }
  private var centered: Bool { empty && width == .regular && !typing.wrappedValue }
  private var motion: Animation? { reduced ? nil : .snappy(duration: 0.26) }

  var body: some View {
    Group {
      if empty {
        VStack(spacing: 0) {
          Spacer(minLength: 0)
          if !typing.wrappedValue {
            welcome.transition(.opacity)
          }
          if !centered { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
      } else {
        timeline.id(store.current.id)
          .transition(reduced ? .identity : .opacity)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 0) {
        composer
          .frame(maxWidth: 728)
          .padding(.horizontal, 14)
          .padding(.bottom, 8)
        if centered { Spacer(minLength: 0).frame(maxHeight: 290) }
      }
    }
    .background(Color.black.ignoresSafeArea())
    .animation(motion, value: centered)
    .animation(motion, value: empty)
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: store.current.id)
    .onChange(of: store.current.id) { _, _ in
      nearEnd = true
      speech.stop()
    }
    .onChange(of: phase) { _, next in if next != .active { speech.stop() } }
    .onChange(of: active) { _, enabled in if !enabled { speech.stop() } }
    .onChange(of: panel) { _, newPanel in if newPanel != nil { speech.stop() } }
    .onDisappear { speech.stop() }
  }

  private var welcome: some View {
    ViewThatFits(in: .vertical) {
      VStack(spacing: 20) {
        if store.current.members != nil {
          Text("# " + store.current.title).font(.title.bold())
          if store.team.isEmpty {
            Button("Add agents") { panel = .participants }.buttonStyle(.glass)
          } else {
            Text(store.team.map(\.name).joined(separator: " · "))
              .foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center)
            Button("Channel settings") { panel = .participants }.buttonStyle(.plain)
          }
        } else {
          Text(store.temporary ? "Temporary chat" : "What can I help with?")
            .font(.title.weight(.semibold)).multilineTextAlignment(.center)
          if store.temporary {
            Text("This chat won’t appear in history. A connected provider may retain messages.")
              .foregroundStyle(.secondary).multilineTextAlignment(.center)
          } else {
            Button {
              panel = .channel
            } label: {
              Label("New channel", systemImage: "number")
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .frame(minHeight: 44)
            }.buttonStyle(.plain)
          }
        }
        if !store.connected && !SystemLanguageModel.default.isAvailable {
          Button("Connect a model") { panel = .settings }
            .font(.subheadline.weight(.medium)).tint(.white).buttonStyle(.glass)
        }
      }.padding(.horizontal, 16).padding(.bottom, 24)
      Text("Sequel").font(.headline)
    }
  }

  private var timeline: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 26) {
          ForEach(store.visibleMessages) { item in
            message(item)
              .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 5)))
          }
          if !store.busy
            && ((store.current.members == nil && store.current.messages.last?.fromUser == true)
              || !store.remaining.isEmpty)
          {
            Button("Retry", systemImage: "arrow.clockwise") { store.generate() }
              .buttonStyle(.glass)
          }
          Color.clear.frame(height: 1).id("end")
        }
        .padding(.top, 20)
        .animation(reduced ? nil : .easeOut(duration: 0.19), value: store.current.messages.last?.id)
        .frame(maxWidth: 720, alignment: .leading)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.interactively)
      .defaultScrollAnchor(.bottom, for: .initialOffset)
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.contentSize.height + geometry.contentInsets.bottom - geometry.visibleRect.maxY < 90
      } action: { _, value in
        nearEnd = value
      }
      .onChange(of: store.current.messages.count) { _, _ in
        if nearEnd || store.current.messages.last?.fromUser == true {
          withAnimation(motion) { reader.scrollTo("end", anchor: .bottom) }
        }
      }
      .onChange(of: store.partial) { _, _ in
        if nearEnd { reader.scrollTo("end", anchor: .bottom) }
      }
      .overlay(alignment: .bottom) {
        if !nearEnd {
          Button("Latest", systemImage: "arrow.down") {
            withAnimation(motion) { reader.scrollTo("end", anchor: .bottom) }
          }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
            .padding(.bottom, 8).transition(.opacity)
        }
      }
    }
  }

  private func message(_ item: Message) -> some View {
    VStack(alignment: item.fromUser ? .trailing : .leading, spacing: 10) {
      if let agent = item.agent {
        Text(agent.name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
      }
      Group {
        if item.fromUser {
          VStack(alignment: .trailing, spacing: 6) {
            if let data = item.photo, let uiImage = UIImage(data: data) {
              Image(uiImage: uiImage).resizable().scaledToFit().frame(maxHeight: 212)
                .clipShape(.rect(cornerRadius: 20))
            }
            Text(item.text).lineSpacing(3).padding(.horizontal, 16).padding(.vertical, 11)
              .background(.white.opacity(0.105), in: .rect(cornerRadius: 22))
          }.padding(.leading, 44)
        } else if store.busy && item.id == store.responseID && item.text.isEmpty {
          Image(systemName: "circle.fill").font(.caption)
            .symbolEffect(.pulse, isActive: !reduced)
            .frame(minHeight: 24)
            .accessibilityLabel("Thinking")
        } else {
          answer(item.text)
        }
      }
      .contextMenu {
        if !item.text.isEmpty {
          Button("Copy", systemImage: "doc.on.doc") { copy(item.text) }
          Button(
            item.fromUser ? "Edit as new chat" : "Try again",
            systemImage: item.fromUser ? "pencil" : "arrow.clockwise"
          ) {
            store.branch(at: item)
            typing.wrappedValue = item.fromUser
          }.disabled(store.busy)
          ShareLink(item: item.text)
        }
      }
      if !item.fromUser && item.id == store.current.messages.last?.id && !store.busy {
        HStack(spacing: 0) {
          Button("Copy", systemImage: "doc.on.doc") { copy(item.text) }
          Button("Try again", systemImage: "arrow.clockwise") { store.branch(at: item) }
          ShareLink(item: item.text) { Label("Share", systemImage: "square.and.arrow.up") }
        }.labelStyle(.iconOnly).font(.subheadline).foregroundStyle(.secondary)
          .buttonStyle(ReplyControlStyle())
      }
    }.frame(maxWidth: .infinity, alignment: item.fromUser ? .trailing : .leading)
  }

  private func answer(_ text: String) -> some View {
    let formatted = try? AttributedString(
      markdown: text,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    return Text(formatted ?? AttributedString(text)).lineSpacing(5)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func copy(_ value: String) {
    UIPasteboard.general.string = value
    UINotificationFeedbackGenerator().notificationOccurred(.success)
  }

  private var composer: some View {
    HStack(alignment: .bottom, spacing: 0) {
      Button {
        speech.stop()
        typing.wrappedValue = false
        panel = .attachments
      } label: {
        Label("Add", systemImage: "plus").font(.title3).labelStyle(.iconOnly)
          .frame(width: 46, height: 52).contentShape(Rectangle())
      }
      VStack(alignment: .leading, spacing: 0) {
        if let data = store.photo, let image = UIImage(data: data) {
          Button {
            store.photo = nil
          } label: {
            Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64)
              .clipShape(.rect(cornerRadius: 12))
              .overlay(alignment: .topTrailing) { Image(systemName: "xmark.circle.fill") }
          }.accessibilityLabel("Remove photo").padding(.top, 12).padding(.leading, 14)
        }
        HStack(alignment: .bottom, spacing: 4) {
          TextField(
            speech.listening
              ? String(localized: "Listening…")
              : store.current.members == nil
                ? String(localized: "Ask anything") : "#" + store.current.title,
            text: $store.draft, axis: .vertical
          )
          .lineLimit(1...6).focused(typing).padding(.leading, 2).padding(.vertical, 15)
          .disabled(speech.listening)
          if store.current.members != nil && !store.team.isEmpty && !store.busy && !speech.listening
          {
            Menu {
              Button("Everyone", systemImage: "person.2") {
                store.address(nil)
                typing.wrappedValue = true
              }
              ForEach(store.team) { agent in
                Button(agent.name) {
                  store.address(agent)
                  typing.wrappedValue = true
                }
              }
            } label: {
              Image(systemName: "at").frame(width: 44, height: 52).contentShape(Rectangle())
            }.accessibilityLabel("Choose an agent")
          }
          Button(action: performAction) {
            Image(systemName: actionIcon).font(.body.bold())
              .foregroundStyle(.black)
              .frame(width: 36, height: 36).background(.white, in: .circle)
              .frame(width: 52, height: 52).contentShape(Rectangle())
              .contentTransition(reduced ? .identity : .symbolEffect(.replace))
          }
          .accessibilityLabel(Text(actionTitle))
          .keyboardShortcut(
            store.canSend && !store.busy && !speech.listening
              ? KeyboardShortcut(.return, modifiers: .command) : nil
          )
          .disabled(store.current.members != nil && store.team.isEmpty)
        }
      }
    }
    .foregroundStyle(.white)
    .buttonStyle(.plain)
    .glassEffect(.regular, in: .rect(cornerRadius: 27))
    .sensoryFeedback(.selection, trigger: store.addressed?.id)
    .animation(motion, value: store.photo != nil)
    .animation(reduced ? nil : .smooth(duration: 0.2), value: actionIcon)

  }

  private var actionIcon: String {
    if store.busy { return "stop.fill" }
    if speech.listening { return "checkmark" }
    return store.canSend ? "arrow.up" : "waveform"
  }

  private var actionTitle: LocalizedStringKey {
    if store.busy { return "Stop" }
    if speech.listening { return "Finish dictation" }
    return store.canSend ? "Send" : "Dictate"
  }

  private func performAction() {
    if store.busy {
      store.stop()
    } else if speech.listening {
      speech.stop()
    } else if store.canSend {
      if !store.connected && !SystemLanguageModel.default.isAvailable {
        panel = .settings
      } else {
        store.send()
      }
    } else {
      snapshot = store.draft
      speech.start { text in
        store.draft = snapshot + text
      } failure: {
        store.error = $0
      }
    }
  }
}

private struct ReplyControlStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.frame(width: 44, height: 44).contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.45 : 1)
  }
}
