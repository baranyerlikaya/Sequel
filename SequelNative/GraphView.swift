import SwiftUI

private struct Camera {
  var scale: CGFloat = 1
  var offset = CGPoint.zero
  func project(_ p: CGPoint, _ size: CGSize) -> CGPoint {
    CGPoint(x: size.width / 2 + offset.x + p.x * scale, y: size.height / 2 + offset.y + p.y * scale)
  }
  func zoomed(_ factor: CGFloat, at anchor: CGPoint) -> Camera {
    let value = min(3.5, max(0.08, scale * factor))
    let ratio = value / scale
    return Camera(
      scale: value,
      offset: CGPoint(
        x: anchor.x + (offset.x - anchor.x) * ratio, y: anchor.y + (offset.y - anchor.y) * ratio))
  }
}

struct GraphView: View {
  let store: Workspace
  let openChat: (Chat) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var systemMotion
  @AppStorage("calm") private var calm = false
  private var reduced: Bool { systemMotion || calm }
  @AppStorage("graphDots") private var dots = true
  @AppStorage("graphTags") private var tags = true
  @AppStorage("graphNames") private var names = true
  @AppStorage("touch") private var haptics = true
  @State private var graph = KnowledgeGraph()
  @State private var doc = GraphDocument()
  @State private var loaded = false
  @State private var loading = true
  @State private var revision = 0
  @State private var camera = Camera()
  @State private var initial: Camera?
  @State private var dragging: String?
  @State private var dragStart: CGPoint?
  @State private var pinching = false
  @State private var selected: String?
  @State private var editing: GraphNote?
  @State private var agent: Agent?
  @State private var browser: Browser?
  @State private var warning: String?
  @State private var local = false
  @State private var didFit = false
  private enum Browser: String, Identifiable {
    case search = "Find a node"
    case link = "Edit links"
    case neighbors = "Connections"
    case help = "How links work"
    var id: String { rawValue }
  }
  private var focus: GraphNode? { graph.nodes.first { $0.id == selected } }
  private var motion: Animation? { reduced ? nil : .spring(duration: 0.48, bounce: 0.12) }
  private var related: Set<String> {
    guard let selected else { return [] }
    return graph.neighbors[selected] ?? []
  }

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        let size = proxy.size
        ZStack {
          Color.black
          if loaded {
            GraphCanvas(
              graph: graph, scale: camera.scale, pan: camera.offset, selected: selected,
              local: local, dots: dots, names: names
            )
            .contentShape(Rectangle())
            .gesture(drag(size))
            .simultaneousGesture(zoom(size))
            .simultaneousGesture(
              SpatialTapGesture().onEnded { event in
                let target = hit(event.location, size)
                select(target == selected ? nil : target)
              }
            )
            .accessibilityLabel(
              "Graph with \(graph.nodes.count) nodes. Use Find to navigate by name."
            )
            .transition(.opacity)
            if graph.nodes.isEmpty && !loading {
              ContentUnavailableView {
                Label("Your graph", systemImage: "point.3.connected.trianglepath.dotted")
              } description: {
                Text(
                  "Link local notes, chats and agents. Use [[titles]] or a shared #tag to connect them."
                )
              } actions: {
                Button("New note", systemImage: "plus") { editing = GraphNote() }.buttonStyle(
                  .glass)
              }
            }
          } else if loading {
            ProgressView()
          }
          VStack {
            Spacer()
            if let focus {
              inspector(focus)
                .id(focus.id)
                .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else if !graph.nodes.isEmpty {
              HStack(spacing: 6) {
                Button("How links work", systemImage: "info.circle") { browser = .help }.labelStyle(
                  .iconOnly
                ).frame(width: 44, height: 44)
                Text("\(graph.nodes.count) nodes · \(graph.edges.count) links").monospacedDigit()
                  .font(.subheadline)
                Button("Fit graph", systemImage: "viewfinder") { fit(size) }.labelStyle(.iconOnly)
                  .frame(width: 44, height: 44)
              }.padding(.horizontal, 18).frame(minHeight: 48).glassEffect()
            }
          }.padding(.horizontal, 14).padding(.bottom, 12)
        }
        .task(id: revision) { await build(size) }
        .onChange(of: size) { _, new in if selected == nil { fit(new) } }
      }
      .navigationDestination(
        isPresented: Binding(
          get: { agent != nil },
          set: {
            if !$0 {
              agent = nil
              revision += 1
            }
          })
      ) {
        if let agent { AgentEditor(store: store, agent: agent) }
      }
      .navigationTitle("Graph").navigationBarTitleDisplayMode(.inline)
      .toolbar {

        ToolbarItemGroup(placement: .primaryAction) {
          Button("Find", systemImage: "magnifyingglass") { browser = .search }.disabled(
            graph.nodes.isEmpty)
          Button("New note", systemImage: "plus") { editing = GraphNote() }.disabled(!loaded)
          Menu {
            Toggle("Grid", isOn: $dots)
            Toggle("Labels", isOn: $names)
            Toggle("Shared hashtags", isOn: $tags)
            Button("Reset positions", systemImage: "arrow.counterclockwise") {
              var next = doc
              next.positions = [:]
              didFit = false
              select(nil)
              commit(next)
            }.disabled(!loaded)
            Button("How links work", systemImage: "info.circle") { browser = .help }
          } label: {
            Label("Graph settings", systemImage: "ellipsis")
          }
        }
      }
    }
    .sensoryFeedback(.selection, trigger: selected) { _, _ in haptics }
    .onChange(of: store.cloudImport) { _, _ in
      do {
        doc = try GraphDocument.read(at: store.graphFile)
        revision += 1
      } catch { warning = error.localizedDescription }
    }
    .onChange(of: tags) { _, _ in revision += 1 }
    .sequelSheet(item: $browser) { route in
      if route == .help {
        GraphHelp()
      } else {
        GraphList(
          title: route.rawValue,
          nodes: graph.nodes.filter { node in
            switch route {
            case .link: return node.id != selected && node.kind != .tag
            case .neighbors: return related.contains(node.id)
            default: return true
            }
          }, origin: route == .link ? selected : nil, manual: doc.links, automatic: graph.automatic
        ) { node in
          if route == .link, let selected {
            let edge = GraphEdge(selected, node.id)
            var next = doc
            if !next.links.insert(edge).inserted { next.links.remove(edge) }
            commit(next)
          } else {
            browser = nil
            select(node.id)
          }
        }
      }
    }
    .sequelSheet(item: $editing) { note in
      NoteEditor(note: note, exists: doc.notes.contains { $0.id == note.id }) { result in
        var next = doc
        if let result {
          next.notes.removeAll { $0.id == result.id }
          next.notes.insert(result, at: 0)
          if commit(next) {
            selected = result.id.uuidString
            editing = nil
          }
        } else {
          next.remove(note.id.uuidString)
          if commit(next) {
            select(nil)
            editing = nil
          }
        }
      }
    }

    .alert(
      "Graph", isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } })
    ) {
      Button("OK") { if !loaded { dismiss() } }
    } message: {
      Text(warning ?? "")
    }
  }

  private func build(_ size: CGSize) async {
    loading = true
    if !loaded {
      do { doc = try GraphDocument.read(at: store.graphFile) } catch {
        loading = false
        warning = error.localizedDescription
        return
      }
    }
    let chats = store.chats
    let agents = store.agents
    let snapshot = doc
    let includeTags = tags
    let task = Task.detached(priority: .userInitiated) {
      KnowledgeGraph(chats: chats, agents: agents, document: snapshot, includeTags: includeTags)
    }
    let updated = await withTaskCancellationHandler(
      operation: { await task.value }, onCancel: { task.cancel() })
    guard !Task.isCancelled else { return }
    graph = updated
    loading = false
    withAnimation(reduced ? nil : .easeOut(duration: 0.32)) { loaded = true }
    if let selected, graph.positions[selected] != nil {
      select(selected)
    } else if !didFit || selected != nil {
      fit(size)
    }
  }

  @discardableResult private func commit(_ next: GraphDocument) -> Bool {
    do {
      try next.save(to: store.graphFile)
      store.graphChanged()
      doc = next
      revision += 1
      return true
    } catch {
      warning = error.localizedDescription
      return false
    }
  }

  private func select(_ target: String?) {
    withAnimation(motion) {
      selected = target
      if let target, let p = graph.positions[target] {
        let zoom = max(0.92, camera.scale)
        camera = Camera(scale: zoom, offset: CGPoint(x: -p.x * zoom, y: -p.y * zoom - 64))
      } else {
        local = false
      }
    }
  }

  private func fit(_ size: CGSize) {
    var rect = CGRect.null
    for point in graph.positions.values {
      rect = rect.union(CGRect(origin: point, size: CGSize(width: 1, height: 1)))
    }
    guard !rect.isNull, size.width > 0, size.height > 0 else { return }
    let zoom = max(
      0.08,
      min(1.2, (size.width - 80) / (rect.width + 45), (size.height - 130) / (rect.height + 45)))
    withAnimation(didFit ? motion : nil) {
      selected = nil
      local = false
      camera = Camera(scale: zoom, offset: CGPoint(x: -rect.midX * zoom, y: -rect.midY * zoom - 24))
    }
    didFit = true
  }

  private func hit(_ target: CGPoint, _ size: CGSize) -> String? {
    var nearest: String?
    var distance: CGFloat = 28
    let visible = related
    for (id, p) in graph.positions {
      if local && selected != id && !visible.contains(id) { continue }
      let screen = camera.project(p, size)
      let d = hypot(target.x - screen.x, target.y - screen.y)
      if d < distance {
        nearest = id
        distance = d
      }
    }
    return nearest
  }

  private func drag(_ size: CGSize) -> some Gesture {
    DragGesture(minimumDistance: 6)
      .onChanged { event in
        guard !pinching else { return }
        if initial == nil {
          initial = camera
          dragging = hit(event.startLocation, size)
          dragStart = dragging.flatMap { graph.positions[$0] }
        }
        let delta = event.translation
        if let id = dragging, let start = dragStart {
          graph.positions[id] = CGPoint(
            x: start.x + delta.width / camera.scale, y: start.y + delta.height / camera.scale)
        } else if let start = initial {
          camera.offset = CGPoint(x: start.offset.x + delta.width, y: start.offset.y + delta.height)
        }
      }
      .onEnded { _ in
        guard !pinching else { return }
        if let id = dragging, let point = graph.positions[id] {
          var next = doc
          next.positions[id] = point
          commit(next)
        }
        initial = nil
        dragging = nil
      }
  }

  private func zoom(_ size: CGSize) -> some Gesture {
    MagnifyGesture().onChanged { event in
      if !pinching {
        pinching = true
        initial = camera
        dragging = nil
      }
      let anchor = CGPoint(
        x: (event.startAnchor.x - 0.5) * size.width, y: (event.startAnchor.y - 0.5) * size.height)
      if let initial { camera = initial.zoomed(event.magnification, at: anchor) }
    }.onEnded { _ in
      initial = nil
      pinching = false
    }
  }

  private func inspector(_ node: GraphNode) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: node.kind.icon)
        VStack(alignment: .leading, spacing: 2) {
          Text(node.title).font(.headline).lineLimit(1)
          Text("\(node.kind.rawValue) · \(related.count) connections").font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button("Deselect", systemImage: "xmark") { select(nil) }.labelStyle(.iconOnly).frame(
          width: 44, height: 44)
      }
      HStack(spacing: 6) {
        if node.kind != .tag {
          Button(node.kind == .agent || node.kind == .note ? "Edit" : "Open") {
            if let chat = store.chats.first(where: { $0.id.uuidString == node.id }) {
              openChat(chat)
            } else if let note = doc.notes.first(where: { $0.id.uuidString == node.id }) {
              editing = note
            } else {
              agent = store.agents.first { $0.id.uuidString == node.id }
            }
          }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
          Button("Edit links", systemImage: "link") { browser = .link }.labelStyle(.iconOnly).frame(
            width: 44, height: 44
          ).contentShape(Rectangle())
        }
        Button("Connections", systemImage: "list.bullet") { browser = .neighbors }.labelStyle(
          .iconOnly
        ).frame(width: 44, height: 44).contentShape(Rectangle()).disabled(related.isEmpty)
        Spacer(minLength: 0)
        Button(
          local ? "Show all" : "Focus",
          systemImage: local ? "arrow.up.left.and.arrow.down.right" : "scope"
        ) { withAnimation(motion) { local.toggle() } }.labelStyle(.iconOnly).frame(
          width: 44, height: 44
        ).disabled(
          related.isEmpty && !local)
      }.buttonBorderShape(.capsule)
    }.buttonStyle(.plain).padding(18).frame(maxWidth: 430).glassEffect(
      .regular, in: .rect(cornerRadius: 30)
    )
  }
}

