import SwiftUI

struct ComposerInput: View {
  @Binding var text: String
  let focus: FocusState<Bool>.Binding
  let placeholder: String
  let enabled: Bool
  let submit: () -> Void

  var body: some View {
    TextField(placeholder, text: $text, axis: .vertical)
      .textFieldStyle(.plain)
      .lineLimit(1...6)
      .focused(focus)
      .submitLabel(.send)
      .onSubmit(submit)
      .onKeyPress(keys: [.return], phases: .down) { key in
        // Leave modified Return (including Shift for a new line) to the native editor.
        guard enabled, focus.wrappedValue, key.modifiers.isEmpty else { return .ignored }
        submit()
        return .handled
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
