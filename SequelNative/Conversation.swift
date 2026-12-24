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
  private var motion: Animation? { reduced ? nil : .snappy(duration: 0.26) }

  var body: some View {
    Group {
      if empty {
        VStack(spacing: 0) {
          Spacer(minLength: 0)
          if !typing.wrappedValue {
            welcome.transition(reduced ? .opacity : .arrival())
          }
          Spacer(minLength: 0)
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
      }
    }
    .background { Color.black.ignoresSafeArea() }
    .animation(motion, value: typing.wrappedValue)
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

    .sequelSheet(item: $store.proposedJob) { item in
      JobEditor(store: store, item: item) { saved in
        AppSession.refresh(store.library.tasks)
        Task { await ScheduleRunner.notify(saved, requestPermission: true) }
        store.proposedJob = nil
      }
    }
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
            Button("Add agents") { panel = .participants }.buttonStyle(.glass)
          } else {
            Label(store.lead?.name ?? "", systemImage: "crown.fill")
              .foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center)
            Button("Channel settings") { panel = .participants }.buttonStyle(.plain)
          }
        } else {
          if !store.temporary {
            Image("WelcomeMark").resizable().scaledToFit().frame(width: 68, height: 68)
              .scaleEffect(1.72, anchor: UnitPoint(x: 0.49, y: 0.48))
              .mask { SymbolMask().fill(style: FillStyle(eoFill: true)) }
              .phaseAnimator([false, true]) { mark, up in
                mark.scaleEffect(up && !reduced ? 1.035 : 1)
                  .offset(y: up && !reduced ? -3 : 0)
              } animation: { _ in
                .easeInOut(duration: 2.6)
              }
              .accessibilityHidden(true)
          }
          Text(store.temporary ? "Temporary chat" : "What can I help with?")
            .font(.title.weight(.semibold)).multilineTextAlignment(.center)
          if store.temporary {
            Text("This chat won’t appear in history. A connected provider may retain messages.")
              .foregroundStyle(.secondary).multilineTextAlignment(.center)
          }
        }
        if store.requiresAvailableDevice && modelAvailable == false {
          Button("Manage agents") { panel = .agents }
            .font(.subheadline.weight(.medium)).tint(.white).buttonStyle(.glass)
        }
      }.padding(.horizontal, 16).padding(.bottom, 24)
      Text("Sequel").font(.headline)
    }
  }

  private var timeline: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: spacing <= 2 ? 16 : 26) {
          ForEach(store.visibleMessages) { item in
            message(item)
              .transition(reduced ? .identity : .arrival(user: item.fromUser))
          }
          if store.ticket != nil {
            Label("Processing on OpenAI · Safe to close", systemImage: "cloud").font(.caption)
              .foregroundStyle(.secondary)
          }
          if let request = store.pendingAction {
            PermissionReview(request: request, store: store, panel: $panel)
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
          }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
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
            if !item.text.isEmpty {
              Text(item.text).font(.system(size: size * fontScale)).lineSpacing(max(1, spacing - 2))
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(white: 0.14), in: .rect(cornerRadius: 22))
            }
          }.padding(.leading, 44)
        } else if store.busy && item.id == store.responseID && item.text.isEmpty {
          ThinkingIndicator(reduced: reduced).transition(.opacity)
        } else {
          if RichAnswer.needsLayout(item.text) {
            RichAnswer(
              text: item.text, streaming: store.busy && item.id == store.responseID,
              size: size * fontScale, spacing: spacing)
          } else {
            answer(item.text)
          }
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

  private func answer(_ text: String) -> some View {
    let formatted = try? AttributedString(
      markdown: text,
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    let value = formatted ?? AttributedString(text)
    return Text(value).font(.system(size: size * fontScale)).lineSpacing(spacing)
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
        }.glassEffect(.regular.interactive(), in: .circle).padding(.bottom, 2)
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
            let hint =
              speech.listening
              ? "Listening…"
              : store.current.members == nil ? "Ask anything" : "#" + store.current.title
            ComposerInput(
              text: $store.draft, focus: typing, placeholder: hint, enabled: !speech.listening
            ) {
              if store.canSend && !store.busy && !speech.listening { performAction() }
            }
            .overlay(alignment: .topLeading) {
              if store.draft.isEmpty {
                Text(hint).lineLimit(1).foregroundStyle(.secondary).allowsHitTesting(false)
                  .accessibilityHidden(true)
              }
            }
            .padding(.leading, 17).padding(.vertical, 15)
            if !store.busy && !speech.listening && !store.draft.isEmpty
              && (width == .regular || store.current.members == nil)
            {
              Button {
                typing.wrappedValue = false
                panel = .draft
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
                .frame(width: 36, height: 36).background(.white, in: .circle)
                .frame(width: 52, height: 52).contentShape(Rectangle())
                .contentTransition(reduced ? .identity : .symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(actionTitle))
            .keyboardShortcut(
              store.canSend && !store.busy && !speech.listening
                ? KeyboardShortcut(.return, modifiers: .command) : nil
            )
            .disabled(store.current.members != nil && store.team.isEmpty)
          }
        }.frame(minHeight: 54)
          .glassEffect(.regular, in: .rect(cornerRadius: 27))
      }
    }
    .foregroundStyle(.white)
    .buttonStyle(.plain)
    .sensoryFeedback(.selection, trigger: store.lead?.id) { _, _ in touch }
    .sensoryFeedback(.impact(weight: .light), trigger: store.busy) { _, new in touch && new }
    .animation(motion, value: store.lead?.id)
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
        panel = .agents
      } else {
        store.send()
      }
    } else {
      snapshot = store.draft
      if let last = snapshot.last, !last.isWhitespace { snapshot += " " }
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

private struct PermissionReview: View {
  let request: ActionRequest
  let store: Workspace
  @Binding var panel: Panel?
  @State private var review = false
  var body: some View {
    Button("Review request", systemImage: "hand.raised") { review = true }
      .buttonStyle(.glass)
      .sequelSheet(isPresented: $review) {
        NavigationStack {
          Form {
            Section("Requested by") {
              Text(request.agent.name)
              Text(store.current.title)
            }
            Section("One action") {
              Text(request.label).font(.headline)
              if !request.name.isEmpty { Text(verbatim: request.name) }
              if !request.text.isEmpty { Text(verbatim: request.text) }
              if request.payload.action == .createChannel { Text("Lead · " + request.agent.name) }
              if request.payload.action == .createAgent {
                Text("Uses the requesting agent’s primary model.")
              }
              if request.payload.action == .deleteChat {
                Text("Deletes this chat on paired devices too.").foregroundStyle(.red)
              }
            }
            Button("Allow once", role: request.payload.action == .deleteChat ? .destructive : nil) {
              review = false
              store.approve(request) { kind in
                switch kind {
                case .openAccounts: panel = .accounts
                case .openDraft: panel = .draft
                case .openAgents: panel = .agents
                case .openLibrary: panel = .library
                case .openGraph: panel = .graph
                case .openSchedule: panel = .schedule
                case .openSettings: panel = .settings
                case .openProviders: panel = .providers
                case .openUsage: panel = .usage
                case .openDiagnostics: panel = .diagnostics
                case .openSync: panel = .sync
                case .openMCP: panel = .tools
                case .attachFile: panel = .attachments
                case .editChannel: if store.current.members != nil { panel = .participants }
                case .requestHistory: store.askForHistory = true
                default: break
                }
              }
            }.disabled(store.busy)
            Button("Deny", role: .cancel) {
              review = false
              store.pendingAction = nil
            }
          }.navigationTitle("Agent permission").navigationBarTitleDisplayMode(.inline)
        }
      }
  }
}
