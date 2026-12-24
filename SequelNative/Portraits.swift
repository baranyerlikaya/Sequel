import PhotosUI
import SwiftUI

struct AgentAvatar: View {
  var style: AgentStyle
  var size: CGFloat = 42
  var speaking = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  @Environment(\.scenePhase) private var scene
  @State private var phase = Double.random(in: 0...3)
  private var face: Portrait { style.portrait ?? Portrait() }
  var body: some View {
    let paused =
      scene != .active || reduced || calm || style.motion == "Still" || (size < 36 && !speaking)
    let image = face.photo.flatMap { UIImage(data: $0) }
    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: paused)) { frame in
      let t = paused ? 0 : frame.date.timeIntervalSinceReferenceDate + phase
      let sway = style.motion == "Float" ? 2.4 : 1.0
      let breath = sin(t * 1.9) * sway
      ZStack {
        if let image {
          GeometryReader { proxy in
            let scale = max(size / image.size.width, size / image.size.height) * face.zoom
            let w = image.size.width * scale
            let h = image.size.height * scale
            Image(uiImage: image).resizable().saturation(0)
              .frame(width: w, height: h)
              .position(
                x: size / 2 + (w - size) * face.x / 2, y: size / 2 + (h - size) * face.y / 2)
          }.scaleEffect(1.018 + 0.007 * breath)
            .clipShape(.circle)
        } else if let icon = face.symbol {
          Circle().fill(.primary.opacity(0.12))
          Image(systemName: icon).font(.system(size: size * 0.45, weight: .medium))
            .scaleEffect(1 + 0.025 * breath)
        } else {
          OrbDrawing(
            mood: face.orbMood, tint: face.orbTint, time: t,
            energy: paused ? 0 : style.motion == "Float" ? 1.5 : 0.8, speaking: speaking && !paused)
        }
      }.frame(width: size, height: size)
    }.frame(width: size, height: size).accessibilityHidden(true)
  }
}

