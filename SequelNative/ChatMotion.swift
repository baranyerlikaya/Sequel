import SwiftUI

private struct Arrival: ViewModifier {
  let progress: Double
  let fromUser: Bool
  func body(content: Content) -> some View {
    content
      .scaleEffect(1 - 0.035 * progress, anchor: fromUser ? .bottomTrailing : .leading)
      .offset(y: progress * (fromUser ? 14 : 7))
      .opacity(1 - progress)
      .blur(radius: progress * (fromUser ? 2 : 4))
  }
}

extension AnyTransition {
  static func arrival(user: Bool = false) -> AnyTransition {
    .asymmetric(
      insertion: .modifier(
        active: Arrival(progress: 1, fromUser: user), identity: Arrival(progress: 0, fromUser: user)
      ), removal: .opacity)
  }
}

struct ThinkingIndicator: View {
  let reduced: Bool
  var body: some View {
    SequelMark(reduced: reduced, size: 42).accessibilityElement(children: .ignore)
      .accessibilityLabel("Thinking")
  }
}

// Only the end of newly streamed text moves. Completed lines stay still.
struct ReplyReveal: TextRenderer {
  var displayed: Double
  var animatableData: Double {
    get { displayed }
    set { displayed = newValue }
  }

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    var index = 0.0
    for line in layout {
      for run in line {
        if index + Double(run.count) <= displayed {
          context.draw(run)
          index += Double(run.count)
        } else {
          for glyph in run {
            let visible = min(1, max(0, 1 + (displayed - index - 1) / 10))
            if visible > 0 {
              var copy = context
              copy.opacity *= visible
              copy.translateBy(x: 0, y: 2 * (1 - visible))
              copy.draw(glyph)
            }
            index += 1
          }
        }
      }
    }
  }
}

struct SendPulse: ViewModifier {
  let trigger: String
  let reduced: Bool
  func body(content: Content) -> some View {
    content.phaseAnimator([false, true], trigger: trigger) { view, pressed in
      view.scaleEffect(pressed && !reduced ? 0.86 : 1)
    } animation: { pressed in
      reduced ? nil : (pressed ? .easeOut(duration: 0.09) : .spring(duration: 0.32, bounce: 0.37))
    }
  }
}
