import Foundation

nonisolated enum BibEntryType: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case article
    case inproceedings
    case misc
    case book
    case incollection
    case phdthesis
    case techreport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .article: L10n.tr("期刊文章 (@article)")
        case .inproceedings: L10n.tr("会议论文 (@inproceedings)")
        case .misc: L10n.tr("预印本 / 其他 (@misc)")
        case .book: L10n.tr("书籍 (@book)")
        case .incollection: L10n.tr("文集章节 (@incollection)")
        case .phdthesis: L10n.tr("博士论文 (@phdthesis)")
        case .techreport: L10n.tr("技术报告 (@techreport)")
        }
    }

    var venueFieldName: String {
        switch self {
        case .inproceedings, .incollection:
            return "booktitle"
        case .article:
            return "journal"
        case .techreport:
            return "institution"
        case .phdthesis:
            return "school"
        case .book:
            return "publisher"
        case .misc:
            return "howpublished"
        }
    }
}

nonisolated struct BibEntry: Codable, Hashable, Sendable {
    var entryType: BibEntryType
    var citationKey: String
    var title: String
    var authors: [String]
    var year: String
    var venue: String
    var volume: String
    var number: String
    var pages: String
    var publisher: String
    var doi: String
    var arxivID: String
    var primaryClass: String
    var url: String
    var abstract: String
    var source: String
    var updatedAt: Date

    init(
        entryType: BibEntryType = .misc,
        citationKey: String = "",
        title: String = "",
        authors: [String] = [],
        year: String = "",
        venue: String = "",
        volume: String = "",
        number: String = "",
        pages: String = "",
        publisher: String = "",
        doi: String = "",
        arxivID: String = "",
        primaryClass: String = "",
        url: String = "",
        abstract: String = "",
        source: String = "Manual",
        updatedAt: Date = .now
    ) {
        self.entryType = entryType
        self.citationKey = citationKey
        self.title = title
        self.authors = authors
        self.year = year
        self.venue = venue
        self.volume = volume
        self.number = number
        self.pages = pages
        self.publisher = publisher
        self.doi = doi
        self.arxivID = arxivID
        self.primaryClass = primaryClass
        self.url = url
        self.abstract = abstract
        self.source = source
        self.updatedAt = updatedAt
    }

    var authorsDisplayText: String {
        authors.joined(separator: ", ")
    }

    var shortCitationLabel: String {
        var parts: [String] = []
        if let first = authors.first {
            let lastName = Self.extractLastName(from: first)
            if authors.count > 1 {
                parts.append("\(lastName) et al.")
            } else {
                parts.append(lastName)
            }
        }
        if !year.isEmpty {
            parts.append(year)
        }
        if !venue.isEmpty {
            parts.append(venue)
        } else if !arxivID.isEmpty {
            parts.append("arXiv:\(arxivID)")
        }
        return parts.joined(separator: " · ")
    }

    var resolvedCitationKey: String {
        let trimmed = citationKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return Self.generateCitationKey(authors: authors, year: year, title: title, arxivID: arxivID)
    }

    var renderedBibTeX: String {
        let key = resolvedCitationKey
        var fields: [(String, String)] = []

        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("title", "{\(Self.escapeBibValue(title))}"))
        }
        if !authors.isEmpty {
            let joined = authors
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " and ")
            if !joined.isEmpty {
                fields.append(("author", "{\(Self.escapeBibValue(joined))}"))
            }
        }
        if !year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("year", "{\(year.trimmingCharacters(in: .whitespacesAndNewlines))}"))
        }
        let cleanVenue = venue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanVenue.isEmpty {
            fields.append((entryType.venueFieldName, "{\(Self.escapeBibValue(cleanVenue))}"))
        } else if entryType == .article && !arxivID.isEmpty {
            fields.append(("journal", "{arXiv preprint arXiv:\(arxivID)}"))
        }
        if !volume.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("volume", "{\(volume.trimmingCharacters(in: .whitespacesAndNewlines))}"))
        }
        if !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("number", "{\(number.trimmingCharacters(in: .whitespacesAndNewlines))}"))
        }
        if !pages.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("pages", "{\(pages.trimmingCharacters(in: .whitespacesAndNewlines))}"))
        }
        if !publisher.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           entryType.venueFieldName != "publisher" {
            fields.append(("publisher", "{\(Self.escapeBibValue(publisher))}"))
        }
        let cleanArxiv = arxivID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanArxiv.isEmpty {
            fields.append(("eprint", "{\(cleanArxiv)}"))
            fields.append(("archivePrefix", "{arXiv}"))
            let cleanClass = primaryClass.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanClass.isEmpty {
                fields.append(("primaryClass", "{\(cleanClass)}"))
            }
        }
        let cleanDOI = doi.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDOI.isEmpty {
            fields.append(("doi", "{\(cleanDOI)}"))
        }
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURL.isEmpty {
            fields.append(("url", "{\(cleanURL)}"))
        }

        var lines: [String] = ["@\(entryType.rawValue){\(key),"]
        for (idx, field) in fields.enumerated() {
            let suffix = (idx + 1 < fields.count) ? "," : ""
            lines.append("  \(field.0) = \(field.1)\(suffix)")
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    static func generateCitationKey(
        authors: [String],
        year: String,
        title: String,
        arxivID: String = ""
    ) -> String {
        let surnamePart: String = {
            guard let first = authors.first else { return "paper" }
            let last = extractLastName(from: first)
            let ascii = sanitizeKeyPart(last)
            return ascii.isEmpty ? "paper" : ascii
        }()

        let yearPart = year.filter(\.isNumber).prefix(4)
        let stopWords: Set<String> = [
            "a", "an", "the", "of", "in", "on", "for", "to", "with", "and", "or",
            "by", "from", "towards", "toward", "via", "using", "based"
        ]
        let titleWords = title
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.lowercased() }
            .filter { $0.count >= 2 && !stopWords.contains($0) }
        let titlePart = titleWords.first.map(sanitizeKeyPart) ?? ""

        let raw = "\(surnamePart)\(yearPart)\(titlePart)"
        if !raw.isEmpty { return raw }
        let arxivSlug = arxivID.filter(\.isNumber)
        return arxivSlug.isEmpty ? "reference" : "arxiv\(arxivSlug)"
    }

    static func extractLastName(from author: String) -> String {
        let trimmed = author.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comma = trimmed.firstIndex(of: ",") {
            return String(trimmed[..<comma]).trimmingCharacters(in: .whitespaces)
        }
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        return parts.last.map(String.init) ?? trimmed
    }

    private static func sanitizeKeyPart(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { $0.isASCII && CharacterSet.alphanumerics.contains($0) })
            .lowercased()
    }

    private static func escapeBibValue(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Resilient BibTeX Parser (for Paste / Import / Raw Editing)

enum BibTeXParser {
    nonisolated static func parse(_ raw: String) -> BibEntry? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let atIndex = trimmed.firstIndex(of: "@") else { return nil }
        let afterAt = trimmed[trimmed.index(after: atIndex)...]
        guard let openBrace = afterAt.firstIndex(where: { $0 == "{" || $0 == "(" }),
              let closeBrace = afterAt.lastIndex(where: { $0 == "}" || $0 == ")" }),
              openBrace < closeBrace
        else {
            return nil
        }

        let rawType = afterAt[..<openBrace]
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let entryType = BibEntryType(rawValue: rawType) ?? .misc

        let body = String(afterAt[afterAt.index(after: openBrace)..<closeBrace])
        guard let firstComma = body.firstIndex(of: ",") else { return nil }
        let citationKey = body[..<firstComma].trimmingCharacters(in: .whitespacesAndNewlines)
        let fieldsPart = String(body[body.index(after: firstComma)...])

        let fields = parseFields(fieldsPart)

        var entry = BibEntry(
            entryType: entryType,
            citationKey: citationKey,
            source: "BibTeX"
        )
        entry.title = fields["title"] ?? ""
        if let rawAuthors = fields["author"] {
            entry.authors = splitAuthors(rawAuthors)
        }
        entry.year = fields["year"] ?? ""
        entry.venue = fields["journal"]
            ?? fields["booktitle"]
            ?? fields["howpublished"]
            ?? fields["institution"]
            ?? fields["school"]
            ?? ""
        entry.volume = fields["volume"] ?? ""
        entry.number = fields["number"] ?? ""
        entry.pages = fields["pages"] ?? ""
        entry.publisher = fields["publisher"] ?? ""
        entry.doi = fields["doi"] ?? ""
        entry.arxivID = fields["eprint"] ?? fields["arxiv"] ?? ""
        entry.primaryClass = fields["primaryclass"] ?? ""
        entry.url = fields["url"] ?? ""
        entry.abstract = fields["abstract"] ?? ""

        if entry.title.isEmpty && entry.authors.isEmpty && entry.citationKey.isEmpty {
            return nil
        }
        return entry
    }

    private nonisolated static func splitAuthors(_ raw: String) -> [String] {
        // Split on " and " (case-insensitive) while preserving individual author names.
        let ns = raw as NSString
        let regex = try? NSRegularExpression(pattern: #"\s+and\s+"#, options: [.caseInsensitive])
        let fullRange = NSRange(location: 0, length: ns.length)
        var parts: [String] = []
        var cursor = 0
        if let matches = regex?.matches(in: raw, range: fullRange) {
            for m in matches {
                let slice = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                parts.append(slice)
                cursor = NSMaxRange(m.range)
            }
        }
        parts.append(ns.substring(from: cursor))

        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private nonisolated static func parseFields(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let chars = Array(text)
        let count = chars.count
        var i = 0

        func skipWhitespaceAndCommas() {
            while i < count && (chars[i].isWhitespace || chars[i] == ",") {
                i += 1
            }
        }

        while i < count {
            skipWhitespaceAndCommas()
            guard i < count else { break }

            // Read key
            let keyStart = i
            while i < count && chars[i] != "=" && !chars[i].isWhitespace {
                i += 1
            }
            let key = String(chars[keyStart..<i]).lowercased()
            while i < count && chars[i].isWhitespace { i += 1 }
            guard i < count && chars[i] == "=" else {
                while i < count && chars[i] != "," { i += 1 }
                continue
            }
            i += 1 // skip '='
            while i < count && chars[i].isWhitespace { i += 1 }
            guard i < count else { break }

            // Read value (braced `{...}`, quoted `"..."`, or bare token)
            var value = ""
            if chars[i] == "{" {
                var depth = 0
                i += 1
                let valStart = i
                while i < count {
                    if chars[i] == "{" {
                        depth += 1
                    } else if chars[i] == "}" {
                        if depth == 0 {
                            value = String(chars[valStart..<i])
                            i += 1
                            break
                        }
                        depth -= 1
                    }
                    i += 1
                }
            } else if chars[i] == "\"" {
                i += 1
                let valStart = i
                while i < count {
                    if chars[i] == "\"" && (i == valStart || chars[i - 1] != "\\") {
                        value = String(chars[valStart..<i])
                        i += 1
                        break
                    }
                    i += 1
                }
            } else {
                let valStart = i
                while i < count && chars[i] != "," && chars[i] != "\n" {
                    i += 1
                }
                value = String(chars[valStart..<i])
            }

            let cleaned = stripOuterBraces(value)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty && !cleaned.isEmpty {
                result[key] = cleaned
            }
        }

        return result
    }

    private nonisolated static func stripOuterBraces(_ s: String) -> String {
        var result = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasPrefix("{") && result.hasSuffix("}") && result.count >= 2 {
            // Only strip if the opening brace matches the very last closing brace.
            var depth = 0
            var matchesEnd = true
            for (idx, ch) in result.enumerated() {
                if ch == "{" { depth += 1 }
                else if ch == "}" { depth -= 1 }
                if depth == 0 && idx < result.count - 1 {
                    matchesEnd = false
                    break
                }
            }
            guard matchesEnd else { break }
            result.removeFirst()
            result.removeLast()
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }
}
