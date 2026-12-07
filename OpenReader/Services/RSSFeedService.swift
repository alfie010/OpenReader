import Foundation

nonisolated enum RSSFeedServiceError: LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(Int)
    case invalidFeedFormat
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return L10n.fmt("订阅地址无效：%@", url)
        case .httpError(let code):
            return L10n.fmt("无法拉取订阅源（HTTP %lld）", code)
        case .invalidFeedFormat:
            return L10n.tr("未能识别有效的 RSS / Atom / JSON Feed 格式，请检查链接是否正确。")
        case .networkError(let msg):
            return L10n.fmt("网络请求失败：%@", msg)
        }
    }
}

nonisolated struct ParsedRSSFeed: Sendable {
    let resolvedFeedURL: String
    let title: String
    let siteURL: String?
    let summary: String
    let articles: [RSSArticle]
}

nonisolated struct OPMLSubscriptionEntry: Sendable, Hashable {
    let title: String
    let feedURL: String
    let siteURL: String?
}

/// Zero-dependency RSS 2.0 / Atom 1.0 / RDF / JSON Feed fetcher, HTML auto-discovery,
/// HTML-to-Markdown cleaner, and OPML parser.
nonisolated enum RSSFeedService {
    private static let userAgent = "OpenReader/1.0 (RSS Reader; +https://github.com/alfie010/OpenReader)"

    static func fetchFeed(from rawURL: String, allowAutoDiscovery: Bool = true) async throws -> ParsedRSSFeed {
        let normalized = RSSFeed.normalizeFeedURL(rawURL)
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            throw RSSFeedServiceError.invalidURL(rawURL)
        }

        let (data, finalURL) = try await downloadData(from: url)

        if let parsed = parseFeedData(data, resolvedURL: finalURL.absoluteString) {
            return parsed
        }

        // Auto-discover `<link rel="alternate" type="application/rss+xml|atom+xml">` if user pasted a homepage URL
        if allowAutoDiscovery,
           let html = decodeText(data),
           let discovered = discoverFeedURL(inHTML: html, baseURL: finalURL) {
            let (feedData, resolvedFeedURL) = try await downloadData(from: discovered)
            if let parsed = parseFeedData(feedData, resolvedURL: resolvedFeedURL.absoluteString) {
                return parsed
            }
        }

        throw RSSFeedServiceError.invalidFeedFormat
    }

    static func parseOPML(data: Data) -> [OPMLSubscriptionEntry] {
        let delegate = OPMLXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    // MARK: - Networking

    private static func downloadData(from url: URL) async throws -> (Data, URL) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration: config)

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(
            "application/rss+xml, application/atom+xml, application/feed+json, application/xml, text/xml;q=0.9, text/html;q=0.5, */*;q=0.1",
            forHTTPHeaderField: "Accept"
        )

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw RSSFeedServiceError.networkError(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RSSFeedServiceError.httpError(http.statusCode)
        }
        return (data, response.url ?? url)
    }

    // MARK: - Feed Parsing (JSON Feed + XML RSS/Atom/RDF)

    static func parseFeedData(_ data: Data, resolvedURL: String) -> ParsedRSSFeed? {
        guard !data.isEmpty else { return nil }

        // 1. JSON Feed 1.0 / 1.1
        if let firstNonSpace = data.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D }),
           firstNonSpace == UInt8(ascii: "{") {
            if let jsonFeed = parseJSONFeed(data: data, resolvedURL: resolvedURL) {
                return jsonFeed
            }
        }

        // 2. RSS 2.0 / Atom 1.0 / RDF XML
        let delegate = RSSXMLParserDelegate(resolvedURL: resolvedURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        if let feed = delegate.buildFeed(), (ok || !feed.articles.isEmpty || !feed.title.isEmpty) {
            return feed
        }
        return nil
    }

    private static func parseJSONFeed(data: Data, resolvedURL: String) -> ParsedRSSFeed? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = obj["title"] as? String,
              let items = obj["items"] as? [[String: Any]]
        else {
            return nil
        }

        let siteURL = obj["home_page_url"] as? String
        let summary = (obj["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var articles: [RSSArticle] = []

        for item in items.prefix(80) {
            let itemTitle = cleanSingleLine((item["title"] as? String) ?? "无标题")
            let link = (item["url"] as? String) ?? (item["external_url"] as? String) ?? ""
            let guid = item["id"] as? String
            let html = item["content_html"] as? String
            let text = item["content_text"] as? String
            let rawSummary = item["summary"] as? String

            let markdown: String
            if let html, !html.isEmpty {
                markdown = RSSHTMLToMarkdown.convert(html, baseURLString: link.isEmpty ? siteURL : link)
            } else if let text, !text.isEmpty {
                markdown = text.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if let rawSummary, !rawSummary.isEmpty {
                markdown = RSSHTMLToMarkdown.convert(rawSummary, baseURLString: link.isEmpty ? siteURL : link)
            } else {
                markdown = ""
            }

            let excerptSource = rawSummary ?? text ?? html ?? ""
            let plainExcerpt = makeExcerpt(from: excerptSource)
            let pubDate = parseDate(item["date_published"] as? String)
                ?? parseDate(item["date_modified"] as? String)

            var authorName = ""
            if let authors = item["authors"] as? [[String: Any]],
               let firstName = authors.first?["name"] as? String {
                authorName = firstName
            } else if let authorObj = item["author"] as? [String: Any],
                      let name = authorObj["name"] as? String {
                authorName = name
            }

            let imageURL = (item["image"] as? String) ?? (item["banner_image"] as? String)
            let id = RSSArticle.deterministicID(guid: guid, link: link, title: itemTitle)
            articles.append(
                RSSArticle(
                    id: id,
                    title: itemTitle,
                    link: link,
                    author: cleanSingleLine(authorName),
                    publishedAt: pubDate,
                    summary: plainExcerpt,
                    contentMarkdown: markdown,
                    imageURL: imageURL
                )
            )
        }

        return ParsedRSSFeed(
            resolvedFeedURL: resolvedURL,
            title: cleanSingleLine(title),
            siteURL: siteURL,
            summary: summary,
            articles: articles
        )
    }

    // MARK: - HTML Auto-Discovery

    private static func decodeText(_ data: Data) -> String? {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func discoverFeedURL(inHTML html: String, baseURL: URL) -> URL? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<link\b[^>]*>"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let tag = ns.substring(with: match.range)
            let lower = tag.lowercased()
            guard lower.contains("alternate"),
                  lower.contains("application/rss+xml")
                    || lower.contains("application/atom+xml")
                    || lower.contains("application/feed+json")
            else {
                continue
            }
            if let href = extractAttribute("href", from: tag),
               let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL {
                return resolved
            }
        }
        return nil
    }

    private static func extractAttribute(_ name: String, from tag: String) -> String? {
        let pattern = #"\b\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for group in 1...3 {
            let r = match.range(at: group)
            if r.location != NSNotFound {
                return RSSHTMLToMarkdown.decodeEntities(ns.substring(with: r))
            }
        }
        return nil
    }

    // MARK: - Date & Text Helpers

    fileprivate static func cleanSingleLine(_ raw: String) -> String {
        let decoded = RSSHTMLToMarkdown.decodeEntities(raw)
        let stripped = decoded.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return stripped
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    fileprivate static func makeExcerpt(from raw: String, maxLength: Int = 180) -> String {
        let cleaned = cleanSingleLine(raw)
        guard cleaned.count > maxLength else { return cleaned }
        return String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    fileprivate static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // ISO 8601 (with or without fractional seconds)
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: trimmed) { return d }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        // RFC 822 / RFC 1123 & common RSS date variants
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, d MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm Z",
            "dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for fmt in formats {
            formatter.dateFormat = fmt
            if let d = formatter.date(from: trimmed) {
                return d
            }
        }
        return nil
    }
}

