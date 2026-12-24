import SwiftUI
import WidgetKit

struct Moment: TimelineEntry { let date = Date() }
struct Shortcuts: TimelineProvider {
  func placeholder(in context: Context) -> Moment { Moment() }
  func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
    completion(Moment())
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
    completion(Timeline(entries: [Moment()], policy: .never))
  }
}

struct LaunchPad: View {
  @Environment(\.widgetFamily) private var family
  let workspace: Bool
  var main: URL { URL(string: workspace ? "sequel://dashboard" : "sequel://new")! }
  var body: some View {
    Group {
      if family == .accessoryCircular {
        Image(systemName: workspace ? "square.grid.2x2" : "square.and.pencil").font(.title3)
          .widgetAccentable()
      } else {
        HStack(spacing: 16) {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Image(systemName: workspace ? "square.grid.2x2" : "square.and.pencil")
                .font(.title2.weight(.medium)).widgetAccentable()
              Spacer()
              Image(systemName: "arrow.up.right").foregroundStyle(.secondary).font(.caption.bold())
            }
            Spacer()
            Text("Sequel").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(workspace ? "Dashboard" : "New chat").font(.title3.weight(.semibold)).lineLimit(1)
              .minimumScaleFactor(0.68)
          }.frame(maxWidth: .infinity, alignment: .leading)
          if family == .systemMedium {
            VStack(spacing: 6) {
              if workspace {
                shortcut("Library", "folder", "library")
                shortcut("Usage", "chart.bar", "usage")
                shortcut("Jobs", "calendar", "schedule")
              } else {
                shortcut("Agents", "person.2", "agents")
                shortcut("Graph", "point.3.connected.trianglepath.dotted", "graph")
                shortcut("Dashboard", "square.grid.2x2", "dashboard")
              }
            }.frame(maxWidth: .infinity)
          }
        }.foregroundStyle(.white)
      }
    }.containerBackground(for: .widget) {
      RadialGradient(
        colors: [
          Color(white: 0.32), Color(white: 0.105),
          .black,
        ], center: .topLeading, startRadius: 0, endRadius: 230)
    }.widgetURL(main)
  }
  func shortcut(_ name: String, _ symbol: String, _ route: String) -> some View {
    Link(destination: URL(string: "sequel://" + route)!) {
      Label(name, systemImage: symbol).font(.footnote.weight(.medium)).lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 12).background(.white.opacity(0.1), in: Capsule())
    }
  }
}
struct ChatWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Sequel.Chat", provider: Shortcuts()) { _ in
      LaunchPad(workspace: false)
    }
    .configurationDisplayName("Quick chat")
    .description("Start a conversation or explore your graph.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
  }
}
struct WorkspaceWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Sequel.Workspace", provider: Shortcuts()) { _ in
      LaunchPad(workspace: true)
    }
    .configurationDisplayName("Workspace")
    .description("Open the dashboard, library, usage or jobs.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
  }
}
@main struct SequelWidgets: WidgetBundle {
  var body: some Widget {
    ChatWidget()
    WorkspaceWidget()
  }
}
