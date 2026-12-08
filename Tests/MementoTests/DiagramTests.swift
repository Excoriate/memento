import Darwin
import WebKit
import XCTest

@testable import Memento

@MainActor
final class DiagramTests: XCTestCase {
  func testRecognitionPreservesCodeBoundaries() async {
    let chart = "%% comment\r\ngraph LR; A-->B"
    XCTAssertEqual(Diagram.sources(in: chart, fileExtension: nil), [chart])
    XCTAssertEqual(Diagram.sources(in: chart, fileExtension: "js"), [])
    XCTAssertEqual(Diagram.sources(in: "graph paper", fileExtension: "md"), [])
    for ext in ["MMD", "mermaid"] {
      XCTAssertEqual(
        Diagram.sources(in: "sequenceDiagram", fileExtension: ext), ["sequenceDiagram"])
    }
    let markdown = """
      ````markdown
      ```mermaid
      example only
      ```
      ````
      ```Mermaid
      flowchart TD
        A --> B
      ```
      ~~~mermaid
      sequenceDiagram
      A->>B: Hello
      ~~~~
      """
    XCTAssertEqual(
      Diagram.sources(in: markdown, fileExtension: "md"),
      [
        "flowchart TD\n  A --> B", "sequenceDiagram\nA->>B: Hello",
      ])
  }

  private func render(_ source: String, dark: Bool = false) async throws -> (
    DiagramRenderer, WKWebView, String
  ) {
    _ = NSApplication.shared
    let renderer = DiagramRenderer(source: source, dark: dark)
    let view = renderer.makeView()
    view.frame = NSRect(x: 0, y: 0, width: 400, height: 254)
    for _ in 0..<300 {
      let state =
        try await view.evaluateJavaScript(
          """
          document.getElementById('chart')?.naturalWidth > 0 ? 'drawn' : document.body?.innerText || ''
          """) as? String ?? ""
      if state == "drawn" || state.contains("Could not") || state.contains("unavailable")
        || state.contains("limit")
      {
        return (renderer, view, state)
      }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw NSError(domain: "Diagram preview timed out", code: 1)
  }

  func testRealFlowchartZoomAndIsolation() async throws {
    let (renderer, view, state) = try await render(
      """
      flowchart LR
        A["Start"] --> B{Ready?}
        B -->|Yes| C[Done]
        click C "https://example.invalid"
      """)
    XCTAssertEqual(state, "drawn")
    guard state == "drawn" else { return }
    XCTAssertFalse(view.configuration.websiteDataStore.isPersistent)
    let inert = try await view.evaluateJavaScript(
      """
      document.querySelectorAll('a,svg,iframe,script').length === 0 && typeof mermaid === 'undefined'
      """)
    XCTAssertEqual(inert as? Bool, true)
    let width = try await view.evaluateJavaScript("document.images[0].width") as? Int
    renderer.setZoom(2, in: view)
    let larger = try await view.evaluateJavaScript("document.images[0].width") as? Int
    XCTAssertGreaterThan(try XCTUnwrap(larger), try XCTUnwrap(width))

    // Exercise the active policy locally. A valid inline image would decode without CSP.
    let blocked = try await view.callAsyncJavaScript(
      """
      const image = new Image();
      image.src = 'data:image/svg+xml,<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>';
      try { await image.decode(); return false } catch { return true }
      """, arguments: [:], contentWorld: .defaultClient)
    XCTAssertEqual(blocked as? Bool, true)
  }

  func testSequenceAndSafeFailures() async throws {
    let sequence = try await render("sequenceDiagram\nAlice->>Bob: Hello", dark: true)
    XCTAssertEqual(sequence.2, "drawn")
    let broken = try await render(
      "flowchart TD\nA[</script><script>document.title='unsafe'</script>")
    XCTAssertTrue(broken.2.contains("Check the Mermaid syntax"), broken.2)
    XCTAssertNotEqual(broken.1.title, "unsafe")
    let large = try await render(String(repeating: "a", count: 50001))
    XCTAssertTrue(large.2.contains("limit"), large.2)
  }

  func testExternalImageCannotReachLoopback() async throws {
    _ = NSApplication.shared
    let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    guard socket >= 0 else { throw POSIXError(.EIO) }
    defer { close(socket) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(address.sin_len)
    try withUnsafeMutablePointer(to: &address) { pointer in
      try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { endpoint in
        guard Darwin.bind(socket, endpoint, length) == 0, listen(socket, 4) == 0,
          getsockname(socket, endpoint, &length) == 0
        else { throw POSIXError(.EIO) }
      }
    }
    var pending = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
    let url = "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/private.png"
    let (_, view, state) = try await render(
      """
      flowchart LR
        A@{ img: "\(url)", label: "Private", w: 60, h: 60 } --> B
      """)
    XCTAssertTrue(state.contains("External resources"), state)
    let result = try await view.callAsyncJavaScript(
      """
      return await new Promise(resolve => {
        setTimeout(() => resolve('timeout'), 2000);
        document.addEventListener('securitypolicyviolation', event => resolve(event.effectiveDirective));
        const image = new Image();
        image.src = url;
      });
      """, arguments: ["url": url], contentWorld: .defaultClient)
    XCTAssertEqual(result as? String, "img-src")
    try await Task.sleep(for: .milliseconds(250))
    XCTAssertEqual(poll(&pending, 1, 0), 0)
    // The same image URL must reach the listener from an unrestricted WebKit page.
    let control = WKWebView()
    control.loadHTMLString("<img src='\(url)'>", baseURL: URL(string: url))
    for _ in 0..<100 where poll(&pending, 1, 0) == 0 {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(poll(&pending, 1, 0), 1)
    control.stopLoading()
  }
}
