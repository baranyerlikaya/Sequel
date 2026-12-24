import FoundationModels
import SwiftUI
import UIKit

struct Conversation: View {
  @Bindable var store: Workspace
  @Binding var panel: Panel?
  var typing: FocusState<Bool>.Binding
  @State private var expanded = false
  @State private var nearEnd = true
  @State private var speech = Dictation()
  @State private var snapshot = ""
  @State private var modelAvailable: Bool?
  @Environment(\.accessibilityReduceMotion) private var systemMotion
  @AppStorage("calm") private var calm = false
  private var reduced: Bool { systemMotion || calm }
  @Environment(\.horizontalSizeClass) private var width
  @Environment(\.scenePhase) private var phase
  @Environment(\.isEnabled) private var active

  @AppStorage("touch") private var touch = true
  @AppStorage("follow") private var follow = true
  @AppStorage("chatScale") private var fontScale = 1.0
  @AppStorage("spacing") private var spacing = 5.0
  @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17
  @State private var copied: UUID?
  @State private var graphNote: GraphNote?
  @State private var noteFailure: String?
  @State private var savedNotice = false
  private var empty: Bool { store.current.messages.isEmpty }
  private var centered: Bool { empty && width == .regular && !typing.wrappedValue }
  private var motion: Animation? { reduced ? nil : .snappy(duration: 0.26) }

