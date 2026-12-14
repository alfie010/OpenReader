import SwiftUI
import Observation
import WebKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Smart PDF & TXT URL Detection & Web Search Resolution

nonisolated enum WebImportableDocumentKind: Equatable, Sendable {
    case pdf
    case txt

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .txt: "txt"
        }
    }

    var badgeTitle: String {
        switch self {
        case .pdf: "PDF"
        case .txt: "TXT"
        }
    }

    var systemImage: String {
        switch self {
        case .pdf: "doc.richtext"
        case .txt: "doc.plaintext"
        }
    }
}

nonisolated enum WebSearchURLResolver {
    static func isDirectURLInput(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: trimmed)?.host != nil
        }
        if lower.hasPrefix("localhost:") || lower == "localhost" {
            return true
        }
        // Domain-like pattern (e.g. arxiv.org/abs/2501.12345, gutenberg.org/files/1/1-0.txt)
        let pattern = #"^([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(:\d+)?(/.*)?$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    static func resolvedURL(for raw: String) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDirectURLInput(trimmed) {
            let lower = trimmed.lowercased()
            let withScheme = (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
                ? trimmed
                : "https://\(trimmed)"
            if let url = URL(string: withScheme) {
                return url
            }
        }
        var components = URLComponents(string: "https://www.bing.com/search")!
        components.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        return components.url ?? URL(string: "https://www.bing.com")!
    }
}

nonisolated enum RSSPDFURLResolver {
    static func isLikelyTXTURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "txt" { return true }
        let path = url.path.lowercased()
        if path.hasSuffix(".txt") || path.hasSuffix(".txt.utf-8") || path.hasSuffix(".txt.utf8") {
            return true
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems {
            for item in items {
                let name = item.name.lowercased()
                let value = (item.value ?? "").lowercased()
                if (name == "format" || name == "type" || name == "download") && value == "txt" {
                    return true
                }
                if value.hasSuffix(".txt") {
                    return true
                }
            }
        }
        return false
    }

    static func inferredImportableDocument(from rawURL: URL) -> (url: URL, kind: WebImportableDocumentKind)? {
        if let pdf = inferredPDFURL(from: rawURL) {
            return (pdf, .pdf)
        }
        if isLikelyTXTURL(rawURL) {
            return (rawURL, .txt)
        }
        return nil
    }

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
    case notATXTDocument

    var errorDescription: String? {
        switch self {
        case .invalidHTTPStatus(let code):
            return L10n.fmt("文件下载失败（HTTP %lld）。", code)
        case .notAPDFDocument:
            return L10n.tr("目标链接返回的内容不是有效的 PDF 文件。")
        case .notATXTDocument:
            return L10n.tr("目标链接返回的内容不是有效的 TXT 文本文件。")
        }
    }
}

@MainActor
enum RSSPDFDownloader {
    static func downloadDocumentToTemporaryFile(
        from url: URL,
        kind: WebImportableDocumentKind,
        suggestedTitle: String?,
        cookieStore: WKHTTPCookieStore?
    ) async throws -> URL {
        switch kind {
        case .pdf:
            return try await downloadToTemporaryFile(from: url, suggestedTitle: suggestedTitle, cookieStore: cookieStore)
        case .txt:
            return try await downloadTXTToTemporaryFile(from: url, suggestedTitle: suggestedTitle, cookieStore: cookieStore)
        }
    }

    /// Downloads a TXT document from `url` (carrying active WebView cookies) to a temporary `.txt` file.
    static func downloadTXTToTemporaryFile(
        from url: URL,
        suggestedTitle: String?,
        cookieStore: WKHTTPCookieStore?
    ) async throws -> URL {
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/plain,application/octet-stream;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        await attachCookies(from: cookieStore, for: url, to: &request)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RSSPDFDownloadError.invalidHTTPStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw RSSPDFDownloadError.notATXTDocument
        }

