import SwiftUI
import Observation
import WebKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Smart PDF URL Detection & Resolution

nonisolated enum RSSPDFURLResolver {
    static func isLikelyPDFURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return true }
        let path = url.path.lowercased()
        if path.hasSuffix(".pdf") || path.contains("/pdf/") || path.hasSuffix("/pdf") {
            return true
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems {
            for item in items {
                let name = item.name.lowercased()
                let value = (item.value ?? "").lowercased()
                if (name == "format" || name == "type" || name == "download") && value == "pdf" {
                    return true
                }
                if value.hasSuffix(".pdf") {
                    return true
                }
            }
        }
        return false
    }

    /// Resolves either a direct PDF URL or an academic abstract page (arXiv, OpenReview, HuggingFace Papers, ACL Anthology)
    /// into a direct downloadable PDF URL.
    static func inferredPDFURL(from rawURL: URL) -> URL? {
        if isLikelyPDFURL(rawURL) {
            return upgradedHTTPS(rawURL)
        }

        let host = (rawURL.host ?? "").lowercased()
        let path = rawURL.path

        // arXiv: /abs/<id> or /html/<id> -> https://arxiv.org/pdf/<id>.pdf
        if host == "arxiv.org" || host.hasSuffix(".arxiv.org") {
            for prefix in ["/abs/", "/html/"] {
                if path.hasPrefix(prefix) {
                    var paperID = String(path.dropFirst(prefix.count))
                        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    if !paperID.isEmpty {
                        if !paperID.lowercased().hasSuffix(".pdf") {
                            paperID += ".pdf"
                        }
                        return URL(string: "https://arxiv.org/pdf/\(paperID)")
                    }
                }
            }
        }

        // OpenReview: /forum?id=XXXX -> https://openreview.net/pdf?id=XXXX
        if host == "openreview.net" || host.hasSuffix(".openreview.net"),
           path.lowercased() == "/forum",
           let components = URLComponents(url: rawURL, resolvingAgainstBaseURL: false),
           let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
           !id.isEmpty {
            return URL(string: "https://openreview.net/pdf?id=\(id)")
        }

        // HuggingFace Papers: /papers/2501.12345 -> https://arxiv.org/pdf/2501.12345.pdf
        if host == "huggingface.co" || host.hasSuffix(".huggingface.co"),
           path.hasPrefix("/papers/") {
            let candidate = String(path.dropFirst("/papers/".count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if candidate.range(of: #"^\d{4}\.\d{4,5}(v\d+)?$"#, options: .regularExpression) != nil {
                return URL(string: "https://arxiv.org/pdf/\(candidate).pdf")
            }
        }

        // ACL Anthology: /2024.acl-long.123/ -> https://aclanthology.org/2024.acl-long.123.pdf
        if host == "aclanthology.org" || host.hasSuffix(".aclanthology.org") {
            let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !trimmed.isEmpty,
               !trimmed.contains("/"),
               !trimmed.hasSuffix(".pdf"),
               trimmed.range(of: #"^\d{4}\.[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil {
                return URL(string: "https://aclanthology.org/\(trimmed).pdf")
            }
        }

        return nil
    }

    static func inferredPDFURL(from urlString: String) -> URL? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return inferredPDFURL(from: url)
    }

    private static func upgradedHTTPS(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return url
        }
        let host = (url.host ?? "").lowercased()
        if host == "arxiv.org" || host.hasSuffix(".arxiv.org") || host == "openreview.net" {
            components.scheme = "https"
            return components.url ?? url
        }
        return url
    }
}

// MARK: - PDF Downloader for RSS WebView

enum RSSPDFDownloadError: LocalizedError {
    case invalidHTTPStatus(Int)
    case notAPDFDocument

    var errorDescription: String? {
        switch self {
        case .invalidHTTPStatus(let code):
            return L10n.fmt("PDF 下载失败（HTTP %lld）。", code)
        case .notAPDFDocument:
            return L10n.tr("目标链接返回的内容不是有效的 PDF 文件。")
        }
    }
}