  var body: some View {
    Group {
      if empty {
        VStack(spacing: 0) {
          Spacer(minLength: 0)
          if !typing.wrappedValue {
            welcome.transition(reduced ? .opacity : .arrival())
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
    .background { Color.black.ignoresSafeArea() }
    .animation(motion, value: typing.wrappedValue)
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
    .task(id: phase) {
      guard phase == .active else { return }
      await Task.yield()
      modelAvailable = SystemLanguageModel.default.isAvailable
    }
    .fullScreenCover(isPresented: $expanded) { DraftEditor(store: store) }
    .sequelSheet(item: $graphNote) { note in
      NoteEditor(note: note, exists: false) { edited in
        guard let edited else { return }
        do {
          var doc = try GraphDocument.read(at: store.graphFile)
          doc.notes.insert(edited, at: 0)
          doc.links.insert(GraphEdge(edited.id.uuidString, store.current.id.uuidString))
          try doc.save(to: store.graphFile)
          savedNotice = true
          graphNote = nil
        } catch { noteFailure = error.localizedDescription }
      }
      .alert(
        "Couldn’t save note",
        isPresented: Binding(get: { noteFailure != nil }, set: { if !$0 { noteFailure = nil } })
      ) {
        Button("OK") { noteFailure = nil }
      } message: {
        Text(noteFailure ?? "")
      }
    }
    .overlay(alignment: .top) {
      if savedNotice {
        Label("Linked in Graph", systemImage: "checkmark").font(.callout)
          .padding(.horizontal, 18).padding(.vertical, 12).glassEffect()
          .transition(reduced ? .identity : .arrival())
          .task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { savedNotice = false }
          }
      }
    }
    .animation(motion, value: savedNotice)
    .onDisappear { speech.stop() }
  }

  private var welcome: some View {
    ViewThatFits(in: .vertical) {
      VStack(spacing: 20) {
        if store.current.members != nil {
          Text("# " + store.current.title).font(.title.bold())
          if store.team.isEmpty {
            Button("Add agents") { panel = .participants }.buttonStyle(MetalPress())
          } else {
            Text(store.team.map(\.name).joined(separator: " · "))
              .foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center)
            Button("Channel settings") { panel = .participants }.buttonStyle(.plain)
          }
        } else {
          if !store.temporary { SequelMark(reduced: reduced, size: width == .regular ? 156 : 118) }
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
        if store.requiresAvailableDevice && modelAvailable == false {
          Button("Connect a model") { panel = .models }
            .font(.subheadline.weight(.medium)).tint(.white).buttonStyle(MetalPress())
        }
      }.padding(.horizontal, 16).padding(.bottom, 24)
      SequelMark(reduced: reduced, size: 52)
    }
  }

  private var timeline: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 26) {
          ForEach(store.visibleMessages) { item in
            message(item)
              .transition(reduced ? .identity : .arrival(user: item.fromUser))
          }
          if !store.busy
            && ((store.current.members == nil && store.current.messages.last?.fromUser == true)
              || !store.remaining.isEmpty)
          {
            Button("Retry", systemImage: "arrow.clockwise") { store.generate() }
              .buttonStyle(MetalPress())
          }
          Color.clear.frame(height: 1).id("end")
        }
        .padding(.top, 20)
        .animation(
          reduced ? nil : .spring(duration: 0.36, bounce: 0.09),
          value: store.visibleMessages.last?.id
        )
        .animation(reduced ? nil : .easeOut(duration: 0.24), value: store.busy)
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
        if (nearEnd && follow) || store.current.messages.last?.fromUser == true {
          withAnimation(motion) { reader.scrollTo("end", anchor: .bottom) }
        }
      }
      .onChange(of: store.partial) { _, _ in
        if follow && nearEnd { reader.scrollTo("end", anchor: .bottom) }
      }
      .overlay(alignment: .bottom) {
        if !nearEnd {
          Button("Latest", systemImage: "arrow.down") {
            withAnimation(motion) { reader.scrollTo("end", anchor: .bottom) }
          }.labelStyle(.iconOnly).buttonStyle(MetalPress()).buttonBorderShape(.circle)
            .padding(.bottom, 8).transition(.opacity)
        }
      }
    }
  }

  private func message(_ item: Message) -> some View {
    VStack(alignment: item.fromUser ? .trailing : .leading, spacing: 10) {
      if let agent = item.agent {
        HStack(spacing: 9) {
          AgentAvatar(
            style: store.agents.first { $0.id == agent.id }?.style ?? AgentStyle(), size: 29,
            speaking: store.busy && item.id == store.responseID)
          VStack(alignment: .leading, spacing: 2) {
            Text(agent.name).font(.subheadline.weight(.semibold))
            if let backup = item.backupUsed {
              Text("Backup · " + backup).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      Group {
        if item.fromUser {
          VStack(alignment: .trailing, spacing: 6) {
            if let data = item.photo, let uiImage = UIImage(data: data) {
              Image(uiImage: uiImage).resizable().scaledToFit().frame(maxHeight: 212)
                .clipShape(.rect(cornerRadius: 20))
            }
            Text(item.text).font(.system(size: size * fontScale)).lineSpacing(max(1, spacing - 2))
              .padding(.horizontal, 16).padding(.vertical, 11)
              .background(Alloy.bubble, in: .rect(cornerRadius: 22)).overlay {
                SilverSkin(radius: 22, phase: 0.65, strength: 0.32)
              }
          }.padding(.leading, 44)
        } else if store.busy && item.id == store.responseID && item.text.isEmpty {
          ThinkingIndicator(reduced: reduced).transition(.opacity)
        } else {
          answer(item.text, streaming: store.busy && item.id == store.responseID)
            .transition(reduced ? .identity : .arrival())
        }
      }
      .animation(reduced ? nil : .smooth(duration: 0.19), value: item.text.isEmpty)
      .contextMenu {
        if !item.text.isEmpty {
          Button("Copy", systemImage: "doc.on.doc") { copy(item) }
          if !store.temporary && item.id != store.responseID {
            Button("Save to Graph", systemImage: "note.text.badge.plus") {
              let title = String(
                item.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(
                  55))
              graphNote = GraphNote(title: title, text: item.text)
            }
          }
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
          Button(
            copied == item.id ? "Copied" : "Copy",
            systemImage: copied == item.id ? "checkmark" : "doc.on.doc"
          ) { copy(item) }
          .contentTransition(reduced ? .identity : .symbolEffect(.replace))
          .task(id: copied) {
            guard copied == item.id else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { copied = nil }
          }
          Button("Try again", systemImage: "arrow.clockwise") { store.branch(at: item) }
          ShareLink(item: item.text) { Label("Share", systemImage: "square.and.arrow.up") }
        }.labelStyle(.iconOnly).font(.subheadline).foregroundStyle(.secondary)
          .buttonStyle(ReplyControlStyle())
      }
    }.frame(maxWidth: .infinity, alignment: item.fromUser ? .trailing : .leading)
  }

  private func answer(_ text: String, streaming: Bool) -> some View {
    let formatted = try? AttributedString(
      markdown: text,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    let value = formatted ?? AttributedString(text)
    return Group {
      if streaming && !reduced {
        Text(value).textRenderer(ReplyReveal(displayed: Double(value.characters.count)))
          .animation(.linear(duration: 0.14), value: text)
      } else {
        Text(value)
      }
    }.font(.system(size: size * fontScale)).lineSpacing(spacing)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func copy(_ item: Message) {
    UIPasteboard.general.string = item.text
    copied = item.id
    if touch { UINotificationFeedbackGenerator().notificationOccurred(.success) }
  }

  private var composer: some View {
    GlassEffectContainer(spacing: 7) {
      HStack(alignment: .bottom, spacing: 9) {
        Button {
          speech.stop()
          typing.wrappedValue = false
          panel = .attachments
        } label: {
          Label("Add", systemImage: "plus").font(.title3).labelStyle(.iconOnly)
            .frame(width: 50, height: 50).contentShape(Rectangle())
        }.glassEffect(.regular.interactive(), in: .circle).modifier(
          LiquidRim(radius: 25, energy: typing.wrappedValue ? 0.75 : 0)
        ).padding(.bottom, 2)
        VStack(alignment: .leading, spacing: 0) {
          if let data = store.photo, let image = UIImage(data: data) {
            Button {
              store.photo = nil
            } label: {
              Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(alignment: .topTrailing) { Image(systemName: "xmark.circle.fill") }
            }.transition(reduced ? .identity : .arrival(user: true)).accessibilityLabel(
              "Remove photo"
            ).padding(.top, 12).padding(.leading, 14)
          }
          HStack(alignment: .bottom, spacing: 4) {
            TextField(
              speech.listening
                ? String(localized: "Listening…")
                : store.current.members == nil
                  ? String(localized: "Ask anything") : "#" + store.current.title,
              text: $store.draft, axis: .vertical
            )
            .lineLimit(1...6).focused(typing).padding(.leading, 17).padding(.vertical, 15)
            .disabled(speech.listening)
            if store.current.members != nil && !store.team.isEmpty && !store.busy
              && !speech.listening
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
              }.transition(reduced ? .identity : .scale(scale: 0.65).combined(with: .opacity))
                .accessibilityLabel("Choose an agent")
            }
            if !store.busy && !speech.listening && !store.draft.isEmpty
              && (width == .regular || store.current.members == nil)
            {
              Button {
                typing.wrappedValue = false
                expanded = true
              } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(
                  .subheadline.weight(.medium)
                ).frame(width: 44, height: 52).contentShape(Rectangle())
              }.accessibilityLabel("Expand draft").transition(
                reduced ? .identity : .scale(scale: 0.8).combined(with: .opacity))
            }
            Button(action: performAction) {
              Image(systemName: actionIcon).font(.body.bold())
                .foregroundStyle(.black)
                .frame(width: 36, height: 36).background {
                  SilverSkin(radius: 18, phase: store.canSend ? 1.1 : -1.1, bright: true)
                }.shadow(
                  color: Alloy.ice.opacity(store.canSend ? 0.4 : 0.12), radius: 7
                )
                .modifier(SendPulse(trigger: actionIcon, reduced: reduced))
                .frame(width: 52, height: 52).contentShape(Rectangle())
                .contentTransition(reduced ? .identity : .symbolEffect(.replace))
            }
            .buttonStyle(MercuryTap())
            .accessibilityLabel(Text(actionTitle))
            .keyboardShortcut(
              store.canSend && !store.busy && !speech.listening
                ? KeyboardShortcut(.return, modifiers: .command) : nil
            )
            .disabled(store.current.members != nil && store.team.isEmpty)
          }
        }.frame(minHeight: 54)
          .modifier(Quicksilver(signal: store.canSend ? 1 : store.busy ? 2 : 0))
          .glassEffect(.regular, in: .rect(cornerRadius: 27)).modifier(
            LiquidRim(
              radius: 27,
              energy: store.busy || speech.listening
                ? 1 : store.canSend ? 0.8 : typing.wrappedValue ? 0.55 : 0))
      }
    }
    .foregroundStyle(.white)
    .buttonStyle(.plain)
    .sensoryFeedback(.selection, trigger: store.addressed?.id) { _, _ in touch }
    .sensoryFeedback(.impact(weight: .light), trigger: store.busy) { _, new in touch && new }
    .animation(motion, value: store.addressed?.id)
    .animation(motion, value: store.canSend)
    .animation(motion, value: store.draft.isEmpty)
    .animation(motion, value: store.busy)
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
      if store.requiresAvailableDevice && !SystemLanguageModel.default.isAvailable {
        panel = .models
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
