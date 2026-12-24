import SwiftUI
import UIKit

enum Alloy {
  static let ice = Color(white: 0.86)
  static let steel = Color(white: 0.38)
  static let pewter = Color(white: 0.57)
  static let night = Color(white: 0.004)
  static let silver = LinearGradient(
    colors: [
      .white, ice, Color(white: 0.62), .white,
      Color(white: 0.72),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
  static let bubble = LinearGradient(
    colors: [Color(white: 0.19), Color(white: 0.10)],
    startPoint: .topLeading, endPoint: .bottomTrailing)
}

// Memory-map the frame stream. Decode only the displayed frame, even when iOS drops frames.
private final class MetalLoop {
  static let shared = MetalLoop()
  private var bytes = Data()
  private var ranges = [Range<Int>]()
  private init() {
    #if SWIFT_PACKAGE
      let bundle = Bundle.module
    #else
      let bundle = Bundle.main
    #endif
    guard let url = bundle.url(forResource: "Flow", withExtension: "bin"),
      let data = try? Data(contentsOf: url, options: .mappedIfSafe)
    else { return }
    bytes = data
    var i = 0
    while i + 4 <= data.count {
      let length = data[i..<i + 4].reversed().reduce(0) { $0 * 256 + Int($1) }
      i += 4
      guard length > 0, i + length <= data.count else { break }
      ranges.append(i..<i + length)
      i += length
    }
  }
  func image(_ t: Double) -> UIImage? {
    guard !ranges.isEmpty else { return nil }
    let frame = Int(max(0, t) * 24) % ranges.count
    return UIImage(data: bytes.subdata(in: ranges[frame]))
  }
}

struct SequelMark: View {
  let reduced: Bool
  var size: CGFloat = 154
  @State private var start = Date()
  @Environment(\.scenePhase) private var phase
  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduced || phase != .active)) {
      clock in
      let t = reduced ? 0 : clock.date.timeIntervalSince(start)
      if let image = MetalLoop.shared.image(t) {
        Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
          .shadow(color: Alloy.steel.opacity(0.43), radius: size * 0.12)
          .offset(y: sin(t * Double.pi / 3) * size * 0.021)
      }
    }.frame(width: size, height: size).accessibilityHidden(true)
  }
}

// Highlights are clipped to the component, with a quiet center below the label.
struct SilverSkin: View {
  var radius: CGFloat
  var phase: Double = 0
  var bright = false
  var strength: Double = 1
  var body: some View {
    let contour = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let middle = 0.5 + 0.34 * sin(phase)
    let slope = 0.19 * cos(phase)
    let light = LinearGradient(
      colors: [.clear, .white.opacity(0.15), .white, .white.opacity(0.12), .clear],
      startPoint: UnitPoint(x: middle - 0.26, y: 0.5 - slope),
      endPoint: UnitPoint(x: middle + 0.26, y: 0.5 + slope))
    let metal = AngularGradient(
      colors: [.black, .white, .gray, .black, .white, .gray, .black, .white, .black],
      center: .center, angle: .radians(0.6 + sin(phase) * 0.65))
    ZStack {
      if bright {
        contour.fill(Alloy.silver)
        contour.fill(light).opacity(0.68)
      } else {
        contour.fill(
          LinearGradient(
            colors: [
              .white.opacity(0.13), .white.opacity(0.022), .black.opacity(0.18),
              .white.opacity(0.06),
            ], startPoint: .top, endPoint: .bottom))
        contour.fill(light).opacity(0.065)
      }
      contour.strokeBorder(metal, lineWidth: 4).blur(radius: 3).opacity(bright ? 0.67 : 0.22)
      contour.strokeBorder(metal, lineWidth: 1).opacity(bright ? 0.95 : 0.54)
      contour.strokeBorder(light, lineWidth: 1.35).opacity(0.87)
    }.clipShape(contour).opacity(strength).allowsHitTesting(false)
  }
}

struct LiquidRim: ViewModifier {
  let radius: CGFloat
  var energy: Double
  var offset: Double = 0
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.scenePhase) private var scene
  @AppStorage("calm") private var calm = false
  func body(content: Content) -> some View {
    let still = reduced || calm || scene != .active
    content.overlay {
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || energy == 0)) { frame in
        let t = frame.date.timeIntervalSinceReferenceDate
        let phase = still ? 0.7 : offset + energy * (sin(t * 1.57) + 0.35 * cos(t * 2.37))
        SilverSkin(radius: radius, phase: phase, strength: 0.53 + energy * 0.46)
      }.allowsHitTesting(false)
    }
  }
}

struct MetalPress: ButtonStyle {
  var compact = false
  var bright = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  func makeBody(configuration: Configuration) -> some View {
    let down = configuration.isPressed
    let still = reduced || calm
    configuration.label
      .padding(.horizontal, compact ? 9 : 15)
      .frame(minHeight: compact ? 34 : 42)
      .foregroundStyle(bright ? Color.black : Color.white)
      .background { SilverSkin(radius: 32, phase: down && !still ? 1.55 : -0.92, bright: bright) }
      .glassEffect(.regular.interactive(), in: .capsule)
      .scaleEffect(x: down && !still ? 0.953 : 1, y: down && !still ? 0.90 : 1)
      .brightness(down ? 0.08 : 0)
      .animation(
        still ? nil : down ? .easeOut(duration: 0.11) : .spring(duration: 0.46, bounce: 0.26),
        value: down)
  }
}

struct Quicksilver: ViewModifier {
  let signal: Int
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  func body(content: Content) -> some View {
    if calm || reduced {
      content
    } else {
      content.keyframeAnimator(initialValue: 0.0, trigger: signal) { view, progress in
        view.scaleEffect(x: 1 + progress * 0.022, y: 1 - progress * 0.058, anchor: .bottom)
          .overlay {
            SilverSkin(radius: 27, phase: progress * 2 - 1, strength: 0.68 * max(0, progress))
          }
      } keyframes: { _ in
        KeyframeTrack {
          CubicKeyframe(1.0, duration: 0.13)
          SpringKeyframe(0.0, duration: 0.55, spring: .bouncy)
        }
      }
    }
  }
}

struct MercuryTap: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  func makeBody(configuration: Configuration) -> some View {
    let down = configuration.isPressed
    return configuration.label.scaleEffect(down && !calm && !reduced ? 0.82 : 1)
      .brightness(down ? 0.16 : 0)
      .animation(calm || reduced ? nil : .spring(duration: 0.34, bounce: 0.27), value: down)
  }
}