@MainActor
enum RSSPDFDownloader {
    /// Downloads a PDF from `url` (carrying any cookies from the active WKWebView) to a temporary `.pdf` file.
    /// Caller is responsible for deleting the temporary file after importing it into `LibraryStore`.
    static func downloadToTemporaryFile(
        from url: URL,
        suggestedTitle: String?,
        cookieStore: WKHTTPCookieStore?
    ) async throws -> URL {
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("application/pdf,application/octet-stream;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        if let cookieStore {
            let cookies = await cookieStore.allCookies()
            let matching = cookies.filter { cookie in
                guard let host = url.host?.lowercased() else { return false }
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return host == domain || host.hasSuffix("." + domain)
            }
            if !matching.isEmpty {
                let headers = HTTPCookie.requestHeaderFields(with: matching)
                for (k, v) in headers {
                    request.setValue(v, forHTTPHeaderField: k)
                }
            }
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RSSPDFDownloadError.invalidHTTPStatus(http.statusCode)
        }

        let mime = response.mimeType?.lowercased() ?? ""
        let hasPDFMagic = data.prefix(5) == Data("%PDF-".utf8)
        let isPDF = hasPDFMagic || mime.contains("pdf")
        guard isPDF, data.count >= 64 else {
            throw RSSPDFDownloadError.notAPDFDocument
        }

        let baseName = sanitizedFileName(
            suggestedTitle: suggestedTitle,
            suggestedFilename: response.suggestedFilename,
            sourceURL: url
        )
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenReaderRSSPDF-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent("\(baseName).pdf", isDirectory: false)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    static func sanitizedFileName(
        suggestedTitle: String?,
        suggestedFilename: String?,
        sourceURL: URL
    ) -> String {
        let candidates: [String?] = [
            suggestedTitle,
            suggestedFilename.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent },
            sourceURL.deletingPathExtension().lastPathComponent
        ]
        for candidate in candidates {
            guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                continue
            }
            let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
            let cleaned = raw
                .components(separatedBy: invalid)
                .joined(separator: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                return String(cleaned.prefix(88))
            }
        }
        return "Document"
    }
}

// MARK: - Observable WebView Controller

@Observable
@MainActor
final class RSSWebViewController {
    var currentURL: URL?
    var pageTitle: String = ""
    var isLoading: Bool = false
    var estimatedProgress: Double = 0
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var loadErrorMessage: String?

    /// Set when the server confirms `application/pdf` MIME type for the current page.
    var confirmedPDFURL: URL?

    /// Invoked whenever a `WKDownload` finishes saving a PDF file locally.
    @ObservationIgnored
    var onDownloadedPDF: ((URL, String?) -> Void)?

    @ObservationIgnored
    weak var webView: WKWebView?

    @ObservationIgnored
    private(set) var lastRequestedURL: URL?

    var activePDFURL: URL? {
        if let confirmedPDFURL {
            return confirmedPDFURL
        }
        if let currentURL {
            return RSSPDFURLResolver.inferredPDFURL(from: currentURL)
        }
        return nil
    }

    var isCurrentPageDirectPDF: Bool {
        if confirmedPDFURL != nil { return true }
        if let currentURL {
            return RSSPDFURLResolver.isLikelyPDFURL(currentURL)
        }
        return false
    }

    var hostDisplay: String {
        let url = currentURL ?? lastRequestedURL
        if let host = url?.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return url?.absoluteString ?? ""
    }

    func load(url: URL, force: Bool = false) {
        if !force, lastRequestedURL == url, currentURL != nil {
            return
        }
        lastRequestedURL = url
        currentURL = url
        confirmedPDFURL = nil
        loadErrorMessage = nil
        webView?.load(URLRequest(url: url))
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reloadOrStop() {
        guard let webView else { return }
        if isLoading {
            webView.stopLoading()
        } else if webView.url != nil {
            loadErrorMessage = nil
            webView.reload()
        } else if let url = lastRequestedURL {
            load(url: url, force: true)
        }
    }

    func cookieStore() -> WKHTTPCookieStore? {
        webView?.configuration.websiteDataStore.httpCookieStore
    }

    /// Extracts readable text from the currently loaded webpage so AI Q&A can analyze the full article.
    func extractReadablePageText(maxCharacters: Int = 28_000) async -> String? {
        guard let webView else { return nil }
        let js = """
        (function() {
            var root = document.querySelector('article') || document.querySelector('main') || document.body;
            if (!root) return '';
            return (root.innerText || '').trim();
        })();
        """
        do {
            let result = try await webView.evaluateJavaScript(js)
            guard let text = result as? String else { return nil }
            let collapsed = text
                .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard collapsed.count >= 80 else { return nil }
            return String(collapsed.prefix(maxCharacters))
        } catch {
            return nil
        }
    }
}

// MARK: - Cross-Platform WKWebView Representable

#if canImport(UIKit)
struct RSSWebViewRepresentable: UIViewRepresentable {
    let url: URL
    let theme: ReaderTheme
    let controller: RSSWebViewController

