import SwiftUI

struct UsagePage: View {
  let store: Workspace
  @State private var days = 7
  @State private var scope = "all"
  @State private var editing = false
  private var records: [UsageEntry] {
    let cal = Calendar.current
    let start = cal.date(byAdding: .day, value: 1 - days, to: cal.startOfDay(for: Date())) ?? Date()
    return store.library.usage.filter {
      $0.date >= start && (scope == "all" || $0.provider == scope)
    }
  }
  private var providerName: String {
    if scope == "all" { return "All models" }
    if scope == "local" { return "On device" }
    return store.providers.services.first { $0.id.uuidString == scope }?.label ?? "Provider"
  }
  var body: some View {
    let rows = records
    let input = rows.reduce(0) { $0 + $1.input }
    let output = rows.reduce(0) { $0 + $1.output }
    let count = rows.count
    let estimate = rows.contains { $0.estimated }
    List {
      Section {
        Picker("Provider", selection: $scope) {
          Text("All models").tag("all")
          Text("On device").tag("local")
          ForEach(store.providers.services) { Text($0.label).tag($0.id.uuidString) }
        }
        Picker("Range", selection: $days) {
          Text("Today").tag(1)
          Text("7 days").tag(7)
          Text("30 days").tag(30)
          Text("Year").tag(365)
        }.pickerStyle(.segmented)
        VStack(alignment: .leading, spacing: 9) {
          Text((estimate ? "≈ " : "") + (input + output).formatted()).font(
            .largeTitle.weight(.semibold)
          ).monospacedDigit().contentTransition(.numericText())
          Text("Total tokens · \(count) requests").foregroundStyle(.secondary)
          UsageBars(rows: rows, days: days)
        }.padding(.vertical, 8)
        LabeledContent("Input tokens", value: input.formatted())
        LabeledContent("Output tokens", value: output.formatted())
        LabeledContent("Finished", value: rows.filter { $0.state == "Finished" }.count.formatted())
        LabeledContent("Failed", value: rows.filter { $0.state == "Failed" }.count.formatted())
        if count > 0 {
          let seconds = rows.reduce(0) { $0 + $1.duration } / Double(count)
          LabeledContent("Average time", value: String(format: "%.1f s", seconds))
        }
      } header: {
        Text("Usage")
      } footer: {
        Text(
          "Requests made through Sequel on this device. Missing token counts use a UTF-8 text estimate that excludes image costs. Temporary chats count without storing message text. History covers up to one year."
        )
      }
      Section("Daily limits") {
        LimitProgress(store: store, scope: scope)
        Button("Edit limits for \(providerName)") { editing = true }
        if scope != "all", let row = rows.last(where: { $0.remaining != nil }),
          let left = row.remaining
        {
          LabeledContent("Last reported remaining requests", value: left)
        }
      }
      breakdown(rows, by: { $0.model }, title: "By model")
      breakdown(rows, by: { $0.agent ?? "Direct chat" }, title: "By agent or task")
      Section("Recent requests") {
        ForEach(rows.suffix(80).reversed()) { row in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(row.model).lineLimit(1)
              Spacer()
              Text((row.estimated ? "≈ " : "") + row.tokens.formatted()).monospacedDigit()
            }
            Text(row.name + " · " + row.state + " · " + String(format: "%.1fs", row.duration)).font(
              .caption)
            Text(row.date, format: .dateTime.month().day().hour().minute()).font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
      }
    }.navigationTitle("Usage & limits")
      .sequelSheet(isPresented: $editing) {
        LimitEditor(
          store: store, scope: scope, title: providerName,
          limit: store.library.limits[scope] ?? Limits())
      }
  }
  private func breakdown(_ rows: [UsageEntry], by group: (UsageEntry) -> String, title: String)
    -> some View
  {
    let grouped = Dictionary(grouping: rows, by: group)
    return Section(title) {
      ForEach(grouped.keys.sorted(), id: \.self) { key in
        let samples = grouped[key] ?? []
        VStack(alignment: .leading) {
          Text(key).font(.headline)
          Text("\(samples.count) requests · \(samples.reduce(0){$0+$1.tokens}) tokens").font(
            .caption
          ).foregroundStyle(.secondary)
        }
      }
    }
  }
}

private struct UsageBars: View {
  let rows: [UsageEntry]
  let days: Int
  var body: some View {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let buckets = days == 1 ? 24 : min(days, 31)
    let groups = Dictionary(grouping: rows) { row in
      if days == 1 { return calendar.component(.hour, from: row.date) }
      let span =
        calendar.dateComponents([.day], from: calendar.startOfDay(for: row.date), to: today).day
        ?? 0
      return buckets - 1 - min(buckets - 1, max(0, span * buckets / days))
    }
    let counts = (0..<buckets).map { groups[$0]?.reduce(0) { $0 + $1.tokens } ?? 0 }
    let peak = max(1, counts.max() ?? 1)
    return HStack(alignment: .bottom, spacing: 4) {
      ForEach(counts.indices, id: \.self) { i in
        Capsule().fill(.white.opacity(counts[i] == 0 ? 0.14 : 0.92))
          .frame(maxWidth: .infinity).frame(height: max(3, 74 * CGFloat(counts[i]) / CGFloat(peak)))
      }
    }.frame(height: 78, alignment: .bottom).accessibilityLabel("Tokens per time period")
  }
}

struct LimitProgress: View {
  let store: Workspace
  var scope = "all"
  var body: some View {
    let rows = store.library.usage.filter {
      Calendar.current.isDateInToday($0.date) && (scope == "all" || $0.provider == scope)
    }
    let limit = store.library.limits[scope] ?? Limits()
    VStack(alignment: .leading, spacing: 8) {
      meter("Requests", rows.count, limit.requests)
      meter("Tokens", rows.reduce(0) { $0 + $1.tokens }, limit.tokens)
    }
  }
  private func meter(_ title: String, _ used: Int, _ limit: Int) -> some View {
    VStack {
      HStack {
        Text(title)
        Spacer()
        Text(used.formatted() + " / " + (limit > 0 ? limit.formatted() : "∞")).monospacedDigit()
      }.font(.subheadline)
      if limit > 0 { ProgressView(value: min(1, Double(used) / Double(limit))).tint(.white) }
    }
  }
}

private struct LimitEditor: View {
  let store: Workspace
  let scope: String
  let title: String
  @State var limit: Limits
  @FocusState private var field: Int?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        Section {
          LabeledContent("Requests") {
            TextField("No limit", value: $limit.requests, format: .number).multilineTextAlignment(
              .trailing
            ).focused($field, equals: 1).submitLabel(.next).onSubmit { field = 2 }
          }
          LabeledContent("Tokens") {
            TextField("No limit", value: $limit.tokens, format: .number).multilineTextAlignment(
              .trailing
            ).focused($field, equals: 2).submitLabel(.done).onSubmit { field = nil }
          }
        } header: {
          Text(title)
        } footer: {
          Text(
            "Zero means unlimited. Limits reset at local midnight. Once a cap is reached, the next request is blocked. A running reply can pass the token cap. These limits do not control provider billing."
          )
        }
        .keyboardType(.numberPad)
      }.navigationTitle("Daily limits")
        .toolbar {
          ToolbarItemGroup(placement: .keyboard) {
            if field == 1 { Button("Next") { field = 2 } }
            Spacer()
            Button("Done") { field = nil }
          }
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              if store.update({ $0.limits[scope] = limit }) { dismiss() }
            }.disabled(limit.requests < 0 || limit.tokens < 0)
          }
        }
    }
  }
}