private struct GraphCanvas: View, Animatable {
  let graph: KnowledgeGraph
  var scale: CGFloat
  var pan: CGPoint
  let selected: String?
  let local: Bool
  let dots: Bool
  let names: Bool
  var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
    get { AnimatablePair(scale, AnimatablePair(pan.x, pan.y)) }
    set {
      scale = newValue.first
      pan = CGPoint(x: newValue.second.first, y: newValue.second.second)
    }
  }

  var body: some View {
    Canvas { context, size in
      let camera = Camera(scale: scale, offset: pan)
      let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -65, dy: -50)
      let adjacent = selected.flatMap { graph.neighbors[$0] } ?? []
      if dots {
        let step = max(15, 26 * scale)
        let center = camera.project(.zero, size)
        var path = Path()
        var x = center.x.truncatingRemainder(dividingBy: step)
        while x < size.width {
          var y = center.y.truncatingRemainder(dividingBy: step)
          while y < size.height {
            path.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
            y += step
          }
          x += step
        }
        context.fill(path, with: .color(.white.opacity(0.19)))
      }
      var normal = Path()
      var lit = Path()
      for e in graph.edges {
        guard let p = graph.positions[e.a], let q = graph.positions[e.b] else { continue }
        let a = camera.project(p, size)
        let b = camera.project(q, size)
        if let selected, e.includes(selected) {
          lit.move(to: a)
          lit.addLine(to: b)
        } else if !local {
          normal.move(to: a)
          normal.addLine(to: b)
        }
      }
      context.stroke(
        normal, with: .color(.white.opacity(selected == nil ? 0.21 : 0.065)), lineWidth: 1)
      context.stroke(lit, with: .color(Color.white.opacity(0.85)), lineWidth: 1.45)
      let nodes =
        graph.nodes.filter { $0.id == selected } + graph.nodes.filter { $0.id != selected }
      var labels = [CGRect]()
      for node in nodes {
        guard let pos = graph.positions[node.id] else { continue }
        let point = camera.project(pos, size)
        let active = node.id == selected
        let bright = active || selected == nil || adjacent.contains(node.id)
        if !bounds.contains(point) || (local && !bright) { continue }
        let count = graph.neighbors[node.id]?.count ?? 0
        let r: CGFloat =
          active ? 19 : min(16, 7 + sqrt(CGFloat(count)) * 2) * min(1.25, max(0.48, scale))
        let dot = CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)
        var layer = context
        layer.opacity = bright ? 1 : 0.28
        if active {
          layer.stroke(
            Path(ellipseIn: dot.insetBy(dx: -6, dy: -6)), with: .color(.white.opacity(0.38)),
            lineWidth: 1)
        }
        layer.fill(
          Path(ellipseIn: dot),
          with: .linearGradient(
            Gradient(colors: [.white, Color.gray, .white, Color.white]), startPoint: dot.origin,
            endPoint: CGPoint(x: dot.maxX, y: dot.maxY))
        )
        if r >= 10 {
          let glyph = Text(Image(systemName: node.kind.icon)).font(
            .system(size: r, weight: .semibold)
          ).foregroundColor(.black)
          layer.draw(glyph, at: point)
        }
        guard active || (names && bright && (scale > 0.5 || count > 1 || selected != nil)) else {
          continue
        }
        let title = String(node.title.prefix(20)) + (node.title.count > 20 ? "…" : "")
        let label = layer.resolve(
          Text(title).font(.system(size: active ? 15 : 12, weight: active ? .semibold : .medium))
            .foregroundColor(.white))
        let extent = label.measure(in: CGSize(width: 420, height: 50))
        let rect = CGRect(
          x: point.x - extent.width / 2, y: dot.maxY + (active ? 10 : 5), width: extent.width,
          height: extent.height)
        if labels.contains(where: { $0.intersects(rect) }) { continue }
        labels.append(rect.insetBy(dx: -4, dy: -2))
        layer.draw(label, at: CGPoint(x: point.x, y: rect.minY), anchor: .top)
      }
    }
  }
}

