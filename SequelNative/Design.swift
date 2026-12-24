import LocalAuthentication
import SwiftUI
import UIKit

struct AgentDesign: View {
  let store: Workspace
  @Binding var agent: Agent
  private var style: Binding<AgentStyle> {
    Binding(get: { agent.style ?? AgentStyle() }, set: { agent.style = $0 })
  }
  @State private var customizing = false
  var body: some View {
    VStack(spacing: 14) {
      Button {
        customizing = true
      } label: {
        AgentAvatar(style: style.wrappedValue, size: 88)
          .overlay(alignment: .bottomTrailing) {
            Image(systemName: "pencil").font(.caption.bold()).padding(8).glassEffect()
          }
      }.buttonStyle(.plain).accessibilityLabel("Edit avatar")
      Text(agent.name.isEmpty ? "New agent" : agent.name).font(.headline)
    }.frame(maxWidth: .infinity).listRowBackground(Color.clear)
      .sequelSheet(isPresented: $customizing) { AvatarPicker(style: style) }
  }
}

struct AgentOptions: View {
  let store: Workspace
  @Binding var agent: Agent
  private var style: Binding<AgentStyle> {
    Binding(get: { agent.style ?? AgentStyle() }, set: { agent.style = $0 })
  }
  var body: some View {
    Section("Personality") {
      TextField("Opening message", text: style.greeting, axis: .vertical).lineLimit(1...5)
      TextField("Persistent context", text: style.memory, axis: .vertical).lineLimit(2...10)
      TextField("Example replies", text: style.examples, axis: .vertical).lineLimit(2...10)
    }
    Section {
      Toggle(
        "Custom temperature",
        isOn: Binding(
          get: { agent.style?.temperature != nil },
          set: { style.temperature.wrappedValue = $0 ? 0.7 : nil }))
      if let temp = agent.style?.temperature {
        HStack {
          Slider(
            value: Binding(
              get: { agent.style?.temperature ?? 0.7 }, set: { style.temperature.wrappedValue = $0 }
            ), in: 0...1, step: 0.05)
          Text(temp, format: .number.precision(.fractionLength(2)))
        }
      }
      Picker("History", selection: style.context) {
        Text("Provider default").tag(nil as Int?)
        ForEach([4, 8, 16, 32, 64, 128], id: \.self) { Text("\($0) messages").tag(Optional($0)) }
      }
      Picker("Max output", selection: style.maxTokens) {
        Text("Provider default").tag(nil as Int?)
        ForEach([512, 1024, 2048, 4096, 8192, 16384], id: \.self) {
          Text("\($0) tokens").tag(Optional($0))
        }
      }
    } header: {
      Text("Generation")
    } footer: {
      Text(
        "Overrides apply to connected models. Context and examples become part of this agent’s instructions."
      )
    }
    if !store.library.servers.isEmpty {
      Section("MCP shortcuts") {
        ForEach(store.library.servers) { server in
          Toggle(
            server.name,
            isOn: Binding(
              get: { style.wrappedValue.toolIDs.contains(server.id) },
              set: { enabled in
                var changed = style.wrappedValue
                changed.toolIDs.removeAll { $0 == server.id }
                if enabled { changed.toolIDs.append(server.id) }
                style.wrappedValue = changed
              }))
        }
      }
    }
  }
}

struct PrivacyShield: UIViewRepresentable {
  let visible: Bool
  let locked: Bool
  @Binding var unlocked: Bool
  final class Anchor: UIView {
    var shield: UIWindow?
    var refresh: ((Anchor) -> Void)?
    override func didMoveToWindow() {
      super.didMoveToWindow()
      refresh?(self)
    }
  }
  func makeUIView(context: Context) -> Anchor { Anchor() }
  func updateUIView(_ view: Anchor, context: Context) {
    view.refresh = { anchor in
      guard let scene = anchor.window?.windowScene, visible else {
        anchor.shield?.isHidden = true
        anchor.shield = nil
        return
      }
      if anchor.shield == nil {
        let sheet = UIWindow(windowScene: scene)
        sheet.windowLevel = .alert
        sheet.backgroundColor = .black
        sheet.overrideUserInterfaceStyle = .dark
        anchor.shield = sheet
      }
      if locked {
        if !(anchor.shield?.rootViewController is UIHostingController<UnlockPage>) {
          anchor.shield?.rootViewController = UIHostingController(
            rootView: UnlockPage(unlocked: $unlocked))
        }
      } else {
        anchor.shield?.rootViewController = UIViewController()
      }
      anchor.shield?.isHidden = false
    }
    view.refresh?(view)
  }
}
struct UnlockPage: View {
  @Binding var unlocked: Bool
  @State private var checking = false
  @State private var message = ""
  var body: some View {
    VStack(spacing: 20) {
      Image(systemName: "lock.fill").font(.largeTitle)
      Text("Sequel is locked").font(.title2.weight(.medium))
      Button("Unlock") {
        checking = true
        Task { @MainActor in
          defer { checking = false }
          do {
            unlocked = try await LAContext().evaluatePolicy(
              .deviceOwnerAuthentication, localizedReason: "Unlock Sequel")
          } catch { message = "Use your device passcode or biometrics to unlock." }
        }
      }.buttonStyle(MetalPress()).disabled(checking)
      Text(message).font(.footnote).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black).tint(.white)
  }
}

struct PrivacySettings: View {
  @AppStorage("lockApp") private var enabled = false
  @State private var issue = ""
  var body: some View {
    Section {
      Toggle(
        "Require unlock",
        isOn: Binding(
          get: { enabled },
          set: { value in
            Task { @MainActor in
              do {
                if try await LAContext().evaluatePolicy(
                  .deviceOwnerAuthentication, localizedReason: "Change Sequel’s app lock")
                {
                  enabled = value
                  issue = ""
                }
              } catch { issue = "Device authentication is required." }
            }
          }))
      if !issue.isEmpty { Text(issue).font(.footnote) }
    } header: {
      Text("Privacy")
    } footer: {
      Text(
        "Workspace files use device-bound encryption. Removing the key or changing signing identity may make them unreadable. Provider requests and exported text leave this boundary."
      )
    }
  }
}
