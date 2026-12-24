import SwiftUI

struct ChatInsights: View {
  let store: Workspace
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showing = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("calm") private var calm = false
  private var last: TokenReport? {
    store.current.messages.last(where: { $0.report != nil })?.report
  }
  private var choices: [ThinkingEffort] { store.chatService?.efforts ?? [.auto] }
  private var label: String {
    choices.count == 1 ? "Context" : "Thinking · " + store.effort.rawValue.capitalized
  }
  var body: some View {
    Button {
      showing = true
    } label: {
      let layout =
        typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
        : AnyLayout(HStackLayout(spacing: 6))
      layout {
        Label(label, systemImage: choices.count > 1 ? "slider.horizontal.3" : "chart.bar")
          .lineLimit(1)
        if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
        Text("≈ \(store.contextEstimate.formatted()) tokens")
          .monospacedDigit().contentTransition(reduced || calm ? .identity : .numericText())
        if !typeSize.isAccessibilitySize { Image(systemName: "chevron.up").font(.caption2) }
      }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("chat.insights")
      .sequelSheet(isPresented: $showing) {
        NavigationStack {
          Form {
            Section {
              LabeledContent(
                "Model",
                value: store.chatService?.model ?? (store.needsDevice ? "On device" : "Unavailable")
              )
              if choices.count > 1 {
                Picker(
                  "Thinking effort", selection: Binding(get: { store.effort }, set: store.setEffort)
                ) {
                  ForEach(choices, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }.pickerStyle(.menu).disabled(store.busy)
              }
            } header: {
              Text("Thinking effort")
            } footer: {
              Text(
                choices.count == 1
                  ? "This model manages its own effort."
                  : "Changes apply to the next reply in this chat. Higher effort can increase cost and latency. Use Auto if your provider rejects the setting."
              )
            }
            Section {
              LabeledContent(
                "Estimated text", value: "≈ " + store.contextEstimate.formatted() + " tokens")
              if let count = store.chatService?.contextMessages {
                LabeledContent("History window", value: "\(count) messages")
              }
              if let report = last {
                if let model = report.model { LabeledContent("Last reply", value: model) }
                if let input = report.input {
                  LabeledContent("Input tokens", value: input.formatted())
                }
                if let output = report.output {
                  LabeledContent("Output tokens", value: output.formatted())
                }
                if let reasoning = report.reasoningTokens {
                  LabeledContent("Thinking tokens", value: reasoning.formatted())
                }
              }
            } header: {
              Text("Context and usage")
            } footer: {
              Text(
                "The estimate includes text and instructions. Images and retrieved excerpts may use additional tokens. Last reply counts come from the provider when available."
              )
            }
            Section("Daily usage") { LimitProgress(store: store) }
          }.navigationTitle("Chat details").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { showing = false } }
        }.halfPage()
      }
  }
}

struct SummaryDisclosure: View {
  let summary: String
  let live: Bool
  @State private var expanded = false
  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      Text(verbatim: summary).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true).frame(
          maxWidth: .infinity, alignment: .leading
        )
        .padding(.vertical, 6)
    } label: {
      Label(live ? "Thinking summary · Live" : "Thinking summary", systemImage: "text.alignleft")
        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
    }.tint(.secondary)
  }
}
