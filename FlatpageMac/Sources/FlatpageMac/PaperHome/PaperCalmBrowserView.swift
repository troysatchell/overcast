import AppKit
import FlatpageCore
import SwiftUI
import WebKit

/// Calm WebKit Browser: grayscale images & video, no CSS animations, no autoplay, persistent Web Apps,
/// 1-click Reading Mode (works on logged-in sites & Reddit threads), blocked-site enforcement, and EPUB/PDF auto-import.
@MainActor
public final class CalmBrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKDownloadDelegate {
    @Published public var urlText: String = "https://en.wikipedia.org/wiki/Walden"
    @Published public var pageTitle: String = "Calm Browser"
    @Published public var isLoading: Bool = false
    @Published public var calmMediaEnabled: Bool = true
    @Published public var blockedReason: String?
    @Published public var readerModeArticle: (title: String, body: String, url: String)?
    @Published public var statusToast: String?

    public let webView: WKWebView
    private weak var focusEngine: FocusLimitsEngine?
    private weak var libraryStore: LibraryAndNotesStore?
    private var pendingDownloadDestination: URL?

    private static let calmStyleScript: String = """
    (function() {
        const STYLE_ID = '__flatpage_calm_css__';
        function applyCalm(enabled) {
            let el = document.getElementById(STYLE_ID);
            if (!enabled) { if (el) el.remove(); return; }
            if (!el) {
                el = document.createElement('style');
                el.id = STYLE_ID;
                el.textContent = `
                    *, *::before, *::after {
                        animation-duration: 0.001ms !important;
                        animation-iteration-count: 1 !important;
                        transition-duration: 0.001ms !important;
                        scroll-behavior: auto !important;
                    }
                    img, video, picture, canvas, svg {
                        filter: grayscale(100%) contrast(0.95) !important;
                    }
                `;
                (document.head || document.documentElement).appendChild(el);
            }
            document.querySelectorAll('video, audio').forEach(m => {
                m.autoplay = false;
                if (!m.paused) { try { m.pause(); } catch(e) {} }
            });
        }
        window.__flatpageSetCalm = applyCalm;
        applyCalm(true);
    })();
    """

    private static let readerExtractorJS: String = """
    (function() {
        const title = (document.querySelector('h1')?.innerText || document.title || '').trim();
        const root = document.querySelector('article')
            || document.querySelector('main')
            || document.querySelector('[role="main"]')
            || document.querySelector('#mw-content-text')
            || document.body;
        const blocks = [];
        const nodes = root.querySelectorAll('h1, h2, h3, p, blockquote, li, shreddit-comment');
        nodes.forEach(n => {
            const t = (n.innerText || '').trim();
            if (t.length > 24 && !blocks.includes(t)) {
                blocks.push(t);
            }
        });
        const body = blocks.length > 0 ? blocks.join('\\n\\n') : (root.innerText || '').trim();
        return JSON.stringify({ title: title, body: body, url: location.href });
    })();
    """

    public init(focusEngine: FocusLimitsEngine, libraryStore: LibraryAndNotesStore) {
        self.focusEngine = focusEngine
        self.libraryStore = libraryStore

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Keeps Claude, WhatsApp, Substack signed in!
        config.mediaTypesRequiringUserActionForPlayback = .all // Strictly blocks autoplay!

        let userScript = WKUserScript(source: Self.calmStyleScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        self.webView.navigationDelegate = self
        navigate(to: urlText)
    }

    public func navigate(to raw: String) {
        readerModeArticle = nil
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.contains("://") {
            if trimmed.contains(".") && !trimmed.contains(" ") {
                trimmed = "https://\(trimmed)"
            } else {
                let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
                trimmed = "https://duckduckgo.com/?q=\(encoded)"
            }
        }
        urlText = trimmed

        if let reason = focusEngine?.activeBlockReason(forURL: trimmed) {
            blockedReason = reason
            webView.loadHTMLString("", baseURL: nil)
            return
        }

        blockedReason = nil
        if let url = URL(string: trimmed) {
            webView.load(URLRequest(url: url))
        }
    }

    public func toggleCalmMedia() {
        calmMediaEnabled.toggle()
        webView.evaluateJavaScript("window.__flatpageSetCalm && window.__flatpageSetCalm(\(calmMediaEnabled ? "true" : "false"));")
    }

    public func extractReadingMode(saveToLibrary: Bool) {
        webView.evaluateJavaScript(Self.readerExtractorJS) { [weak self] result, _ in
            Task { @MainActor in
                guard let self,
                      let jsonStr = result as? String,
                      let data = jsonStr.data(using: .utf8),
                      let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
                    return
                }
                let title = parsed["title"] ?? self.pageTitle
                let body = parsed["body"] ?? ""
                let url = parsed["url"] ?? self.urlText
                if saveToLibrary {
                    _ = self.libraryStore?.saveArticleToLibrary(title: title, sourceURL: url, cleanText: body)
                    self.flashToast("Saved “\(title)” to Library")
                } else {
                    self.readerModeArticle = (title, body, url)
                }
            }
        }
    }

