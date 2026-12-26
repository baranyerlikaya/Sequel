import SwiftUI
import WebKit

struct RichAnswer: View {
  let text: String
  let streaming: Bool
  let size: CGFloat
  let spacing: Double
  @State private var height: CGFloat = 32
  @State private var failed = false

  static func hasFormula(_ text: String) -> Bool {
    text.range(
      of: #"(?m)(?:\$[^$\n]+\$|\$\$|\\[\[(]|\\begin\{|^\s*\[\s*$|^\x60{3}(?:math|latex|tex))"#,
      options: .regularExpression) != nil
  }

  static func needsLayout(_ text: String) -> Bool {
    text.range(
      of:
        #"(?m)(?:[$]|\\[\[(]|\\begin\{|^\s*\[\s*$|\x60|\||!\[|^\s*(?:#{1,6} |>|[-*+] |\d+\. |~~~))"#,
      options: .regularExpression) != nil
  }

  var body: some View {
    if failed {
      Text(text).textSelection(.enabled)
    } else {
      Document(answer: self, height: $height, failed: $failed)
        .frame(maxWidth: .infinity).frame(height: height)
    }
  }

  private struct Document: UIViewRepresentable {
    let answer: RichAnswer
    @Binding var height: CGFloat
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
      let config = WKWebViewConfiguration()
      config.websiteDataStore = .nonPersistent()
      config.userContentController.add(context.coordinator, name: "layout")
      let web = WKWebView(frame: .zero, configuration: config)
      web.navigationDelegate = context.coordinator
      web.isOpaque = false
      web.backgroundColor = .clear
      web.scrollView.isScrollEnabled = false
      web.scrollView.contentInsetAdjustmentBehavior = .never
      web.loadHTMLString(Coordinator.asset("ChatPage"), baseURL: nil)
      return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
      let c = context.coordinator
      c.doc = self
      c.refresh(web)
    }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
      coordinator.pending?.cancel()
      web.configuration.userContentController.removeScriptMessageHandler(forName: "layout")
      web.stopLoading()
    }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
      var doc: Document
      var ready = false
      var diagram = false
      var pending: Task<Void, Never>?
      var previous: (String, CGFloat, Double, Bool)?
      init(_ doc: Document) { self.doc = doc }
      static func asset(_ name: String) -> String {
        guard let data = NSDataAsset(name: name)?.data else { return "" }
        return String(decoding: data, as: UTF8.self)
      }
      static let renderer = asset("ChatRender")
      static let diagrams = asset("ChatDiagram")

      func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
        web.evaluateJavaScript(Self.renderer + "\n;void 0") { [weak self] _, error in
          guard let self else { return }
          if error != nil {
            self.doc.failed = true
            return
          }
          self.ready = true
          self.refresh(web)
        }
      }
      func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { doc.failed = true }
      func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
      ) {
        if action.navigationType == .other && action.request.url?.absoluteString == "about:blank" {
          decisionHandler(.allow)
        } else {
          decisionHandler(.cancel)
          if action.navigationType == .linkActivated, let url = action.request.url,
            ["http", "https"].contains(url.scheme?.lowercased() ?? "")
          {
            UIApplication.shared.open(url)
          }
        }
      }
      func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
      ) {
        if let n = message.body as? NSNumber, n.doubleValue.isFinite {
          doc.height = max(24, CGFloat(n.doubleValue) + 2)
        }
      }
      func refresh(_ web: WKWebView) {
        guard ready else { return }
        if pending != nil && doc.answer.streaming { return }
        pending?.cancel()
        pending = Task { [weak self, weak web] in
          if self?.doc.answer.streaming == true { try? await Task.sleep(for: .milliseconds(120)) }
          guard let self, let web, !Task.isCancelled else { return }
          self.pending = nil
          let a = self.doc.answer
          let next = (a.text, a.size, a.spacing, a.streaming)
          if let previous = self.previous, previous == next { return }
          self.previous = next
          do {
            if !a.streaming && !self.diagram && a.text.localizedCaseInsensitiveContains("mermaid") {
              _ = try await web.evaluateJavaScript(Self.diagrams + "\n;void 0")
              self.diagram = true
            }
            _ = try await web.callAsyncJavaScript(
              "await window.draw(body,sz,sp,live);return true",
              arguments: [
                "body": a.text, "sz": Double(a.size), "sp": a.spacing, "live": a.streaming,
              ],
              in: nil, contentWorld: .page)
          } catch { if !Task.isCancelled { self.doc.failed = true } }
        }
      }
    }
  }
}