private struct GraphList: View {
  let title: String
  let nodes: [GraphNode]
  let origin: String?
  let manual: Set<GraphEdge>
  let automatic: Set<GraphEdge>
  let choose: (GraphNode) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var term = ""
  var body: some View {
    NavigationStack {
      List {
        if origin != nil {
          Text(
            "Tap to add or remove a link. Automatic links come from channel membership or a title reference."
          ).font(.footnote).foregroundStyle(.secondary)
        }
        ForEach(nodes.filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }) {
          node in
          let edge = GraphEdge(node.id, origin ?? "")
          let auto = automatic.contains(edge)
          let linked = manual.contains(edge)
          Button {
            choose(node)
          } label: {
            HStack {
              Image(systemName: node.kind.icon).frame(width: 28)
              VStack(alignment: .leading) {
                Text(node.title).lineLimit(2)
                Text(node.kind.rawValue).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              if linked {
                Image(systemName: "checkmark")
              } else if auto {
                Text("Automatic").font(.caption)
              }
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).disabled(auto && !linked)
        }
        if nodes.isEmpty {
          Text("Create another note or save a conversation to connect it here.").foregroundStyle(
            .secondary)
        }
      }
      .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .searchable(text: $term, prompt: "Search titles")
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
  }
}

struct NoteEditor: View {
  @State var note: GraphNote
  let exists: Bool
  let save: (GraphNote?) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var deleting = false
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          TextField("Title", text: $note.title, axis: .vertical).font(.title.bold()).lineLimit(
            1...3)
          TextField("Write a note…", text: $note.text, axis: .vertical).lineLimit(8...).lineSpacing(
            5)
          Text(
            "Use [[title]] to reference another node, or #tags to group ideas. Notes stay on this device."
          ).font(.footnote).foregroundStyle(.secondary)
          if exists {
            Button("Delete note") { deleting = true }
              .confirmationDialog(
                "Delete this note and its links?", isPresented: $deleting, titleVisibility: .visible
              ) {
                Button("Delete", role: .destructive) { save(nil) }
              }
          }
        }.padding(22)
      }.background(Color.black)
        .navigationTitle(exists ? "Note" : "New note").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", systemImage: "xmark") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save", systemImage: "checkmark") {
              note.title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
              save(note)
            }.disabled(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
    }
  }
}

private struct GraphHelp: View {
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section("Explore") {
          Text("Pinch to zoom. Drag the background to pan or drag a node to pin its position.")
          Text(
            "Tap a node to view its connections. Focus hides unrelated nodes. Tap the background to return."
          )
        }
        Section("Make connections") {
          Text(
            "Tap + to write a note. Select a node and tap the link button to connect it to another item."
          )
          Text(
            "Type [[title]] in a note or your own message to reference a unique title. Add #tags to group related items."
          )
          Text(
            "Channels link to their current agents. Renaming a title changes text matches. Manual links stay connected."
          )
        }
        Section("Privacy") {
          Text(
            "The graph is built on this device. It skips temporary chats. Notes and manual links stay local. Text you send in chat, including tags and references, goes to your selected model."
          )
        }
      }.navigationTitle("How links work")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }.halfPage()
  }
}
