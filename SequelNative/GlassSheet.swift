import SwiftUI

// Let iOS render its own glass and adapt the sheet to split-screen widths.
extension View {
  func sequelSheet<Body: View>(
    isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping () -> Body
  ) -> some View {
    sheet(isPresented: isPresented, onDismiss: onDismiss) { content().modifier(PanelStyle()) }
  }
  func sequelSheet<Item: Identifiable, Body: View>(
    item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping (Item) -> Body
  ) -> some View {
    sheet(item: item, onDismiss: onDismiss) { value in content(value).modifier(PanelStyle()) }
  }
}
private struct PanelStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .scrollContentBackground(.hidden)
      .presentationBackground {
        ZStack(alignment: .top) {
          Rectangle().fill(.ultraThinMaterial)
          Color.black.opacity(0.52)
          SilverSkin(radius: 34, phase: 0.93, strength: 0.5).mask(
            LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
        }
      }
      .presentationDragIndicator(.visible)
      .presentationSizing(.form)
      .presentationCornerRadius(34)
      .presentationContentInteraction(.resizes)
      .preferredColorScheme(.dark)
      .tint(.white)
  }
}
extension View {
  func halfPage() -> some View {
    presentationDetents([.medium, .large])
  }
}
