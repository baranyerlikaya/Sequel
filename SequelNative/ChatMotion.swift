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

// Trace the two petals in the approved icon's 1254-unit source coordinates.
struct SymbolMask: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(
        x: (0.49 + (x / 1254 - 0.49) * 1.72) * rect.width,
        y: (0.48 + (y / 1254 - 0.48) * 1.72) * rect.height)
    }
    func curve(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
      p.addCurve(to: pt(c, d), control1: pt(x, y), control2: pt(a, b))
    }
    p.move(to: pt(343, 580))
    curve(350, 431, 488, 302, 628, 302)
    curve(765, 302, 866, 392, 882, 498)
    curve(889, 542, 856, 570, 815, 536)
    curve(734, 452, 648, 509, 604, 585)
    curve(551, 666, 494, 682, 432, 662)
    curve(455, 705, 542, 744, 613, 648)
    curve(685, 537, 762, 526, 835, 581)
    curve(926, 649, 880, 819, 715, 879)
    curve(546, 938, 328, 828, 343, 580)
    p.closeSubpath()
    return p
  }
}
