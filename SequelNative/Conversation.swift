import FoundationModels
import SwiftUI
import UIKit

struct Conversation: View {
  @Bindable var store: Workspace
  @Binding var panel: Panel?
  var typing: FocusState<Bool>.Binding

  let showHistory: () -> Void
  @State private var scrolling = false
  @State private var systemRequest: ActionRequest?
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
  @State private var preview: ChatFile?
  @State private var copied: UUID?
  @State private var graphNote: GraphNote?
  @State private var noteFailure: String?
  @State private var savedNotice = false
  private var empty: Bool { store.current.messages.isEmpty }
  private var motion: Animation? { reduced ? nil : .snappy(duration: 0.26) }

  var body: some View {
    VStack(spacing: 0) {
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
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
      .contentShape(Rectangle())
      .modifier(SidebarGesture(opening: true, action: showHistory))
      VStack(spacing: 0) {
        ChatInsights(store: store)
        composer
      }
      .frame(maxWidth: 720)
      .padding(.horizontal, width == .compact ? 12 : 20)
      .padding(.bottom, 8)
    }
    .background { Color.black.ignoresSafeArea() }
    .animation(motion, value: typing.wrappedValue)
    .animation(motion, value: empty)
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: store.current.id)
    .onChange(of: store.current.id) { _, _ in
      nearEnd = true
      scrolling = false
      speech.stop()
    }
    .onChange(of: phase) { _, next in if next != .active { speech.stop() } }
    .onChange(of: active) { _, enabled in if !enabled { speech.stop() } }
    .onChange(of: panel) { _, newPanel in
      if newPanel != nil {
        typing.wrappedValue = false
        speech.stop()
      }
    }
    .task(id: phase) {
      guard phase == .active else { return }
      await Task.yield()
      modelAvailable = SystemLanguageModel.default.isAvailable
    }

