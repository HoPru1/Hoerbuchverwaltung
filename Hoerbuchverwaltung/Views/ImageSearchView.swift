import SwiftUI
import WebKit

/// Browserfenster mit einer Bildersuche. Ein angetipptes Bild lässt sich als Foto übernehmen.
struct ImageSearchView: View {
    /// Darunter erscheint der Hinweis, wie man an das Original kommt.
    let recommendedSide: CGFloat
    let onPick: (PhotoProcessing.Result) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var browser: ImageSearchBrowser

    init(query: String, maxSide: CGFloat = 1600, recommendedSide: CGFloat = 0,
         onPick: @escaping (PhotoProcessing.Result) -> Void) {
        self.recommendedSide = recommendedSide
        self.onPick = onPick
        _browser = State(initialValue: ImageSearchBrowser(url: ImageSearch.url(for: query), maxSide: maxSide))
    }

    var body: some View {
        NavigationStack {
            WebView(webView: browser.webView)
                .overlay {
                    if let error = browser.pageError {
                        ContentUnavailableView {
                            Label("Seite nicht erreichbar", systemImage: "wifi.slash")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Erneut versuchen") { browser.retry() }
                        }
                        .background(.background)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { selectionBar }
                .navigationTitle("Bildersuche")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Zurück", systemImage: "chevron.left") { browser.webView.goBack() }
                            .disabled(!browser.canGoBack)
                        Button("Vor", systemImage: "chevron.right") { browser.webView.goForward() }
                            .disabled(!browser.canGoForward)
                    }
                }
        }
        .interactiveDismissDisabled()
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            switch browser.selection {
            case .none where browser.isLoading:
                ProgressView()
                Text("Seite wird geladen …").font(.subheadline)
            case .none:
                Label("Tippe auf das Bild, das du übernehmen möchtest.", systemImage: "hand.tap")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .loading:
                ProgressView()
                Text("Bild wird geladen …").font(.subheadline)
            case .failed(let text):
                Label(text, systemImage: "exclamationmark.triangle").font(.subheadline)
            case .ready(let result, let size):
                if let image = UIImage(data: result.thumbnail) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .accessibilityLabel("Ausgewähltes Bild")
                }
                VStack(alignment: .leading) {
                    Text("\(Int(size.width)) × \(Int(size.height))").font(.subheadline)
                    if max(size.width, size.height) < recommendedSide {
                        Text("Klein. Schärfer: „Datei anzeigen“, dann Bild antippen.").font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Übernehmen") {
                    onPick(result)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct WebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

enum ImageSearch {
    static func query(title: String, author: String) -> String {
        [title.trimmed, author.trimmed, "Hörbuch"].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func url(for query: String) -> URL {
        var components = URLComponents(string: "https://duckduckgo.com/")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "iax", value: "images"),
            URLQueryItem(name: "ia", value: "images"),
        ]
        // URLComponents lässt „+“ stehen, Server lesen es als Leerzeichen.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    /// Nur Webadressen und eingebettete Bilder; http wird auf https gehoben, weil iOS es sonst sperrt.
    static func imageURL(_ text: String) -> URL? {
        guard var components = URLComponents(string: text) else { return nil }
        switch components.scheme?.lowercased() {
        case "http":
            components.scheme = "https"
            return components.url
        case "https": return components.url
        case "data": return text.lowercased().hasPrefix("data:image/") ? components.url : nil
        default: return nil
        }
    }

    /// Meldet angetippte Bilder, ohne die Seite zu stören. Touch statt Klick,
    /// weil Safari für Bilder ohne Link keinen Klick auslöst.
    static let script = """
    (() => {
      let start = null;
      addEventListener('touchstart', e => {
        const t = e.touches[0];
        start = e.touches.length === 1 ? { x: t.clientX, y: t.clientY, time: Date.now() } : null;
      }, { capture: true, passive: true });
      addEventListener('touchend', e => {
        const t = e.changedTouches[0];
        if (!start || Date.now() - start.time > 600 || Math.hypot(t.clientX - start.x, t.clientY - start.y) > 10) return;
        for (const el of document.elementsFromPoint(t.clientX, t.clientY)) {
          const img = el.tagName === 'IMG' ? el : null;
          if (!img) continue;
          const box = img.getBoundingClientRect();
          const url = img.currentSrc || img.src;
          if (url && box.width >= 60 && box.height >= 60) {
            webkit.messageHandlers.imageTapped.postMessage(url);
            return;
          }
        }
      }, { capture: true, passive: true });
    })();
    """
}

@MainActor @Observable
final class ImageSearchBrowser: NSObject {
    enum Selection {
        case none, loading
        case failed(String)
        case ready(PhotoProcessing.Result, CGSize)
    }

    @ObservationIgnored let webView: WKWebView
    private(set) var selection = Selection.none
    private(set) var pageError: String?
    private(set) var isLoading = true
    private(set) var canGoBack = false
    private(set) var canGoForward = false

    @ObservationIgnored private let startURL: URL
    @ObservationIgnored private let maxSide: CGFloat
    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(url: URL, maxSide: CGFloat) {
        startURL = url
        self.maxSide = maxSide
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(WKUserScript(
            source: ImageSearch.script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient
        ))
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(MessageProxy(self), contentWorld: .defaultClient, name: "imageTapped")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.isLoading) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.isLoading = view.isLoading }
            },
            webView.observe(\.canGoBack) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoForward = view.canGoForward }
            },
        ]
        webView.load(URLRequest(url: url))
    }

    func retry() {
        pageError = nil
        webView.load(URLRequest(url: webView.url ?? startURL))
    }

    fileprivate func select(_ address: String) {
        download?.cancel()
        guard let url = ImageSearch.imageURL(address) else {
            selection = .failed("Dieses Bild lässt sich nicht laden.")
            return
        }
        selection = .loading
        let referer = webView.url?.absoluteString
        download = Task {
            let loaded = await Self.load(url, referer: referer, maxSide: maxSide)
            guard !Task.isCancelled else { return }
            if let loaded {
                selection = .ready(loaded.0, loaded.1)
            } else {
                selection = .failed("Dieses Bild lässt sich nicht laden.")
            }
        }
    }

    nonisolated private static func load(_ url: URL, referer: String?, maxSide: CGFloat) async -> (PhotoProcessing.Result, CGSize)? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        if let referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard let size = UIImage(data: data)?.size, let result = PhotoProcessing.prepare(data, maxSide: maxSide) else { return nil }
            return (result, size)
        }.value
    }
}

extension ImageSearchBrowser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Keine Sprünge in andere Apps.
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        return ["http", "https", "about", "data", "blob"].contains(scheme) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { pageError = nil }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // 102: von uns abgelehnte Adresse.
        if code != NSURLErrorCancelled && code != 102 { pageError = error.localizedDescription }
    }

    /// Links für neue Fenster im selben Fenster öffnen.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
}

/// Der Content-Controller hält seinen Handler fest; der Umweg vermeidet einen Speicherkreis.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    weak var browser: ImageSearchBrowser?
    init(_ browser: ImageSearchBrowser) { self.browser = browser }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let address = message.body as? String { browser?.select(address) }
    }
}
