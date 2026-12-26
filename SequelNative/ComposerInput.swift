import SwiftUI

struct ComposerInput: View {
  @Binding var text: String
  let focus: FocusState<Bool>.Binding
  let placeholder: String
  let enabled: Bool
  let submit: () -> Void

  @State private var selection: TextSelection?

  private func insertLine() {
    guard enabled, focus.wrappedValue else { return }
    let range: Range<String.Index>?
    if case .selection(let selected) = selection?.indices { range = selected } else { range = nil }
    var draft = text
    let cursor = ComposerEditing.insertLine(&draft, at: range)
    text = draft
    selection = TextSelection(insertionPoint: cursor)
  }

  var body: some View {
    TextField(placeholder, text: $text, selection: $selection, axis: .vertical)
      .textFieldStyle(.plain)
      .lineLimit(1...6)
      .focused(focus)
      .submitLabel(.send)
      .onSubmit(submit)
      .onKeyPress(keys: [.return], phases: .down) { key in
        guard enabled, focus.wrappedValue else { return .ignored }
        let modifiers = key.modifiers.intersection([.shift, .command, .control, .option])
        if modifiers == .shift {
          insertLine()
          return .handled
        }
        guard modifiers.isEmpty else { return .ignored }
        submit()
        return .handled
      }
      .background {
        if enabled && focus.wrappedValue {
          LineShortcut(insert: insertLine).allowsHitTesting(false)
        }
      }
      .padding(.leading, 17)
      .padding(.vertical, 15)
      .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
      .contentShape(Rectangle())
      .onTapGesture { if enabled { focus.wrappedValue = true } }
      .disabled(!enabled)
      .accessibilityIdentifier("chat.composer")
  }
}

// The iPad text system can consume modified Return before SwiftUI's onKeyPress.
// Install a priority shortcut only on the focused composer's hosting controller.
// The native TextField keeps ownership of focus, input, and clipboard operations.
private struct LineShortcut: UIViewRepresentable {
  let insert: () -> Void
  final class Anchor: UIView {
    weak var owner: UIViewController?
    static let active = NSMapTable<UIViewController, Anchor>.weakToWeakObjects()
    var insert: (() -> Void)?
    let command = UIKeyCommand(
      input: "\r", modifierFlags: .shift,
      action: #selector(UIViewController.sequelInsertLine(_:)))
    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      guard window != nil else { return }
      var responder = next
      while let current = responder {
        if let controller = current as? UIViewController {
          command.wantsPriorityOverSystemBehavior = true
          owner = controller
          Self.active.setObject(self, forKey: controller)
          controller.addKeyCommand(command)
          return
        }
        responder = current.next
      }
    }
    func detach() {
      if let owner, Self.active.object(forKey: owner) === self {
        Self.active.removeObject(forKey: owner)
      }
      owner?.removeKeyCommand(command)
      owner = nil
    }
  }
  func makeUIView(context: Context) -> Anchor { Anchor() }
  func updateUIView(_ view: Anchor, context: Context) { view.insert = insert }
  static func dismantleUIView(_ view: Anchor, coordinator: ()) {
    view.detach()
    view.insert = nil
  }
}

extension UIViewController {
  @objc fileprivate func sequelInsertLine(_ command: UIKeyCommand) {
    LineShortcut.Anchor.active.object(forKey: self)?.insert?()
  }
}