    .sheet(item: $systemRequest) { request in
      SystemActionView(request: request, store: store)
    }
    .sequelSheet(item: $store.proposedJob) { item in
      JobEditor(store: store, item: item) { saved in
        AppSession.refresh(store.library.tasks)
        Task { await ScheduleRunner.notify(saved, requestPermission: true) }
        store.proposedJob = nil
      }
    }
    .sequelSheet(item: $preview) { file in
      NavigationStack {
        ScrollView {
          Text(verbatim: file.text).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle(file.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { preview = nil } }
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
          store.graphChanged()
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
    .onDisappear {
      typing.wrappedValue = false
      speech.stop()
    }
  }

  private var welcome: some View {
    ViewThatFits(in: .vertical) {
      VStack(spacing: 20) {
        if store.current.members != nil {
          Label(store.current.title, systemImage: store.current.symbol ?? "number").font(
            .title2.bold()
          ).lineLimit(2).multilineTextAlignment(.center)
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
            .font(width == .compact ? .title2.weight(.semibold) : .title.weight(.semibold))
            .multilineTextAlignment(.center)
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
            if let request = store.pendingAction, request.message == item.id {
              PermissionReview(
                request: request, store: store, panel: $panel, systemRequest: $systemRequest
              )
              .id(request.id).transition(reduced ? .identity : .arrival())
            } else {
              message(item)
                .transition(reduced ? .identity : .arrival(user: item.fromUser))
            }
          }
          if store.ticket != nil {
            Label("Processing on OpenAI · Safe to close", systemImage: "cloud").font(.caption)
              .foregroundStyle(.secondary)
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
        .padding(.horizontal, width == .compact ? 12 : 20)
        .frame(maxWidth: .infinity)
      }
      .onScrollPhaseChange { _, phase in
        scrolling = phase == .interacting || phase == .tracking || phase == .decelerating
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
      .onChange(of: store.pendingAction?.id) { _, next in
        if next != nil && nearEnd {
          withAnimation(motion) { reader.scrollTo("end", anchor: .bottom) }
        }
      }
      .onChange(of: store.partial) { _, _ in
        if follow && nearEnd && !scrolling { reader.scrollTo("end", anchor: .bottom) }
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
            speaking: store.busy && item.id == store.responseID,
            animateIdle: !store.busy && !scrolling && item.id == store.current.messages.last?.id)
          VStack(alignment: .leading, spacing: 2) {
            Text(agent.name).font(.subheadline.weight(.semibold))
            if let backup = item.backupUsed {
              Text("Backup · " + backup).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      if let summary = item.report?.summary, !summary.isEmpty {
        SummaryDisclosure(summary: summary, live: store.busy && item.id == store.responseID)
      }
      Group {
        if item.fromUser {
          VStack(alignment: .trailing, spacing: 6) {
            ForEach(item.files ?? []) { file in
              fileLabel(file)
            }
            if let data = item.photo, let uiImage = UIImage(data: data) {
              Image(uiImage: uiImage).resizable().scaledToFit().frame(maxHeight: 212)
                .clipShape(.rect(cornerRadius: 20))
            }
            if !item.text.isEmpty {
              Group {
                if RichAnswer.hasFormula(item.text) {
                  RichAnswer(
                    text: item.text, streaming: false, size: size * fontScale, spacing: spacing)
                } else {
                  Text(item.text).font(.system(size: size * fontScale)).lineSpacing(
                    max(1, spacing - 2))
                }
              }
              .padding(.horizontal, 16).padding(.vertical, 11)
              .background(Color(white: 0.14), in: .rect(cornerRadius: 22))
            }
          }.padding(.leading, width == .compact ? 26 : 44)
        } else if store.busy && item.id == store.responseID && item.text.isEmpty {
          ThinkingIndicator(
            reduced: reduced,
            status: item.report?.summary != nil
              ? "Summarizing" : store.ticket != nil ? "Processing" : "Waiting for reply"
          ).transition(.opacity)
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

  private func fileLabel(_ file: ChatFile) -> some View {
    Button {
      preview = file
    } label: {
      Label {
        Text(verbatim: file.name).lineLimit(1).truncationMode(.middle)
      } icon: {
        Image(systemName: "doc.text")
      }
      .font(.subheadline.weight(.medium))
      .padding(.horizontal, 12).padding(.vertical, 9)
      .background(.thinMaterial, in: .capsule)
    }.buttonStyle(.plain)
  }

  private var composer: some View {
    HStack(alignment: .bottom, spacing: 8) {
      Button {
        speech.stop()
        typing.wrappedValue = false
        panel = .attachments
      } label: {
        Label("Add", systemImage: "plus").font(.title3).labelStyle(.iconOnly)
          .frame(width: 52, height: 52).contentShape(Rectangle())
      }
      .accessibilityIdentifier("chat.attachments")
      .background {
        Circle().fill(.clear).glassEffect(.regular, in: .circle).allowsHitTesting(false)
      }
      .padding(.bottom, 1)
      VStack(alignment: .leading, spacing: 0) {
        if store.team.count > 1 {
          Toggle("Team · " + String(store.team.count) + " agents", isOn: $store.sendToTeam)
            .font(.subheadline).padding(.horizontal, 14).disabled(store.busy)
          if store.sendToTeam {
            Text("All members receive history and files. The lead summarizes last.")
              .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
          }
        }
        if !store.files.isEmpty {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack {
              ForEach(store.files) { file in
                HStack(spacing: 0) {
                  fileLabel(file)
                  Button {
                    store.files.removeAll { $0.id == file.id }
                  } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                  }.accessibilityLabel("Remove " + file.name)
                }.frame(maxWidth: 245)
              }
            }.padding(.leading, 12)
          }
          if store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Send to summarize, or add a question.").font(.caption)
              .foregroundStyle(.secondary).padding(.horizontal, 14)
          }
        }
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
        HStack(alignment: .bottom, spacing: 0) {
          let hint =
            speech.listening
            ? "Listening…"
            : store.current.members == nil ? "Ask anything" : "#" + store.current.title
          ComposerInput(
            text: $store.draft, focus: typing, placeholder: hint, enabled: !speech.listening
          ) {
            if active && phase == .active && panel == nil && typing.wrappedValue && store.canSend
              && !store.busy && !speech.listening
            {
              performAction()
            }
          }
          .id(store.current.id)
          if !store.busy && !speech.listening && !store.draft.isEmpty
            && width == .regular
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
          .accessibilityIdentifier("chat.action")
          .accessibilityLabel(Text(actionTitle))
          .disabled(store.current.members != nil && store.team.isEmpty)
        }
      }.frame(minHeight: 54)
        .background {
          Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 27)).allowsHitTesting(false)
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