    private func flashToast(_ msg: String) {
        statusToast = msg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if statusToast == msg { statusToast = nil }
        }
    }

    // MARK: - WKNavigationDelegate

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url {
            let ext = url.pathExtension.lowercased()
            if ext == "epub" || ext == "pdf" {
                decisionHandler(.download)
                return
            }
            if let reason = focusEngine?.activeBlockReason(forURL: url.absoluteString) {
                blockedReason = reason
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        pageTitle = webView.title ?? "Calm Browser"
        if let current = webView.url?.absoluteString {
            urlText = current
        }
        webView.evaluateJavaScript("window.__flatpageSetCalm && window.__flatpageSetCalm(\(calmMediaEnabled ? "true" : "false"));")
    }

    // MARK: - WKDownloadDelegate (Auto-imports downloaded EPUB/PDF directly to Books Library!)

    public func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
        let dest = (libraryStore?.booksDir ?? FileManager.default.temporaryDirectory).appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: dest)
        pendingDownloadDestination = dest
        completionHandler(dest)
    }

    public func downloadDidFinish(_ download: WKDownload) {
        if let dest = pendingDownloadDestination {
            _ = libraryStore?.importBook(from: dest)
            flashToast("Imported \(dest.lastPathComponent) into Books")
            pendingDownloadDestination = nil
        }
    }
}

private struct CalmWebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

public struct PaperCalmBrowserView: View {
    @ObservedObject var model: CalmBrowserModel
    @ObservedObject var store: LibraryAndNotesStore

    private var paperBG: Color { Color(red: 0.955, green: 0.942, blue: 0.910) }
    private var ink: Color { Color(white: 0.13) }
    private var mutedInk: Color { Color(white: 0.45) }

    public init(model: CalmBrowserModel, store: LibraryAndNotesStore) {
        self.model = model
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Address + Calm controls bar
            HStack(spacing: 10) {
                Button { model.webView.goBack() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(ink)
                Button { model.webView.goForward() } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(ink)
                Button { model.webView.reload() } label: { Image(systemName: model.isLoading ? "xmark" : "arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(ink)

                TextField("Enter URL or search…", text: $model.urlText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(red: 0.98, green: 0.97, blue: 0.95))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .onSubmit { model.navigate(to: model.urlText) }

                Button {
                    if model.readerModeArticle != nil {
                        model.readerModeArticle = nil
                    } else {
                        model.extractReadingMode(saveToLibrary: false)
                    }
                } label: {
                    Label(model.readerModeArticle == nil ? "Reader" : "Web", systemImage: "doc.plaintext")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(model.readerModeArticle != nil ? paperBG : ink)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(model.readerModeArticle != nil ? ink : Color.black.opacity(0.06)))
                }
                .buttonStyle(.plain)

                Button {
                    model.extractReadingMode(saveToLibrary: true)
                } label: {
                    Label("Save", systemImage: "bookmark")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
                .help("Save clean article to Reading Library")

                Button {
                    model.toggleCalmMedia()
                } label: {
                    Text(model.calmMediaEnabled ? "Calm: On" : "Calm: Off")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(mutedInk)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            // Pinned Web Apps bar (Claude, Wikipedia, Substack, WhatsApp...)
            HStack(spacing: 8) {
                ForEach(store.bookmarks.filter(\.isPinnedWebApp)) { app in
                    Button {
                        model.navigate(to: app.url)
                    } label: {
                        Text(app.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(ink)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if let toast = model.statusToast {
                    Text(toast)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ink)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            Divider().overlay(Color.black.opacity(0.08))

            // Body: Blocked page OR Reader view OR Live Calm WebView
            if let reason = model.blockedReason {
                VStack(spacing: 12) {
                    Image(systemName: "hand.raised")
                        .font(.system(size: 32, weight: .ultraLight))
                        .foregroundStyle(mutedInk)
                    Text("Site Blocked")
                        .font(.system(size: 22, weight: .medium, design: .serif))
                        .foregroundStyle(ink)
                    Text(reason)
                        .font(.system(size: 13.5))
                        .foregroundStyle(mutedInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let article = model.readerModeArticle {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text(URL(string: article.url)?.host ?? "Reading Mode")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(mutedInk)
                            Spacer()
                            Button("Save to Library") {
                                _ = store.saveArticleToLibrary(title: article.title, sourceURL: article.url, cleanText: article.body)
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .buttonStyle(.bordered)
                        }
                        Text(article.title)
                            .font(.system(size: 28, weight: .medium, design: .serif))
                            .foregroundStyle(ink)
                        ForEach(Array(article.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, p in
                            Text(p)
                                .font(.system(size: 17.5, design: .serif))
                                .lineSpacing(7)
                                .foregroundStyle(ink)
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(40)
                    .frame(maxWidth: .infinity)
                }
            } else {
                CalmWebViewRepresentable(webView: model.webView)
            }
        }
        .background(paperBG)
    }
}
