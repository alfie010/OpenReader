import Foundation
import PDFKit

nonisolated struct PDFBibSignals: Sendable {
    let arxivID: String?
    let doi: String?
    let titleCandidate: String
    let metadataAuthors: [String]
    let firstPageAbstract: String?
    let yearHint: String?
}

enum BibTeXLookupError: LocalizedError {
    case notFound
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .notFound:
            L10n.tr("未能从 arXiv / Crossref / DBLP 检索到匹配的文献记录，已保留从 PDF 本地提取的基础信息。")
        case .networkFailure(let detail):
            L10n.fmt("网络检索失败：%@", detail)
        }
    }
}

enum BibTeXLookupService {
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 22
        config.httpAdditionalHeaders = [
            "User-Agent": "OpenReader/1.0 (Academic PDF Reader; mailto:openreader@local.app)"
        ]
        return URLSession(configuration: config)
    }()

    // MARK: - Public Entry Point

    /// Extracts local signals from the PDF (arXiv ID, DOI, title, abstract) and queries
    /// arXiv, Crossref, and DBLP to return an enriched Zotero-style `BibEntry`.
    nonisolated static func lookup(
        pdfURL: URL,
        fallbackTitle: String,
        manualQuery: String? = nil
    ) async -> (entry: BibEntry, warning: String?) {
        let signals = extractSignals(from: pdfURL, fallbackTitle: fallbackTitle)

        if let manualQuery = manualQuery?.trimmingCharacters(in: .whitespacesAndNewlines),
           !manualQuery.isEmpty {
            return await lookupByManualQuery(manualQuery, signals: signals)
        }

        // 1. Direct arXiv ID match (highest precision for ML/CS/Physics preprints).
        if let arxivID = signals.arxivID {
            do {
                if var arxivEntry = try await fetchArXiv(id: arxivID) {
                    // If arXiv also lists a published DOI, try enriching venue/pages from Crossref.
                    if !arxivEntry.doi.isEmpty,
                       let crossref = try? await fetchCrossref(doi: arxivEntry.doi) {
                        arxivEntry = mergePublished(crossref, withArXiv: arxivEntry)
                    } else if let dblp = try? await searchDBLP(title: arxivEntry.title),
                              titleSimilarity(dblp.title, arxivEntry.title) >= 0.85,
                              !dblp.venue.isEmpty,
                              !dblp.venue.lowercased().contains("corr") {
                        // Enrich published conference venue if already published beyond CoRL/arXiv.
                        arxivEntry.entryType = dblp.entryType
                        arxivEntry.venue = dblp.venue
                        if !dblp.pages.isEmpty { arxivEntry.pages = dblp.pages }
                        if !dblp.doi.isEmpty && arxivEntry.doi.isEmpty { arxivEntry.doi = dblp.doi }
                        arxivEntry.source = "arXiv + DBLP"
                    }
                    return (arxivEntry, nil)
                }
            } catch {
                // Fall through to Crossref/local if arXiv had a transient error.
            }
        }

        // 2. Direct DOI match via Crossref.
        if let doi = signals.doi {
            do {
                if let crossrefEntry = try await fetchCrossref(doi: doi) {
                    return (crossrefEntry, nil)
                }
            } catch {
                // Fall through to title search.
            }
        }

        // 3. Title search across arXiv, Crossref, and DBLP.
        let queryTitle = signals.titleCandidate
        if !queryTitle.isEmpty {
            if let matched = await searchByTitle(queryTitle, fallbackTitle: fallbackTitle) {
                return (matched, nil)
            }
        }

        // 4. Offline / unmatched fallback built from local PDF signals.
        let local = makeLocalFallback(signals: signals)
        return (local, BibTeXLookupError.notFound.errorDescription)
    }

    private nonisolated static func lookupByManualQuery(
        _ query: String,
        signals: PDFBibSignals
    ) async -> (entry: BibEntry, warning: String?) {
        if let arxivID = extractArXivID(from: query) {
            if let entry = try? await fetchArXiv(id: arxivID) {
                return (entry, nil)
            }
        }
        if let doi = extractDOI(from: query) {
            if let entry = try? await fetchCrossref(doi: doi) {
                return (entry, nil)
            }
        }
        if let entry = await searchByTitle(query, fallbackTitle: signals.titleCandidate) {
            return (entry, nil)
        }
        return (makeLocalFallback(signals: signals), BibTeXLookupError.notFound.errorDescription)
    }

    // MARK: - Local PDF Signal Extraction

    nonisolated static func extractSignals(from url: URL, fallbackTitle: String) -> PDFBibSignals {
        guard let pdf = PDFDocument(url: url) else {
            return PDFBibSignals(
                arxivID: extractArXivID(from: fallbackTitle),
                doi: extractDOI(from: fallbackTitle),
                titleCandidate: cleanFilenameTitle(fallbackTitle),
                metadataAuthors: [],
                firstPageAbstract: nil,
                yearHint: nil
            )
        }

        let attrs = pdf.documentAttributes ?? [:]
        let metaTitle = (attrs[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let metaAuthorRaw = (attrs[PDFDocumentAttribute.authorAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let metaAuthors: [String] = {
            guard let raw = metaAuthorRaw, !raw.isEmpty else { return [] }
            let sep = raw.contains(";") ? ";" : ","
            return raw
                .components(separatedBy: sep)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 }
        }()

        let page0Text = pdf.page(at: 0)?.string ?? ""
        let page1Text = pdf.pageCount > 1 ? (pdf.page(at: 1)?.string ?? "") : ""
        let combinedFrontText = page0Text + "\n" + page1Text

        // Check arXiv ID in front pages, PDF attributes, and filename.
        let arxivID = extractArXivID(from: page0Text)
            ?? extractArXivID(from: combinedFrontText)
            ?? extractArXivID(from: url.lastPathComponent)

        let doi = extractDOI(from: page0Text)
            ?? extractDOI(from: page1Text)

        let titleCandidate = chooseBestTitleCandidate(
            metaTitle: metaTitle,
            page0Text: page0Text,
            fallbackTitle: fallbackTitle
        )
        let abstract = extractAbstract(from: page0Text)
        let yearHint = extractYearHint(from: page0Text, arxivID: arxivID)

        return PDFBibSignals(
            arxivID: arxivID,
            doi: doi,
            titleCandidate: titleCandidate,
            metadataAuthors: metaAuthors,
            firstPageAbstract: abstract,
            yearHint: yearHint
        )
    }

    nonisolated static func extractArXivID(from text: String) -> String? {
        let patterns = [
            #"(?i)arXiv\s*:\s*([0-9]{4}\.[0-9]{4,5})(?:v[0-9]+)?"#,
            #"(?i)arxiv\.org/(?:abs|pdf)/([0-9]{4}\.[0-9]{4,5})(?:v[0-9]+)?"#,
            #"(?i)arXiv\s*:\s*([a-z\-]+(?:\.[A-Z]{2})?/[0-9]{7})(?:v[0-9]+)?"#,
            #"^([0-9]{4}\.[0-9]{4,5})(?:v[0-9]+)?$"#
        ]
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            if let match = regex.firstMatch(in: text, range: range),
               match.numberOfRanges >= 2 {
                return ns.substring(with: match.range(at: 1))
            }
        }
        return nil
    }

    nonisolated static func extractDOI(from text: String) -> String? {
        let pattern = #"(?i)\b(?:doi\s*[:\s]\s*|https?://(?:dx\.)?doi\.org/)?(10\.[0-9]{4,9}/[-._;()/:A-Za-z0-9]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2
        else {
            return nil
        }
        var doi = ns.substring(with: match.range(at: 1))
        while let last = doi.last, ".,;)]}>".contains(last) {
            doi.removeLast()
        }
        // Ignore arXiv's auto-generated DOI prefix when we can resolve arXiv directly unless needed.
        return doi.count >= 8 ? doi : nil
    }

    private nonisolated static func chooseBestTitleCandidate(
        metaTitle: String?,
        page0Text: String,
        fallbackTitle: String
    ) -> String {
        if let meta = metaTitle,
           meta.count >= 8,
           meta.count <= 220,
           !meta.lowercased().hasSuffix(".pdf"),
           !meta.lowercased().hasSuffix(".dvi"),
           !meta.lowercased().hasPrefix("microsoft word"),
           !meta.lowercased().contains("untitled") {
            return meta
        }

        // Heuristic: first 1-3 non-empty top lines of page 1 before email/abstract/arXiv stamp.
        let rawLines = page0Text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var titleLines: [String] = []
        for line in rawLines.prefix(6) {
            let lower = line.lowercased()
            if lower.hasPrefix("arxiv:") || lower.hasPrefix("abstract") || lower.contains("@") || lower.hasPrefix("http") {
                if !titleLines.isEmpty { break }
                continue
            }
            // Stop once we hit an author-list-like line (many commas).
            if !titleLines.isEmpty && line.filter({ $0 == "," }).count >= 2 {
                break
            }
            if line.count > 120 && !titleLines.isEmpty {
                break
            }
            titleLines.append(line)
            if titleLines.count >= 2 {
                break
            }
        }

        let extracted = titleLines.joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let cleanedFallback = cleanFilenameTitle(fallbackTitle)
        if extracted.count >= 12 && extracted.count <= 220 {
            return extracted
        }
        return cleanedFallback
    }

    private nonisolated static func cleanFilenameTitle(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func extractAbstract(from page0Text: String) -> String? {
        let pattern = #"(?is)\bAbstract\s*[—:\-.]?\s*(.{60,2200}?)(?:\n\s*(?:I\.|1\.|1\s+Introduction|INTRODUCTION|Keywords|Index Terms)\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = page0Text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: page0Text, range: range),
              match.numberOfRanges >= 2
        else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
            .replacingOccurrences(of: #"-\s*\n\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func extractYearHint(from text: String, arxivID: String?) -> String? {
        if let arxivID, arxivID.count >= 4 {
            let prefix = String(arxivID.prefix(2))
            if let yy = Int(prefix) {
                return yy >= 90 ? "19\(prefix)" : "20\(prefix)"
            }
        }
        let pattern = #"\b(20[0-3][0-9]|19[89][0-9])\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        if let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 2000))) {
            return ns.substring(with: m.range(at: 1))
        }
        return nil
    }

    private nonisolated static func makeLocalFallback(signals: PDFBibSignals) -> BibEntry {
        var entry = BibEntry(
            entryType: signals.arxivID != nil ? .misc : .article,
            title: signals.titleCandidate,
            authors: signals.metadataAuthors,
            year: signals.yearHint ?? "",
            doi: signals.doi ?? "",
            arxivID: signals.arxivID ?? "",
            url: signals.arxivID.map { "https://arxiv.org/abs/\($0)" } ?? "",
            abstract: signals.firstPageAbstract ?? "",
            source: "PDF 本地提取"
        )
        entry.citationKey = entry.resolvedCitationKey
        return entry
    }

    // MARK: - Online Lookups (arXiv, Crossref, DBLP)

    private nonisolated static func searchByTitle(
        _ queryTitle: String,
        fallbackTitle: String
    ) async -> BibEntry? {
        var candidates: [BibEntry] = []

        async let arxivTask: [BibEntry] = (try? await searchArXiv(title: queryTitle)) ?? []
        async let crossrefTask: [BibEntry] = (try? await searchCrossref(title: queryTitle)) ?? []
        async let dblpTask: BibEntry? = try? await searchDBLP(title: queryTitle)

        candidates.append(contentsOf: await arxivTask)
        candidates.append(contentsOf: await crossrefTask)
        if let dblp = await dblpTask {
            candidates.append(dblp)
        }

        // Also try fallback filename title if different and no strong match yet.
        let bestInitial = pickBestCandidate(candidates, against: [queryTitle, fallbackTitle])
        if let bestInitial, bestInitial.score >= 0.62 {
            return bestInitial.entry
        }

        if fallbackTitle.lowercased() != queryTitle.lowercased(), !fallbackTitle.isEmpty {
            let extraArxiv = (try? await searchArXiv(title: fallbackTitle)) ?? []
            let extraCrossref = (try? await searchCrossref(title: fallbackTitle)) ?? []
            candidates.append(contentsOf: extraArxiv)
            candidates.append(contentsOf: extraCrossref)
        }

        if let best = pickBestCandidate(candidates, against: [queryTitle, fallbackTitle]),
           best.score >= 0.55 {
            return best.entry
        }
        return nil
    }

    private nonisolated static func pickBestCandidate(
        _ candidates: [BibEntry],
        against references: [String]
    ) -> (entry: BibEntry, score: Double)? {
        var best: (BibEntry, Double)?
        for candidate in candidates {
            let score = references
                .filter { !$0.isEmpty }
                .map { titleSimilarity(candidate.title, $0) }
                .max() ?? 0
            // Slightly prefer entries with more complete metadata when similarity ties.
            let completenessBonus = (candidate.authors.isEmpty ? 0 : 0.03) +
                (candidate.venue.isEmpty ? 0 : 0.02) +
                (candidate.doi.isEmpty ? 0 : 0.01)
            let total = score + completenessBonus
            if best == nil || total > best!.1 {
                best = (candidate, total)
            }
        }
        return best
    }

    // MARK: - arXiv Atom API

    private nonisolated static func fetchArXiv(id: String) async throws -> BibEntry? {
        let cleanID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = cleanID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://export.arxiv.org/api/query?id_list=\(encoded)")
        else {
            return nil
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        return ArXivAtomParser.parse(data: data).first
    }

    private nonisolated static func searchArXiv(title: String) async throws -> [BibEntry] {
        let cleaned = sanitizeSearchQuery(title)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://export.arxiv.org/api/query?search_query=ti:%22\(encoded)%22&max_results=3")
        else {
            return []
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }
        return ArXivAtomParser.parse(data: data)
    }

    // MARK: - Crossref REST API

    private nonisolated static func fetchCrossref(doi: String) async throws -> BibEntry? {
        guard let encoded = doi.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.crossref.org/works/\(encoded)")
        else {
            return nil
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any]
        else {
            return nil
        }
        return parseCrossrefWork(message)
    }

    private nonisolated static func searchCrossref(title: String) async throws -> [BibEntry] {
        let cleaned = sanitizeSearchQuery(title)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.crossref.org/works?query.title=\(encoded)&rows=3")
        else {
            return []
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let items = message["items"] as? [[String: Any]]
        else {
            return []
        }
        return items.compactMap(parseCrossrefWork)
    }

    private nonisolated static func parseCrossrefWork(_ dict: [String: Any]) -> BibEntry? {
        guard let titles = dict["title"] as? [String],
              let rawTitle = titles.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTitle.isEmpty
        else {
            return nil
        }

        let crType = (dict["type"] as? String ?? "").lowercased()
        let entryType: BibEntryType
        if crType.contains("proceedings") {
            entryType = .inproceedings
        } else if crType.contains("journal") {
            entryType = .article
        } else if crType.contains("book-chapter") {
            entryType = .incollection
        } else if crType.contains("book") {
            entryType = .book
        } else if crType.contains("dissertation") {
            entryType = .phdthesis
        } else if crType.contains("report") {
            entryType = .techreport
        } else {
            entryType = .misc
        }

        var authors: [String] = []
        if let authorList = dict["author"] as? [[String: Any]] {
            for author in authorList {
                let given = (author["given"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let family = (author["family"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let full = [given, family].filter { !$0.isEmpty }.joined(separator: " ")
                if !full.isEmpty {
                    authors.append(full)
                } else if let name = author["name"] as? String, !name.isEmpty {
                    authors.append(name)
                }
            }
        }

        let year: String = {
            for key in ["published-print", "published-online", "issued", "created"] {
                if let dateObj = dict[key] as? [String: Any],
                   let dateParts = dateObj["date-parts"] as? [[Int]],
                   let firstYear = dateParts.first?.first {
                    return String(firstYear)
                }
            }
            return ""
        }()

        let venue = (dict["container-title"] as? [String])?.first ?? ""
        let doi = dict["DOI"] as? String ?? ""
        let volume = dict["volume"] as? String ?? ""
        let issue = dict["issue"] as? String ?? ""
        let page = dict["page"] as? String ?? ""
        let publisher = dict["publisher"] as? String ?? ""
        let url = dict["URL"] as? String ?? (doi.isEmpty ? "" : "https://doi.org/\(doi)")
        let rawAbstract = (dict["abstract"] as? String ?? "")
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var entry = BibEntry(
            entryType: entryType,
            title: rawTitle,
            authors: authors,
            year: year,
            venue: venue,
            volume: volume,
            number: issue,
            pages: page,
            publisher: publisher,
            doi: doi,
            url: url,
            abstract: rawAbstract,
            source: "Crossref"
        )
        entry.citationKey = entry.resolvedCitationKey
        return entry
    }

    // MARK: - DBLP API (Great for CS/AI/Robotics Conferences)

    private nonisolated static func searchDBLP(title: String) async throws -> BibEntry? {
        let cleaned = sanitizeSearchQuery(title)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://dblp.org/search/publ/api?q=\(encoded)&format=json&h=3")
        else {
            return nil
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [String: Any],
              let hitsObj = result["hits"] as? [String: Any],
              let hits = hitsObj["hit"] as? [[String: Any]]
        else {
            return nil
        }

        var entries: [BibEntry] = []
        for hit in hits {
            guard let info = hit["info"] as? [String: Any],
                  var rawTitle = info["title"] as? String
            else {
                continue
            }
            if rawTitle.hasSuffix(".") { rawTitle.removeLast() }
            let venue = info["venue"] as? String ?? ""
            let year = info["year"] as? String ?? ""
            let doi = info["doi"] as? String ?? ""
            let pages = info["pages"] as? String ?? ""
            let urlStr = info["ee"] as? String ?? (info["url"] as? String ?? "")
            let typeStr = (info["type"] as? String ?? "").lowercased()

            var authors: [String] = []
            if let authorsObj = info["authors"] as? [String: Any] {
                if let authorArray = authorsObj["author"] as? [[String: Any]] {
                    authors = authorArray.compactMap { $0["text"] as? String }
                } else if let singleAuthor = authorsObj["author"] as? [String: Any],
                          let name = singleAuthor["text"] as? String {
                    authors = [name]
                }
            }

            let entryType: BibEntryType
            if typeStr.contains("conference") || typeStr.contains("workshop") {
                entryType = .inproceedings
            } else if typeStr.contains("journal") {
                entryType = .article
            } else {
                entryType = .misc
            }

            var entry = BibEntry(
                entryType: entryType,
                title: rawTitle,
                authors: authors,
                year: year,
                venue: venue,
                pages: pages,
                doi: doi,
                url: urlStr,
                source: "DBLP"
            )
            entry.citationKey = entry.resolvedCitationKey
            entries.append(entry)
        }

        return pickBestCandidate(entries, against: [title])?.entry
    }

    private nonisolated static func mergePublished(_ published: BibEntry, withArXiv arxiv: BibEntry) -> BibEntry {
        var merged = published
        if merged.authors.isEmpty { merged.authors = arxiv.authors }
        if merged.abstract.isEmpty { merged.abstract = arxiv.abstract }
        if merged.arxivID.isEmpty { merged.arxivID = arxiv.arxivID }
        if merged.primaryClass.isEmpty { merged.primaryClass = arxiv.primaryClass }
        if merged.url.isEmpty { merged.url = arxiv.url }
        merged.source = "Crossref + arXiv"
        merged.citationKey = merged.resolvedCitationKey
        return merged
    }

    // MARK: - String Matching Helpers

    private nonisolated static func sanitizeSearchQuery(_ title: String) -> String {
        let cleaned = title
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s\-]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(160))
    }

    nonisolated static func titleSimilarity(_ lhs: String, _ rhs: String) -> Double {
        let a = normalizedTokens(lhs)
        let b = normalizedTokens(rhs)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        let jaccard = Double(intersection) / Double(max(union, 1))
        let containment = Double(intersection) / Double(min(a.count, b.count))
        return max(jaccard, containment * 0.92)
    }

    private nonisolated static func normalizedTokens(_ string: String) -> Set<String> {
        let folded = string.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en_US_POSIX"))
        let words = folded
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        return Set(words)
    }
}

// MARK: - arXiv Atom XML Parser

private nonisolated final class ArXivAtomParser: NSObject, XMLParserDelegate {
    private var entries: [BibEntry] = []
    private var insideEntry = false
    private var insideAuthor = false
    private var currentElement = ""
    private var currentText = ""

    private var title = ""
    private var authors: [String] = []
    private var published = ""
    private var summary = ""
    private var entryID = ""
    private var doi = ""
    private var journalRef = ""
    private var primaryClass = ""

    static func parse(data: Data) -> [BibEntry] {
        let handler = ArXivAtomParser()
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.parse()
        return handler.entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        currentElement = local
        currentText = ""

        if local == "entry" {
            insideEntry = true
            title = ""
            authors = []
            published = ""
            summary = ""
            entryID = ""
            doi = ""
            journalRef = ""
            primaryClass = ""
        } else if local == "author" && insideEntry {
            insideAuthor = true
        } else if local == "primary_category" && insideEntry {
            if let term = attributeDict["term"], !term.isEmpty {
                primaryClass = term
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let cleaned = currentText
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if insideEntry {
            switch local {
            case "title":
                if !cleaned.isEmpty { title = cleaned }
            case "name":
                if insideAuthor, !cleaned.isEmpty { authors.append(cleaned) }
            case "published":
                published = cleaned
            case "summary":
                summary = cleaned
            case "id":
                entryID = cleaned
            case "doi":
                doi = cleaned
            case "journal_ref":
                journalRef = cleaned
            case "author":
                insideAuthor = false
            case "entry":
                insideEntry = false
                if !title.isEmpty {
                    let arxivID = BibTeXLookupService.extractArXivID(from: entryID) ?? ""
                    let year = String(published.prefix(4))
                    let urlStr = arxivID.isEmpty ? entryID : "https://arxiv.org/abs/\(arxivID)"
                    let isJournal = !journalRef.isEmpty
                    var entry = BibEntry(
                        entryType: isJournal ? .article : .misc,
                        title: title,
                        authors: authors,
                        year: year,
                        venue: isJournal ? journalRef : (arxivID.isEmpty ? "" : "arXiv preprint arXiv:\(arxivID)"),
                        doi: doi,
                        arxivID: arxivID,
                        primaryClass: primaryClass,
                        url: urlStr,
                        abstract: summary,
                        source: "arXiv"
                    )
                    entry.citationKey = entry.resolvedCitationKey
                    entries.append(entry)
                }
            default:
                break
            }
        }
        currentText = ""
    }
}