    func makeCoordinator() -> RSSWebViewCoordinator {
        RSSWebViewCoordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor(theme.pageColor)
        webView.scrollView.backgroundColor = UIColor(theme.pageColor)
        context.coordinator.attach(webView)
        controller.load(url: url, force: true)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.backgroundColor = UIColor(theme.pageColor)
        webView.scrollView.backgroundColor = UIColor(theme.pageColor)
        if controller.lastRequestedURL != url {
            controller.load(url: url, force: true)
        }
    }
}
#elseif canImport(AppKit)
struct RSSWebViewRepresentable: NSViewRepresentable {
    let url: URL
    let theme: ReaderTheme
    let controller: RSSWebViewController

    func makeCoordinator() -> RSSWebViewCoordinator {
        RSSWebViewCoordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.attach(webView)
        controller.load(url: url, force: true)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if controller.lastRequestedURL != url {
            controller.load(url: url, force: true)
        }
    }
}
#endif

// MARK: - WKWebView Coordinator (Navigation + Download Interception)

@MainActor
final class RSSWebViewCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let controller: RSSWebViewController
    private var observations: [NSKeyValueObservation] = []
    private var downloadDestinations: [ObjectIdentifier: (url: URL, suggestedTitle: String?)] = [:]

    init(controller: RSSWebViewController) {
        self.controller = controller
    }

    deinit {
        observations.forEach { $0.invalidate() }
    }

    func attach(_ webView: WKWebView) {
        controller.webView = webView
        observations.forEach { $0.invalidate() }
        observations = [
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    self?.controller.isLoading = view.isLoading
                }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    self?.controller.estimatedProgress = view.estimatedProgress
                }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    self?.controller.canGoBack = view.canGoBack
                }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    self?.controller.canGoForward = view.canGoForward
                }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if let newURL = view.url {
                        self.controller.currentURL = newURL
                    }
                }
            },
            webView.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
                Task { @MainActor in
                    if let title = view.title, !title.isEmpty {
                        self?.controller.pageTitle = title
                    }
                }
            }
        ]
    }

    // MARK: WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        // Load target="_blank" links in the same in-app WebView instead of dropping them.
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(navigationAction.request)
            controller.currentURL = url
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let response = navigationResponse.response
        let mime = response.mimeType?.lowercased() ?? ""
        let filename = response.suggestedFilename?.lowercased() ?? ""
        let contentDisposition = ((response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition") ?? "")
            .lowercased()

        let isPDF = mime == "application/pdf"
            || mime == "application/x-pdf"
            || filename.hasSuffix(".pdf")

        if isPDF {
            controller.confirmedPDFURL = response.url
            if contentDisposition.contains("attachment") || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
            return
        }

        if navigationResponse.isForMainFrame {
            controller.confirmedPDFURL = nil
        }

        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        controller.loadErrorMessage = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        // Ignore expected cancellations (user clicked another link, Frame load interrupted by download)
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        controller.loadErrorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        controller.loadErrorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    // MARK: WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: WKDownloadDelegate

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let mime = response.mimeType?.lowercased() ?? ""
        let lowerName = suggestedFilename.lowercased()
        let isPDF = mime.contains("pdf") || lowerName.hasSuffix(".pdf")
        guard isPDF else {
            return nil
        }

        let baseName = RSSPDFDownloader.sanitizedFileName(
            suggestedTitle: nil,
            suggestedFilename: suggestedFilename,
            sourceURL: response.url ?? URL(string: "https://example.com/document.pdf")!
        )
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenReaderRSSWebDownload-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent("\(baseName).pdf", isDirectory: false)
        downloadDestinations[ObjectIdentifier(download)] = (destination, baseName)
        return destination
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let info = downloadDestinations.removeValue(forKey: key) else { return }
        controller.onDownloadedPDF?(info.url, info.suggestedTitle)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        if let info = downloadDestinations.removeValue(forKey: key) {
            try? FileManager.default.removeItem(at: info.url.deletingLastPathComponent())
        }
        controller.loadErrorMessage = error.localizedDescription
    }
}
