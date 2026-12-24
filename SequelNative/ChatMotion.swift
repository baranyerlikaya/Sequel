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
    HStack(spacing: 8) {
      Image(systemName: "circle.fill").font(.caption2).foregroundStyle(.blue)
        .symbolEffect(.pulse, isActive: !reduced).accessibilityHidden(true)
      Text("Thinking…").font(.subheadline).foregroundStyle(.secondary)
    }.frame(minHeight: 24)
  }
}