// MARK: - XMLParser Delegate (RSS 2.0 / Atom 1.0 / RDF)

nonisolated private final class RSSXMLParserDelegate: NSObject, XMLParserDelegate {
    private let resolvedURL: String

    private var isAtom = false
    private var isValidRoot = false
    private var inItem = false
    private var inAuthor = false

    private var feedTitle = ""
    private var feedSubtitle = ""
    private var feedSiteURL: String?

    private var itemTitle = ""
    private var itemLink = ""
    private var itemGUID = ""
    private var itemAuthor = ""
    private var itemDate = ""
    private var itemSummary = ""
    private var itemContent = ""
    private var itemImageURL: String?

    private var currentElement = ""
    private var textBuffer = ""

    private var articles: [RSSArticle] = []

    init(resolvedURL: String) {
        self.resolvedURL = resolvedURL
    }

    func buildFeed() -> ParsedRSSFeed? {
        guard isValidRoot else { return nil }
        let resolvedTitle: String = {
            let cleaned = RSSFeedService.cleanSingleLine(feedTitle)
            if !cleaned.isEmpty { return cleaned }
            if let host = URL(string: resolvedURL)?.host { return host }
            return "未命名订阅"
        }()

        let sorted = articles.sorted { $0.sortDate > $1.sortDate }
        return ParsedRSSFeed(
            resolvedFeedURL: resolvedURL,
            title: resolvedTitle,
            siteURL: feedSiteURL,
            summary: RSSFeedService.cleanSingleLine(feedSubtitle),
            articles: Array(sorted.prefix(80))
        )
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        currentElement = name
        textBuffer = ""

        switch name {
        case "rss", "rdf:rdf", "rdf":
            isValidRoot = true
            isAtom = false
        case "feed":
            isValidRoot = true
            isAtom = true
        case "item", "entry":
            inItem = true
            inAuthor = false
            itemTitle = ""
            itemLink = ""
            itemGUID = ""
            itemAuthor = ""
            itemDate = ""
            itemSummary = ""
            itemContent = ""
            itemImageURL = nil
        case "author":
            inAuthor = true
        case "link":
            if let href = attributeDict["href"], !href.isEmpty {
                let rel = (attributeDict["rel"] ?? "alternate").lowercased()
                if inItem {
                    if rel == "alternate" || itemLink.isEmpty {
                        itemLink = href
                    } else if rel == "enclosure",
                              (attributeDict["type"] ?? "").lowercased().hasPrefix("image/"),
                              itemImageURL == nil {
                        itemImageURL = href
                    }
                } else {
                    if rel == "alternate" || (feedSiteURL == nil && rel != "self") {
                        feedSiteURL = href
                    }
                }
            }
        case "enclosure", "media:content", "media:thumbnail":
            if inItem, itemImageURL == nil, let url = attributeDict["url"], !url.isEmpty {
                let type = (attributeDict["type"] ?? "").lowercased()
                let medium = (attributeDict["medium"] ?? "").lowercased()
                if name == "media:thumbnail" || type.hasPrefix("image/") || medium == "image" || url.lowercased().hasSuffix(".jpg") || url.lowercased().hasSuffix(".png") || url.lowercased().hasSuffix(".webp") {
                    itemImageURL = url
                }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            textBuffer += str
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = elementName.lowercased()
        let raw = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if inItem {
            switch name {
            case "title":
                if itemTitle.isEmpty { itemTitle = raw }
            case "link":
                if !raw.isEmpty && itemLink.isEmpty { itemLink = raw }
            case "guid", "id":
                if itemGUID.isEmpty { itemGUID = raw }
            case "dc:creator":
                if !raw.isEmpty { itemAuthor = raw }
            case "author":
                if !raw.isEmpty && itemAuthor.isEmpty { itemAuthor = raw }
                inAuthor = false
            case "name":
                if inAuthor && !raw.isEmpty { itemAuthor = raw }
            case "pubdate", "published", "updated", "dc:date":
                if itemDate.isEmpty || name == "published" || name == "pubdate" {
                    itemDate = raw
                }
            case "description", "summary":
                if itemSummary.isEmpty { itemSummary = raw }
            case "content:encoded", "content":
                if !raw.isEmpty { itemContent = raw }
            case "item", "entry":
                finalizeItem()
                inItem = false
                inAuthor = false
            default:
                break
            }
        } else {
            switch name {
            case "title":
                if feedTitle.isEmpty && !raw.isEmpty { feedTitle = raw }
            case "description", "subtitle", "tagline":
                if feedSubtitle.isEmpty && !raw.isEmpty { feedSubtitle = raw }
            case "link":
                if !raw.isEmpty && feedSiteURL == nil { feedSiteURL = raw }
            case "author":
                inAuthor = false
            default:
                break
            }
        }

        textBuffer = ""
        currentElement = ""
    }

    private func finalizeItem() {
        let cleanTitle = RSSFeedService.cleanSingleLine(itemTitle)
        let resolvedTitle = cleanTitle.isEmpty ? "无标题文章" : cleanTitle
        let link = itemLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = link.isEmpty ? feedSiteURL : link

        let primaryHTML = !itemContent.isEmpty ? itemContent : itemSummary
        let markdown = RSSHTMLToMarkdown.convert(primaryHTML, baseURLString: base)
        let excerpt = RSSFeedService.makeExcerpt(from: !itemSummary.isEmpty ? itemSummary : primaryHTML)
        let extractedImg = itemImageURL ?? RSSHTMLToMarkdown.extractFirstImageURL(from: primaryHTML, baseURLString: base)
        let id = RSSArticle.deterministicID(guid: itemGUID, link: link, title: resolvedTitle)

        articles.append(
            RSSArticle(
                id: id,
                title: resolvedTitle,
                link: link,
                author: RSSFeedService.cleanSingleLine(itemAuthor),
                publishedAt: RSSFeedService.parseDate(itemDate),
                summary: excerpt,
                contentMarkdown: markdown,
                imageURL: extractedImg
            )
        )
    }
}

// MARK: - OPML XML Parser

nonisolated private final class OPMLXMLParserDelegate: NSObject, XMLParserDelegate {
    var entries: [OPMLSubscriptionEntry] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName.lowercased() == "outline" else { return }
        let xmlURL = attributeDict["xmlUrl"] ?? attributeDict["xmlurl"] ?? attributeDict["url"] ?? ""
        let trimmedURL = xmlURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let title = (attributeDict["title"] ?? attributeDict["text"] ?? trimmedURL)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let siteURL = attributeDict["htmlUrl"] ?? attributeDict["htmlurl"]
        entries.append(
            OPMLSubscriptionEntry(
                title: title.isEmpty ? trimmedURL : title,
                feedURL: RSSFeed.normalizeFeedURL(trimmedURL),
                siteURL: siteURL
            )
        )
    }
}

// MARK: - Lightweight HTML → Markdown Converter

nonisolated enum RSSHTMLToMarkdown {
    static func convert(_ html: String, baseURLString: String? = nil) -> String {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        // If content doesn't look like HTML, decode entities and return directly
        if !trimmed.contains("<") || !trimmed.contains(">") {
            return decodeEntities(trimmed)
        }

        var text = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Remove scripts, styles, comments
        text = replace(text, pattern: #"(?is)<!--.*?-->"#, with: "")
        text = replace(text, pattern: #"(?is)<(script|style|noscript|svg)[^>]*>.*?</\1>"#, with: "")

        // Fenced code blocks (<pre><code>...</code></pre> or <pre>...</pre>)
        text = replaceWithClosure(text, pattern: #"(?is)<pre[^>]*>\s*(?:<code[^>]*>)?(.*?)(?:</code>)?\s*</pre>"#) { groups in
            let code = decodeEntities(replace(groups[1], pattern: #"<[^>]+>"#, with: ""))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return "\n\n```\n\(code)\n```\n\n"
        }

        // Inline code
        text = replaceWithClosure(text, pattern: #"(?is)<code[^>]*>(.*?)</code>"#) { groups in
            let code = decodeEntities(replace(groups[1], pattern: #"<[^>]+>"#, with: ""))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else { return "" }
            return "`\(code)`"
        }

        // Headings h1-h4
        for level in 1...4 {
            let hashes = String(repeating: "#", count: level)
            text = replaceWithClosure(text, pattern: #"(?is)<h\#(level)[^>]*>(.*?)</h\#(level)>"#) { groups in
                let inner = cleanInline(groups[1])
                return inner.isEmpty ? "" : "\n\n\(hashes) \(inner)\n\n"
            }
        }

        // Blockquotes
        text = replaceWithClosure(text, pattern: #"(?is)<blockquote[^>]*>(.*?)</blockquote>"#) { groups in
            let inner = convert(groups[1], baseURLString: baseURLString)
            let quoted = inner.components(separatedBy: "\n").map { "> \($0)" }.joined(separator: "\n")
            return "\n\n\(quoted)\n\n"
        }

        // Links
        let baseURL = baseURLString.flatMap { URL(string: $0) }
        text = replaceWithClosure(text, pattern: #"(?is)<a\b[^>]*href\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>(.*?)</a>"#) { groups in
            let rawHref = decodeEntities(groups[1].isEmpty ? groups[2] : groups[1])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let label = cleanInline(groups[3])
            guard !label.isEmpty else { return "" }
            guard !rawHref.isEmpty, !rawHref.lowercased().hasPrefix("javascript:") else { return label }
            let resolved = URL(string: rawHref, relativeTo: baseURL)?.absoluteString ?? rawHref
            return "[\(label)](\(resolved))"
        }

        // Strong & emphasis
        text = replaceWithClosure(text, pattern: #"(?is)<(strong|b)\b[^>]*>(.*?)</\1>"#) { groups in
            let inner = cleanInline(groups[2])
            return inner.isEmpty ? "" : "**\(inner)**"
        }
        text = replaceWithClosure(text, pattern: #"(?is)<(em|i)\b[^>]*>(.*?)</\1>"#) { groups in
            let inner = cleanInline(groups[2])
            return inner.isEmpty ? "" : "*\(inner)*"
        }

        // List items, horizontal rules, breaks, paragraphs
        text = replace(text, pattern: #"(?is)<hr\b[^>]*/?>"#, with: "\n\n---\n\n")
        text = replace(text, pattern: #"(?is)<li\b[^>]*>"#, with: "\n- ")
        text = replace(text, pattern: #"(?is)</li>"#, with: "")
        text = replace(text, pattern: #"(?is)<br\s*/?>"#, with: "\n")
        text = replace(text, pattern: #"(?is)</(p|div|section|article|ul|ol|tr|header|footer|figure|figcaption)>"#, with: "\n\n")
        text = replace(text, pattern: #"(?is)<(p|div|section|article|ul|ol|figure)[^>]*>"#, with: "\n\n")

        // Strip remaining HTML tags
        text = replace(text, pattern: #"<[^>]+>"#, with: "")
        text = decodeEntities(text)

        // Normalize blank lines and per-line trailing whitespace
        let cleanedLines = text
            .components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression) }
        var normalized = cleanedLines.joined(separator: "\n")
        normalized = replace(normalized, pattern: #"\n{3,}"#, with: "\n\n")
        return normalized.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractFirstImageURL(from html: String, baseURLString: String?) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?i)<img\b[^>]*src\s*=\s*(?:"([^"]+)"|'([^']+)')"#
        ) else {
            return nil
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        let baseURL = baseURLString.flatMap { URL(string: $0) }
        for match in matches {
            let r1 = match.range(at: 1)
            let r2 = match.range(at: 2)
            let raw = r1.location != NSNotFound ? ns.substring(with: r1) : (r2.location != NSNotFound ? ns.substring(with: r2) : "")
            let decoded = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !decoded.isEmpty,
                  !decoded.lowercased().hasPrefix("data:"),
                  !decoded.lowercased().contains("feedburner"),
                  !decoded.lowercased().contains("1x1")
            else {
                continue
            }
            if let resolved = URL(string: decoded, relativeTo: baseURL)?.absoluteString {
                return resolved
            }
        }
        return nil
    }

    static func decodeEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var s = input
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’"),
            ("&middot;", "·"),
            ("&copy;", "©")
        ]
        for (entity, replacement) in named {
            s = s.replacingOccurrences(of: entity, with: replacement)
        }
        // Numeric decimal & hex entities
        s = replaceWithClosure(s, pattern: #"&#(x[0-9a-fA-F]+|[0-9]+);"#) { groups in
            let code = groups[1]
            let value: UInt32?
            if code.lowercased().hasPrefix("x") {
                value = UInt32(code.dropFirst(), radix: 16)
            } else {
                value = UInt32(code, radix: 10)
            }
            if let value, let scalar = UnicodeScalar(value) {
                return String(scalar)
            }
            return groups[0]
        }
        return s
    }

    private static func cleanInline(_ raw: String) -> String {
        let stripped = replace(raw, pattern: #"<[^>]+>"#, with: "")
        return decodeEntities(stripped)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(_ input: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(location: 0, length: (input as NSString).length)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: template)
    }

    private static func replaceWithClosure(
        _ input: String,
        pattern: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }
        var result = ""
        var lastLocation = 0
        for match in matches {
            let fullRange = match.range
            if fullRange.location > lastLocation {
                result += ns.substring(with: NSRange(location: lastLocation, length: fullRange.location - lastLocation))
            }
            var groups: [String] = []
            for g in 0..<match.numberOfRanges {
                let r = match.range(at: g)
                groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
            }
            result += transform(groups)
            lastLocation = fullRange.location + fullRange.length
        }
        if lastLocation < ns.length {
            result += ns.substring(from: lastLocation)
        }
        return result
    }
}
