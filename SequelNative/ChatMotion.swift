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
  let status: String
  @State private var started = Date()
  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduced)) { time in
      HStack(spacing: 4) {
        ForEach(0..<5, id: \.self) { index in
          let phase = time.date.timeIntervalSinceReferenceDate * 5 - Double(index) * 0.85
          let wave = reduced ? 0.4 : (sin(phase) + 1) / 2
          Capsule().fill(.primary.opacity(0.35 + wave * 0.55))
            .frame(width: 3, height: 5 + 11 * wave)
        }
        Text(status).font(.subheadline).foregroundStyle(.secondary).padding(.leading, 6)
        Text(started, style: .timer).monospacedDigit().font(.caption).foregroundStyle(.secondary)
          .frame(maxWidth: 66, alignment: .leading)
      }.frame(minHeight: 26)
    }.accessibilityElement(children: .ignore).accessibilityLabel(Text(status))
  }
}
