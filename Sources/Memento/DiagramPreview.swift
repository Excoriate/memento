import SwiftUI
import WebKit

struct DiagramPreview: View {
  let sources: [String]
  @Environment(\.colorScheme) private var scheme
  @State private var selection = 0
  @State private var zoom = 1.0

  var body: some View {
    if !sources.isEmpty {
      let index = min(selection, sources.count - 1)
      VStack(spacing: 0) {
        HStack {
          Label("Mermaid", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
          if sources.count > 1 {
            Picker("Diagram", selection: $selection) {
              ForEach(sources.indices, id: \.self) { i in
                Text("\(i + 1) of \(sources.count)").tag(i)
              }
            }.labelsHidden().fixedSize()
          }
          Spacer()
          Button {
            zoom /= 1.5
          } label: {
            Image(systemName: "minus.magnifyingglass")
          }
          .disabled(zoom <= 0.5).help("Zoom out").accessibilityLabel("Zoom out")
          Button("Fit") { zoom = 1 }.help("Fit diagram to window")
          Button {
            zoom *= 1.5
          } label: {
            Image(systemName: "plus.magnifyingglass")
          }
          .disabled(zoom >= 10).help("Zoom in").accessibilityLabel("Zoom in")
        }.controlSize(.small).padding(10)
        Divider()
        DiagramCanvas(source: sources[index], dark: scheme == .dark, zoom: zoom)
          .id(sources[index]).id(scheme).frame(height: 254)
      }
      .background(.background, in: RoundedRectangle(cornerRadius: 10))
      .clipShape(RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
      .onChange(of: sources) {
        selection = 0
        zoom = 1
      }
      .onChange(of: selection) { zoom = 1 }
    }
  }
}

private struct DiagramCanvas: NSViewRepresentable {
  let source: String
  let dark: Bool
  let zoom: Double

  func makeCoordinator() -> DiagramRenderer { DiagramRenderer(source: source, dark: dark) }
  func makeNSView(context: Context) -> WKWebView { context.coordinator.makeView() }
  func updateNSView(_ view: WKWebView, context: Context) {
    context.coordinator.setZoom(zoom, in: view)
  }
}

@MainActor
final class DiagramRenderer: NSObject, WKNavigationDelegate {
  private let source: String
  private let dark: Bool
  private var zoom = 1.0
  private var started = false

  init(source: String, dark: Bool) {
    self.source = source
    self.dark = dark
  }

  private static let library: String? = {
    let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
    guard let url = bundle.url(forResource: "mermaid.min", withExtension: "js") else { return nil }
    return try? String(contentsOf: url, encoding: .utf8)
  }()

  func makeView() -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    if let library = Self.library {
      config.userContentController.addUserScript(
        WKUserScript(
          source: library, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
        ))
    }
    let view = WKWebView(frame: .zero, configuration: config)
    view.navigationDelegate = self
    view.loadHTMLString(
      """
      <!doctype html><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src blob:; base-uri 'none'; form-action 'none'">
      <meta http-equiv="x-dns-prefetch-control" content="off">
      <meta name="color-scheme" content="\(dark ? "dark" : "light")">
      <style>
        body { margin:0; display:flex; min-height:100vh; font:13px -apple-system;
               background:\(dark ? "#202124" : "#ffffff"); color:CanvasText }
        #status, #chart { margin:auto; flex:none }
        #status { padding:18px; text-align:center }
      </style><body><div id="status" role="status">Drawing diagram…</div></body>
      """, baseURL: nil)
    return view
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
    -> WKNavigationActionPolicy
  {
    !started && navigationAction.request.url?.absoluteString == "about:blank" ? .allow : .cancel
  }

  func setZoom(_ value: Double, in view: WKWebView) {
    guard value != zoom else { return }
    zoom = value
    guard started else { return }
    view.callAsyncJavaScript(
      "globalThis.scale = zoom; globalThis.fit?.()", arguments: ["zoom": value], in: nil,
      in: .defaultClient, completionHandler: nil)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    started = true
    webView.callAsyncJavaScript(
      Self.render, arguments: ["source": source, "dark": dark, "zoom": zoom], in: nil,
      in: .defaultClient
    ) { [weak webView] result in
      if case .failure = result {
        webView?.evaluateJavaScript(
          "document.body.textContent = 'Could not load the diagram renderer.'",
          completionHandler: nil)
      }
    }
  }

  // The snippet crosses as a value, never as script or HTML. Display the result as an
  // image so links and callbacks stay inert, including those in user-supplied SVG labels.
  private static let render = """
    globalThis.scale = zoom;
    const status = document.getElementById('status');
    try {
      if (!globalThis.mermaid) {
        status.textContent = 'The bundled Mermaid renderer is unavailable.';
        return;
      }
      if (source.length > 50000) {
        status.textContent = 'Diagram exceeds the 50,000 character preview limit.';
        return;
      }
      mermaid.initialize({startOnLoad:false, securityLevel:'strict', suppressErrorRendering:true,
        theme:dark ? 'dark' : 'default', htmlLabels:false, flowchart:{htmlLabels:false},
        secure:['secure','securityLevel','startOnLoad','maxTextSize','maxEdges','suppressErrorRendering','htmlLabels']});
      // A blocked image can leave Mermaid waiting for a load event indefinitely.
      const blocked = new Promise((_, reject) => {
        document.addEventListener('securitypolicyviolation', () => reject('offline'), {once:true});
        setTimeout(() => reject('timeout'), 12000);
      });
      const {svg} = await Promise.race([mermaid.render('diagram', source), blocked]);
      // Mermaid emits HTML-compatible SVG (including unbound xlink prefixes).
      // An inert template and XMLSerializer restore namespaces for the image decoder.
      const template = document.createElement('template');
      template.innerHTML = svg;
      const root = template.content.querySelector('svg');
      const xml = new XMLSerializer().serializeToString(root);
      const box = root.viewBox.baseVal;
      if (!(box.width > 0 && box.height > 0)) throw Error();
      const image = new Image();
      image.id = 'chart';
      image.alt = root.querySelector('title')?.textContent || 'Mermaid diagram';
      image.src = URL.createObjectURL(new Blob([xml], {type:'image/svg+xml'}));
      await image.decode();
      globalThis.fit = () => {
        const factor = scale * Math.min((innerWidth - 24) / box.width, (innerHeight - 24) / box.height);
        image.style.width = Math.max(1, box.width * factor) + 'px';
        image.style.height = Math.max(1, box.height * factor) + 'px';
      };
      addEventListener('resize', fit);
      document.body.replaceChildren(image);
      fit();
    } catch (reason) {
      status.textContent = (reason === 'offline' || reason?.name === 'EncodingError') ? 'Could not draw this diagram. External resources are blocked in offline previews.'
        : reason === 'timeout' ? 'Could not finish drawing this diagram. Try a smaller diagram without external images.'
        : 'Could not draw this diagram. Check the Mermaid syntax in the source.';
      document.body.replaceChildren(status);
    }
    """
}
