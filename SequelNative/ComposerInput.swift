import SwiftUI
import UIKit

// Only intercept physical Return while this view is first responder. Software
// Return, paste and composition keep the native multiline editing behavior.
final class ComposerTextView: UITextView {
  var submit: (() -> Void)?
  override var keyCommands: [UIKeyCommand]? {
    guard markedTextRange == nil else { return super.keyCommands }
    let send = UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(submitDraft))
    send.wantsPriorityOverSystemBehavior = true
    send.discoverabilityTitle = "Send message"
    let line = UIKeyCommand(input: "\r", modifierFlags: [.shift], action: #selector(addLine))
    line.wantsPriorityOverSystemBehavior = true
    return [send, line] + (super.keyCommands ?? [])
  }
  @objc private func submitDraft() { if markedTextRange == nil { submit?() } }
  @objc private func addLine() { insertText("\n") }
}

struct ComposerInput: UIViewRepresentable {
  @Binding var text: String
  let focus: FocusState<Bool>.Binding
  let placeholder: String
  let enabled: Bool
  let submit: () -> Void
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIView(context: Context) -> ComposerTextView {
    let v = ComposerTextView()
    v.backgroundColor = .clear
    v.textContainerInset = .zero
    v.textContainer.lineFragmentPadding = 0
    v.font = .preferredFont(forTextStyle: .body)
    v.adjustsFontForContentSizeCategory = true
    v.delegate = context.coordinator
    v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return v
  }
  func updateUIView(_ v: ComposerTextView, context: Context) {
    context.coordinator.input = self
    v.isEditable = enabled
    v.accessibilityLabel = placeholder
    v.submit = submit
    if v.text != text && v.markedTextRange == nil { v.text = text }
    if enabled && focus.wrappedValue && !v.isFirstResponder {
      DispatchQueue.main.async { [weak v] in
        if focus.wrappedValue && v?.isEditable == true { v?.becomeFirstResponder() }
      }
    } else if (!enabled || !focus.wrappedValue) && v.isFirstResponder {
      v.resignFirstResponder()
    }
  }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: ComposerTextView, context: Context)
    -> CGSize?
  {
    guard let width = proposal.width, width > 0 else { return nil }
    let line = ceil(uiView.font?.lineHeight ?? 21)
    let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    return CGSize(width: width, height: min(6 * line, max(line, height)))
  }
  final class Coordinator: NSObject, UITextViewDelegate {
    var input: ComposerInput
    init(_ input: ComposerInput) { self.input = input }
    func textViewDidChange(_ v: UITextView) {
      input.text = v.text
      v.invalidateIntrinsicContentSize()
    }
    func textViewDidBeginEditing(_ v: UITextView) { input.focus.wrappedValue = true }
    func textViewDidEndEditing(_ v: UITextView) { input.focus.wrappedValue = false }
  }
}
