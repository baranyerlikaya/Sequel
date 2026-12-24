import SwiftUI

struct PermissionReview: View {
  let request: ActionRequest
  let store: Workspace
  @Binding var panel: Panel?
  @Binding var systemRequest: ActionRequest?
  @State private var snapshot: Inspection?
  @State private var reviewed = false
  @State private var deleting = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  @Environment(\.dynamicTypeSize) private var typeSize
  private var largeText: Bool { typeSize.isAccessibilitySize }
  private var kind: ActionRequest.Kind { request.payload.action }
  private var destructive: Bool { kind == .deleteChat }
  private var explanation: String {
    switch kind {
    case .deleteChat: return "Deletes this conversation, including synced copies."
    case .createAgent: return "Creates an agent using this agent’s primary model."
    case .createChannel: return "Creates a channel led by " + request.agent.name + "."
    case .draftEmail, .draftSMS: return "Opens a draft. You choose whether to send it."
    case .draftEvent: return "Review the date and time in Calendar before saving."
    case .pickContact: return "Only the name you select is added to your draft."
    case .openMaps: return "Opens this search in Apple Maps."
    case .searchWeb: return "Sends this query to DuckDuckGo in your browser."
    case .shareText: return "Choose the destination in the iOS share sheet."
    case .copyText: return "Copies this text to the system clipboard."
    case .setLead, .setDefaultAgent:
      return "Future messages and chat history may go to the new agent’s provider."
    case .requestHistory: return "Review ongoing access to matching chat excerpts separately."
    default:
      if kind.readsData {
        return
          "One request sends your question and the preview below. The reply can be saved and synced."
      }
      return "Applies once to this workspace."
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Image(
          systemName: destructive
            ? "trash"
            : kind.readsData ? "lock.doc" : kind.usesSystem ? "arrow.up.forward.app" : "hand.raised"
        )
        .frame(width: 36, height: 36).background(.white.opacity(0.09), in: .circle)
        VStack(alignment: .leading, spacing: 3) {
          Text(request.agent.name + " requests permission").font(.caption).foregroundStyle(
            .secondary)
          Text(request.label).font(.headline)
        }
        Spacer(minLength: 0)
      }
      if !request.name.isEmpty {
        Text(verbatim: request.name).font(.subheadline.weight(.medium)).textSelection(.enabled)
      }
      if !request.text.isEmpty {
        Text(verbatim: request.text).font(.callout).textSelection(.enabled)
      }
      Text(explanation).font(.footnote).foregroundStyle(.secondary)
      if kind.readsData {
        if let snapshot {
          Label(snapshot.recipient, systemImage: "arrow.up.right").font(.caption.weight(.semibold))
          DisclosureGroup("Review shared text", isExpanded: $reviewed) {
            ScrollView {
              Text(verbatim: snapshot.question + "\n\n" + snapshot.preview).font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 190)
          }.font(.subheadline)
        } else {
          Text("No unique match. Check the name or ask for a list first.").font(.footnote)
        }
      }
      Divider()
      let layout =
        largeText ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
      layout { actions }.font(.subheadline.weight(.semibold)).buttonStyle(.plain)
    }
    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(white: 0.075), in: .rect(cornerRadius: 22))
    .overlay {
      RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.12)).allowsHitTesting(false)
    }
    .onAppear { snapshot = store.inspection(request) }
    .onChange(of: store.chats) { _, _ in refresh() }
    .onChange(of: store.chatService) { _, _ in refresh() }
    .animation(reduced || calm ? nil : .smooth(duration: 0.2), value: reviewed)
    .confirmationDialog("Delete this chat?", isPresented: $deleting, titleVisibility: .visible) {
      Button("Delete", role: .destructive) { approve() }
    }
  }
  @ViewBuilder private var actions: some View {
    Button {
      store.decline(request)
    } label: {
      Text("Deny").frame(maxWidth: .infinity, minHeight: 44).background(
        .white.opacity(0.08), in: .capsule)
    }
    Button {
      if destructive { deleting = true } else { approve() }
    } label: {
      Text(kind.readsData ? "Share once" : "Allow once")
        .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(.black)
        .background(destructive ? Color.red : .white, in: .capsule)
    }.disabled(store.busy || (kind.readsData && (snapshot == nil || !reviewed)))
      .opacity(kind.readsData && !reviewed ? 0.5 : 1)
  }
  private func refresh() {
    let updated = store.inspection(request)
    if snapshot != updated {
      reviewed = false
      snapshot = updated
    }
  }
  private func approve() {
    if kind.readsData && snapshot != store.inspection(request) {
      refresh()
      return
    }
    store.approve(request, reviewed: snapshot) { action in
      if action.usesSystem {
        switch action {
        case .copyText: UIPasteboard.general.string = request.text
        case .openMaps, .searchWeb:
          guard !request.name.isEmpty else {
            store.error = "Missing search query."
            return
          }
          var url = URLComponents()
          url.scheme = "https"
          url.host = action == .openMaps ? "maps.apple.com" : "duckduckgo.com"
          url.queryItems = [URLQueryItem(name: "q", value: request.name)]
          if let target = url.url { UIApplication.shared.open(target) }
        default: systemRequest = request
        }
        return
      }
      switch action {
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
  }
}
