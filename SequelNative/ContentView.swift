import SwiftUI

struct ContentView: View {
  #if SWIFT_PACKAGE
    @State private var phoneWidth = false
    @Environment(\.horizontalSizeClass) private var availableWidth
  #endif

  var body: some View {
    Group {
      #if SWIFT_PACKAGE
        ChatWindow(phoneWidth: $phoneWidth)
          .environment(\.horizontalSizeClass, phoneWidth ? .compact : availableWidth)
          .frame(maxWidth: phoneWidth ? 393 : .infinity)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(white: 0.06).ignoresSafeArea())
      #else
        ChatWindow()
      #endif
    }
    .preferredColorScheme(.dark)
    .environment(\.locale, Locale(identifier: "en"))
    .tint(.white)
  }
}

#if DEBUG || SWIFT_PACKAGE
  struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
  }
#endif