        let mime = response.mimeType?.lowercased() ?? ""
        if mime.contains("html") && !url.path.lowercased().hasSuffix(".txt") {
            throw RSSPDFDownloadError.notATXTDocument
        }
        let prefixStr = String(data: data.prefix(256), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        if !mime.contains("text/plain") && (prefixStr.hasPrefix("<!doctype html") || prefixStr.hasPrefix("<html")) {
            throw RSSPDFDownloadError.notATXTDocument
        }

        let baseName = sanitizedFileName(
            suggestedTitle: suggestedTitle,
            suggestedFilename: response.suggestedFilename,
            sourceURL: url
        )
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenReaderWebTXT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent("\(baseName).txt", isDirectory: false)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private static func attachCookies(
        from cookieStore: WKHTTPCookieStore?,
        for url: URL,
        to request: inout URLRequest
    ) async {
        guard let cookieStore else { return }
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
    /// Set when the server confirms `text/plain` or `.txt` attachment for the current page.
    var confirmedTXTURL: URL?

    /// Invoked whenever a `WKDownload` finishes saving a PDF file locally.
    @ObservationIgnored
    var onDownloadedPDF: ((URL, String?) -> Void)?

    /// Invoked whenever a `WKDownload` finishes saving either a PDF or TXT file locally.
    @ObservationIgnored
    var onDownloadedDocument: ((URL, WebImportableDocumentKind, String?) -> Void)?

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

    var activeTXTURL: URL? {
        if let confirmedTXTURL {
            return confirmedTXTURL
        }
        if let currentURL, RSSPDFURLResolver.isLikelyTXTURL(currentURL) {
            return currentURL
        }
        return nil
    }

    var activeImportableDocument: (url: URL, kind: WebImportableDocumentKind)? {
        if let pdf = activePDFURL {
            return (pdf, .pdf)
        }
        if let txt = activeTXTURL {
            return (txt, .txt)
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
        confirmedTXTURL = nil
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
    private var downloadDestinations: [ObjectIdentifier: (url: URL, kind: WebImportableDocumentKind, suggestedTitle: String?)] = [:]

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
        let isTXT = mime == "text/plain"
            || filename.hasSuffix(".txt")
            || (response.url.map { RSSPDFURLResolver.isLikelyTXTURL($0) } ?? false)

        if isPDF {
            controller.confirmedPDFURL = response.url
            controller.confirmedTXTURL = nil
            if contentDisposition.contains("attachment") || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
            return
        }

        if isTXT {
            controller.confirmedTXTURL = response.url
            controller.confirmedPDFURL = nil
            if contentDisposition.contains("attachment") || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
            return
        }

        if navigationResponse.isForMainFrame {
            controller.confirmedPDFURL = nil
            controller.confirmedTXTURL = nil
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
        let urlPath = response.url?.path.lowercased() ?? ""

        let kind: WebImportableDocumentKind?
        if mime.contains("pdf") || lowerName.hasSuffix(".pdf") || urlPath.hasSuffix(".pdf") {
            kind = .pdf
        } else if mime == "text/plain" || lowerName.hasSuffix(".txt") || urlPath.hasSuffix(".txt") {
            kind = .txt
        } else {
            kind = nil
        }
        guard let kind else {
            return nil
        }

        let baseName = RSSPDFDownloader.sanitizedFileName(
            suggestedTitle: nil,
            suggestedFilename: suggestedFilename,
            sourceURL: response.url ?? URL(string: "https://example.com/document.\(kind.fileExtension)")!
        )
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenReaderWebDownload-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent("\(baseName).\(kind.fileExtension)", isDirectory: false)
        downloadDestinations[ObjectIdentifier(download)] = (destination, kind, baseName)
        return destination
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let info = downloadDestinations.removeValue(forKey: key) else { return }
        if let onDownloadedDocument = controller.onDownloadedDocument {
            onDownloadedDocument(info.url, info.kind, info.suggestedTitle)
        } else if info.kind == .pdf {
            controller.onDownloadedPDF?(info.url, info.suggestedTitle)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        if let info = downloadDestinations.removeValue(forKey: key) {
            try? FileManager.default.removeItem(at: info.url.deletingLastPathComponent())
        }
        controller.loadErrorMessage = error.localizedDescription
    }
}

// MARK: - In-App Web Search & Browser View (Auto-Detects PDF & TXT for Library Import)

struct LibraryWebBrowserView: View {
    let initialQuery: String
    let theme: ReaderTheme
    let onOpenImportedBook: (ReaderBook) -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var webController = RSSWebViewController()
    @State private var addressText: String = ""
    @State private var initialURL: URL
    @State private var isImportingDocument = false
    @State private var importedBooksByURL: [String: ReaderBook] = [:]
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?
    @FocusState private var isAddressFocused: Bool

    init(
        initialQuery: String,
        theme: ReaderTheme,
        onOpenImportedBook: @escaping (ReaderBook) -> Void
    ) {
        self.initialQuery = initialQuery
        self.theme = theme
        self.onOpenImportedBook = onOpenImportedBook
        let resolved = WebSearchURLResolver.resolvedURL(for: initialQuery)
        _initialURL = State(initialValue: resolved)
        _addressText = State(initialValue: WebSearchURLResolver.isDirectURLInput(initialQuery) ? resolved.absoluteString : initialQuery)
    }

    private var activeDocument: (url: URL, kind: WebImportableDocumentKind)? {
        webController.activeImportableDocument
    }

    private var importedBookForCurrentDocument: ReaderBook? {
        guard let doc = activeDocument else { return nil }
        return importedBooksByURL[doc.url.absoluteString]
    }

    var body: some View {
        DuoAdaptiveShell(
            background: { theme.pageColor },
            content: { duo in
                let isCompactHeight = duo.fullSize.height > 0 && duo.fullSize.height < 520
                VStack(spacing: 0) {
                    browserTopBar(duo: duo, isCompactHeight: isCompactHeight)

                    if webController.isLoading && webController.estimatedProgress > 0.01 && webController.estimatedProgress < 0.99 {
                        GeometryReader { barProxy in
                            Rectangle()
                                .fill(theme.accentColor)
                                .frame(width: barProxy.size.width * max(0.05, webController.estimatedProgress), height: 2)
                        }
                        .frame(height: 2)
                    }

                    Divider()
                        .overlay(theme.inkColor.opacity(0.08))

                    if let doc = activeDocument {
                        importBanner(url: doc.url, kind: doc.kind)
                        Divider()
                            .overlay(theme.inkColor.opacity(0.08))
                    }

                    ZStack {
                        RSSWebViewRepresentable(
                            url: initialURL,
                            theme: theme,
                            controller: webController
                        )

                        if let error = webController.loadErrorMessage, !error.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 26, weight: .light))
                                    .foregroundStyle(theme.secondaryInkColor)
                                Text("网页加载失败")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(theme.inkColor)
                                Text(error)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.secondaryInkColor)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 320)
                                Button("重新加载") {
                                    webController.reloadOrStop()
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .padding(24)
                            .background(theme.pageColor.opacity(0.96), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                        }

                        if let toastMessage {
                            VStack {
                                Text(toastMessage)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.inkColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .liquidGlassCapsule(tint: theme.pageColor.opacity(0.75))
                                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                                    .padding(.top, 12)
                                Spacer()
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .allowsHitTesting(false)
                        }
                    }
                }
            },
            rightRail: { _ in
                duoBrowserRightRail
            }
        )
        .background(theme.pageColor.ignoresSafeArea())
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .readerHiddenNavigationBar()
        #if os(macOS)
        .navigationBarBackButtonHidden(true)
        .macWindowToolbarTheme(backgroundColor: theme.pageColor, colorScheme: theme.preferredColorScheme)
        #endif
        .onAppear {
            webController.onDownloadedDocument = { tempURL, kind, suggestedTitle in
                importDownloadedFile(
                    at: tempURL,
                    kind: kind,
                    suggestedTitle: suggestedTitle,
                    sourceKey: webController.currentURL?.absoluteString
                )
            }
        }
        .onChange(of: webController.currentURL) { _, newURL in
            if !isAddressFocused, let newURL {
                addressText = newURL.absoluteString
            }
        }
    }

    private func browserTopBar(duo: DuoLayoutContext, isCompactHeight: Bool = false) -> some View {
        let isDuoRailActive = duo.isActive
        let isTopBarBesideStatus = duo.isTopBarBesideStatus
        return HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                if isTopBarBesideStatus {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: 32, height: 32)
                        .background(theme.inkColor.opacity(0.06), in: Circle())
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("书库")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(theme.inkColor.opacity(0.06), in: Capsule())
                }
            }
            .buttonStyle(.plain)

            if !isDuoRailActive {
            HStack(spacing: 2) {
                Button {
                    webController.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(webController.canGoBack ? 0.85 : 0.25))
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!webController.canGoBack)

                Button {
                    webController.goForward()
                } label: {
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(webController.canGoForward ? 0.85 : 0.25))
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!webController.canGoForward)

                Button {
                    webController.reloadOrStop()
                } label: {
                    Image(systemName: webController.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(0.8))
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.plain)
            }
            }

            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInkColor)

                TextField("输入网址或搜索关键词…", text: $addressText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.inkColor)
                    .focused($isAddressFocused)
                    #if canImport(UIKit)
                    .submitLabel(.go)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        navigateToAddressBar()
                    }

                if !addressText.isEmpty && isAddressFocused {
                    Button {
                        addressText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(theme.inkColor.opacity(0.06), in: Capsule())

            if !isDuoRailActive, let currentURL = webController.currentURL {
                Button {
                    openURL(currentURL)
                } label: {
                    Image(systemName: "safari")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.82))
                        .frame(width: 32, height: 32)
                        .background(theme.inkColor.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("在外部浏览器中打开")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, isTopBarBesideStatus ? duo.topBarTrailingClearance : 12)
        .padding(.top, isTopBarBesideStatus ? duo.topBarTopPadding(barHeight: 32, fallback: 8) : (isCompactHeight ? 5 : 8))
        .padding(.bottom, isCompactHeight ? 5 : 8)
        .background(theme.pageColor)
    }

    private var duoBrowserRightRail: some View {
        DuoRightActionRail(tint: theme.pageColor.opacity(0.24)) {
            if let doc = activeDocument {
                if let imported = importedBookForCurrentDocument {
                    DuoRailButton(
                        systemName: "book.open.fill",
                        label: "立即阅读",
                        foreground: .white,
                        filledAccent: theme.accentColor,
                        iconSize: 14.5
                    ) {
                        onOpenImportedBook(imported)
                    }
                } else {
                    DuoRailButton(
                        systemName: "arrow.down.circle.fill",
                        label: L10n.fmt("导入 %@", doc.kind.badgeTitle),
                        foreground: .white,
                        filledAccent: theme.accentColor,
                        iconSize: 16,
                        isDisabled: isImportingDocument
                    ) {
                        downloadAndImport(url: doc.url, kind: doc.kind)
                    }
                }

                DuoRailDivider(color: theme.inkColor)
            }

            DuoRailButton(
                systemName: "chevron.backward",
                label: "后退",
                foreground: theme.inkColor,
                iconSize: 14.5,
                isDisabled: !webController.canGoBack
            ) {
                webController.goBack()
            }

            DuoRailButton(
                systemName: "chevron.forward",
                label: "前进",
                foreground: theme.inkColor,
                iconSize: 14.5,
                isDisabled: !webController.canGoForward
            ) {
                webController.goForward()
            }

            DuoRailButton(
                systemName: webController.isLoading ? "xmark" : "arrow.clockwise",
                label: webController.isLoading ? "停止加载" : "刷新网页",
                foreground: theme.inkColor,
                iconSize: 14
            ) {
                webController.reloadOrStop()
            }

            if let currentURL = webController.currentURL {
                DuoRailDivider(color: theme.inkColor)

                DuoRailButton(
                    systemName: "safari",
                    label: "在外部浏览器中打开",
                    foreground: theme.inkColor,
                    iconSize: 15.5
                ) {
                    openURL(currentURL)
                }
            }
        }
    }

    private func importBanner(url: URL, kind: WebImportableDocumentKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: kind.systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accentColor)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(L10n.fmt("检测到可导入的 %@ 文档", kind.badgeTitle))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Text(url.lastPathComponent.isEmpty ? url.absoluteString : url.lastPathComponent)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let imported = importedBookForCurrentDocument {
                Button {
                    onOpenImportedBook(imported)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "book.open")
                            .font(.system(size: 11, weight: .semibold))
                        Text("立即阅读")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    downloadAndImport(url: url, kind: kind)
                } label: {
                    HStack(spacing: 5) {
                        if isImportingDocument {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(isImportingDocument ? L10n.tr("导入中…") : L10n.fmt("导入 %@ 到书库", kind.badgeTitle))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isImportingDocument)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.accentColor.opacity(0.09))
    }

    private func navigateToAddressBar() {
        let trimmed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let target = WebSearchURLResolver.resolvedURL(for: trimmed)
        isAddressFocused = false
        webController.load(url: target, force: true)
    }

    private func downloadAndImport(url: URL, kind: WebImportableDocumentKind) {
        guard !isImportingDocument else { return }
        isImportingDocument = true
        showToast(L10n.fmt("正在下载 %@…", kind.badgeTitle))

        let fallbackTitle = webController.pageTitle.isEmpty ? nil : webController.pageTitle
        Task {
            defer { isImportingDocument = false }
            do {
                let tempURL = try await RSSPDFDownloader.downloadDocumentToTemporaryFile(
                    from: url,
                    kind: kind,
                    suggestedTitle: fallbackTitle,
                    cookieStore: webController.cookieStore()
                )
                defer {
                    try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
                }
                let imported = try await library.importFile(from: tempURL)
                importedBooksByURL[url.absoluteString] = imported
                showToast(L10n.fmt("已导入「%@」到书库", imported.title))
            } catch {
                showToast(L10n.fmt("导入失败：%@", error.localizedDescription))
            }
        }
    }

    private func importDownloadedFile(
        at tempURL: URL,
        kind: WebImportableDocumentKind,
        suggestedTitle: String?,
        sourceKey: String?
    ) {
        guard !isImportingDocument else {
            try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
            return
        }
        isImportingDocument = true
        showToast(L10n.fmt("正在导入 %@…", kind.badgeTitle))
        Task {
            defer {
                isImportingDocument = false
                try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
            }
            do {
                let imported = try await library.importFile(from: tempURL)
                if let sourceKey, !sourceKey.isEmpty {
                    importedBooksByURL[sourceKey] = imported
                }
                showToast(L10n.fmt("已导入「%@」到书库", imported.title))
            } catch {
                showToast(L10n.fmt("导入失败：%@", error.localizedDescription))
            }
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }
}
