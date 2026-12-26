import SwiftUI

struct ComposerInput: View {
  @Binding var text: String
  let focus: FocusState<Bool>.Binding
  let placeholder: String
  let enabled: Bool
  let submit: () -> Void

  @AppStorage("returnSends") private var returnSends = true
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
      // Software Return, paste, dictation and IME commits are text edits. They
      // must never be interpreted as a send by an independent onSubmit handler.
      .submitScope()
      .onKeyPress(.escape) {
        guard focus.wrappedValue else { return .ignored }
        focus.wrappedValue = false
        return .handled
      }
      .background {
        if enabled && focus.wrappedValue {
          ComposerKeys { flags, composing in
            let action = ComposerEditing.route(
              shift: flags.contains(.shift), command: flags.contains(.command),
              other: !flags.intersection([.control, .alternate]).isEmpty,
              focused: enabled && focus.wrappedValue, composing: composing, returnSends: returnSends
            )
            switch action {
            case .send: submit()
            case .line: insertLine()
            case .ignore: break
            }
          }.allowsHitTesting(false)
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

// Install one hardware Return dispatcher only while the composer has focus.
// The system field owns the keyboard, input method, scrolling and selection.
private struct ComposerKeys: UIViewRepresentable {
  let perform: (UIKeyModifierFlags, Bool) -> Void
  final class Anchor: UIView {
    weak var owner: UIViewController?
    static let active = NSMapTable<UIViewController, Anchor>.weakToWeakObjects()
    var perform: ((UIKeyModifierFlags, Bool) -> Void)?
    let shortcuts: [UIKeyCommand] = [UIKeyModifierFlags(), .shift, .command].map { flags in
      let key = UIKeyCommand(
        input: "\r", modifierFlags: flags,
        action: #selector(UIViewController.sequelComposerReturn(_:)))
      key.wantsPriorityOverSystemBehavior = true
      key.allowsAutomaticMirroring = false
      return key
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      guard window != nil else { return }
      var responder = next
      while let current = responder {
        if let controller = current as? UIViewController {
          owner = controller
          Self.active.setObject(self, forKey: controller)
          for key in shortcuts { controller.addKeyCommand(key) }
          return
        }
        responder = current.next
      }
    }
    func detach() {
      if let owner, Self.active.object(forKey: owner) === self {
        Self.active.removeObject(forKey: owner)
      }
      for key in shortcuts { owner?.removeKeyCommand(key) }
      owner = nil
    }
  }
  func makeUIView(context: Context) -> Anchor { Anchor() }
  func updateUIView(_ view: Anchor, context: Context) { view.perform = perform }
  static func dismantleUIView(_ view: Anchor, coordinator: ()) {
    view.detach()
    view.perform = nil
  }
}

extension UIViewController {
  @objc fileprivate func sequelComposerReturn(_ command: UIKeyCommand) {
    guard let anchor = ComposerKeys.Anchor.active.object(forKey: self),
      anchor.window?.isKeyWindow == true, presentedViewController == nil
    else { return }
    func input(in root: UIView) -> (any UITextInput)? {
      if root.isFirstResponder { return root as? any UITextInput }
      for child in root.subviews {
        if let field = input(in: child) { return field }
      }
      return nil
    }
    guard let field = input(in: view) else { return }
    let composing = field.markedTextRange != nil
    if composing { field.unmarkText() }
    anchor.perform?(command.modifierFlags, composing)
  }
}