extension OrbTint {
  fileprivate var color: Color {
    Color(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}

private struct OrbDrawing: View {
  let mood: OrbMood
  let tint: OrbTint
  let time: Double
  let energy: Double
  let speaking: Bool
  @State private var previous: OrbMood?
  @State private var changed = 0.0
  var body: some View {
    let now = OrbGeometry(mood: mood, t: time, energy: energy, speaking: speaking)
    let before = OrbGeometry(mood: previous ?? mood, t: time, energy: energy, speaking: speaking)
    let elapsed = min(1, max(0, (time - changed) / 0.5))
    let mix = energy == 0 || elapsed == 1 ? 1 : 1 - exp(-6 * elapsed) * cos(8 * elapsed)
    let paint = tint.color
    Canvas { context, size in
      func blend(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * mix, y: a.y + (b.y - a.y) * mix)
      }
      context.scaleBy(x: size.width / 100, y: size.height / 100)
      var path = Path()
      path.move(to: blend(before.edge(0), now.edge(0)))
      for i in 1..<96 { path.addLine(to: blend(before.edge(i), now.edge(i))) }
      path.closeSubpath()
      context.fill(path, with: .color(paint))
      let gradient = Gradient(stops: [
        .init(color: .white.opacity(0.56), location: 0),
        .init(color: .white.opacity(0.04), location: 0.47),
        .init(color: .black.opacity(0.15), location: 0.78),
        .init(color: .black.opacity(0.33), location: 0.94),
        .init(color: .white.opacity(0.32), location: 1),
      ])
      context.fill(
        path,
        with: .radialGradient(
          gradient, center: CGPoint(x: 35 + now.lift * 3, y: 24), startRadius: 0, endRadius: 72))
      context.stroke(path, with: .color(.white.opacity(0.48)), lineWidth: 1.1)
      for side in [-1.0, 1.0] {
        let a = before.eye(side)
        let b = now.eye(side)
        var eye = Path()
        eye.move(to: blend(a[0], b[0]))
        eye.addQuadCurve(to: blend(a[2], b[2]), control: blend(a[1], b[1]))
        context.stroke(
          eye, with: .color(Color(white: 0.035)),
          style: StrokeStyle(
            lineWidth: before.width + (now.width - before.width) * mix, lineCap: .round))
      }
    }.onChange(of: mood) { old, _ in
      previous = old
      changed = time
    }
  }
}
struct AvatarPicker: View {
  @Binding var style: AgentStyle
  @Environment(\.verticalSizeClass) private var height
  @State private var draft: Portrait
  @State private var motion: String
  @State private var selected: PhotosPickerItem?
  @State private var issue = ""
  @Environment(\.dismiss) private var dismiss
  init(style: Binding<AgentStyle>) {
    _style = style
    _draft = State(initialValue: style.wrappedValue.portrait ?? Portrait())
    let m = style.wrappedValue.motion
    _motion = State(initialValue: ["Still", "Float", "Natural"].contains(m) ? m : "Natural")
  }
  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        AgentAvatar(
          style: AgentStyle(portrait: draft, motion: motion), size: height == .compact ? 64 : 112
        )
        .frame(maxWidth: .infinity).padding(.top, 6)
        Form {
          if draft.photo == nil {
            Section {
              IconGrid(
                selection: Binding(get: { draft.symbol ?? "sparkles" }, set: { draft.symbol = $0 }))
              if draft.symbol != nil { Button("Use animated face") { draft.symbol = nil } }
            }
            Section("Mood") {
              LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 14) {
                ForEach(OrbMood.allCases, id: \.self) { mood in
                  let chosen = mood == draft.orbMood
                  Button {
                    draft.symbol = nil
                    draft.mood = mood
                  } label: {
                    VStack(spacing: 4) {
                      OrbDrawing(
                        mood: mood, tint: draft.orbTint, time: 0, energy: 0, speaking: false
                      )
                      .frame(width: 42, height: 42)
                      Text(mood.rawValue).font(.caption).minimumScaleFactor(0.7)
                    }.padding(.vertical, 8).frame(maxWidth: .infinity)
                      .background(.white.opacity(chosen ? 0.12 : 0), in: .rect(cornerRadius: 18))
                      .overlay {
                        if chosen {
                          RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.65))
                        }
                      }
                      .contentShape(Rectangle())
                  }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
                }
              }
            }
            Section("Color") {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 6) {
                ForEach(OrbTint.allCases, id: \.self) { tint in
                  let chosen = tint == draft.orbTint
                  Button {
                    draft.tint = tint
                  } label: {
                    Circle().fill(tint.color).frame(width: 32, height: 32)
                      .overlay {
                        if chosen {
                          Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(
                            .black)
                        }
                      }
                      .frame(width: 44, height: 44).contentShape(Rectangle())
                  }.buttonStyle(.plain).accessibilityLabel(tint.rawValue).accessibilityAddTraits(
                    chosen ? .isSelected : [])
                }
              }
            }
          }
          Picker("Motion", selection: $motion) {
            ForEach(["Natural", "Float", "Still"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
          Section {
            PhotosPicker(selection: $selected, matching: .images) {
              Label(draft.photo == nil ? "Choose photo" : "Replace photo", systemImage: "photo")
            }
            if !issue.isEmpty { Text(issue) }
            if draft.photo != nil {
              Button("Use shape avatar") {
                draft.photo = nil
                selected = nil
              }
              LabeledContent("Zoom") { Slider(value: $draft.zoom, in: 1...3) }
              LabeledContent("Horizontal") { Slider(value: $draft.x, in: -1...1) }
              LabeledContent("Vertical") { Slider(value: $draft.y, in: -1...1) }
            }
          }
        }
      }.navigationTitle("Avatar").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
              style.portrait = draft
              style.motion = motion
              dismiss()
            }
          }
        }
        .task(id: selected) {
          guard let selected else { return }
          do {
            guard let data = try await selected.loadTransferable(type: Data.self),
              let source = UIImage(data: data),
              let thumbnail = await source.byPreparingThumbnail(
                ofSize: CGSize(width: 768, height: 768)),
              let jpeg = thumbnail.jpegData(compressionQuality: 0.87)
            else { throw FeatureIssue.invalid }
            try Task.checkCancellation()
            draft.photo = jpeg
            draft.zoom = 1
            draft.x = 0
            draft.y = 0
            issue = ""
          } catch { if !Task.isCancelled { issue = "Couldn’t load this photo." } }
        }
    }
  }
}
