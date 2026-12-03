import Foundation
import CoreGraphics
import PDFKit

nonisolated struct PDFSearchMatch: Identifiable, Hashable, Sendable {
    let id: UUID
    let pageIndex: Int
    let matchedText: String
    let snippet: String
    let rects: [NormalizedRect]

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        matchedText: String,
        snippet: String,
        rects: [NormalizedRect]
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.matchedText = matchedText
        self.snippet = snippet
        self.rects = rects
    }
}

/// Provides fast, resolution-independent text selection, search, and hit-testing on PDF pages
/// using PDFKit's native text layer (supporting multi-column academic papers & rotation).
@MainActor
final class PDFTextLocator {
    private let url: URL
    private let document: PDFDocument

    init?(url: URL) {
        guard let doc = PDFDocument(url: url) else { return nil }
        self.url = url
        self.document = doc
    }

    func search(query: String, limit: Int = 250) async -> [PDFSearchMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let fileURL = url

        return await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled, let doc = PDFDocument(url: fileURL) else { return [] }
            let selections = doc.findString(
                trimmed,
                withOptions: [.caseInsensitive, .diacriticInsensitive]
            )
            var matches: [PDFSearchMatch] = []
            matches.reserveCapacity(min(selections.count, limit))

            for selection in selections {
                if Task.isCancelled { return [] }
                if matches.count >= limit { break }
                guard let page = selection.pages.first else { continue }
                let pageIndex = doc.index(for: page)
                guard pageIndex >= 0, pageIndex < doc.pageCount else { continue }

                let (transform, uprightSize) = Self.computeUprightGeometry(for: page)
                guard uprightSize.width > 1, uprightSize.height > 1 else { continue }

                let rects = Self.computeNormalizedRects(
                    from: selection,
                    on: page,
                    uprightSize: uprightSize,
                    transform: transform
                )
                guard !rects.isEmpty else { continue }

                let matchedText = Self.sanitizeText(selection.string ?? trimmed)
                let snippet: String = {
                    if let expanded = selection.copy() as? PDFSelection {
                        expanded.extendForLineBoundaries()
                        let line = Self.sanitizeText(expanded.string ?? "")
                        if !line.isEmpty {
                            return line.count > 120 ? String(line.prefix(120)) + "…" : line
                        }
                    }
                    return matchedText
                }()

                matches.append(
                    PDFSearchMatch(
                        pageIndex: pageIndex,
                        matchedText: matchedText,
                        snippet: snippet,
                        rects: rects
                    )
                )
            }
            return matches
        }.value
    }

    func hasSelectableText(at normalizedPoint: CGPoint, on pageIndex: Int) -> Bool {
        guard normalizedPoint.x >= 0, normalizedPoint.x <= 1,
              normalizedPoint.y >= 0, normalizedPoint.y <= 1,
              let page = document.page(at: pageIndex)
        else {
            return false
        }
        let (transform, uprightSize) = uprightGeometry(for: page)
        guard uprightSize.width > 1, uprightSize.height > 1 else { return false }

        let pdfPoint = toPDFPoint(normalizedPoint, uprightSize: uprightSize, transform: transform)
        let charIndex = page.characterIndex(at: pdfPoint)
        guard charIndex != NSNotFound else { return false }
        let rawBounds = page.characterBounds(at: charIndex)
        guard !rawBounds.isNull, !rawBounds.isEmpty else { return false }
        let uprightRect = rawBounds.applying(transform).standardized
        let uprightPoint = CGPoint(
            x: normalizedPoint.x * uprightSize.width,
            y: (1.0 - normalizedPoint.y) * uprightSize.height
        )
        return uprightRect.insetBy(dx: -8, dy: -6).contains(uprightPoint)
    }

    func wordSelection(at normalizedPoint: CGPoint, on pageIndex: Int) -> PDFActiveSelection? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let (transform, uprightSize) = uprightGeometry(for: page)
        guard uprightSize.width > 1, uprightSize.height > 1 else { return nil }

        let pdfPoint = toPDFPoint(normalizedPoint, uprightSize: uprightSize, transform: transform)
        let selection: PDFSelection
        let requiresTightHit: Bool
        if let word = page.selectionForWord(at: pdfPoint) {
            selection = word
            requiresTightHit = false
        } else if let line = page.selectionForLine(at: pdfPoint) {
            selection = line
            requiresTightHit = true
        } else {
            return nil
        }

        let rects = normalizedRects(from: selection, on: page, uprightSize: uprightSize, transform: transform)
        guard !rects.isEmpty else { return nil }
        let padX: Double = requiresTightHit ? 0.012 : 0.025
        let padY: Double = requiresTightHit ? 0.012 : 0.020
        let hitsPoint = rects.contains { r in
            normalizedPoint.x >= r.x - padX &&
            normalizedPoint.x <= r.x + r.width + padX &&
            normalizedPoint.y >= r.y - padY &&
            normalizedPoint.y <= r.y + r.height + padY
        }
        guard hitsPoint else { return nil }

        let quote = cleanSelectionText(selection.string ?? "")
        guard !quote.isEmpty else { return nil }

        let first = rects.first!
        let last = rects.last!
        return PDFActiveSelection(
            pageIndex: pageIndex,
            startPoint: CGPoint(x: first.x, y: first.y + first.height * 0.5),
            endPoint: CGPoint(x: last.x + last.width, y: last.y + last.height * 0.5),
            rects: rects,
            quote: quote
        )
    }

    func lineSelection(at normalizedPoint: CGPoint, on pageIndex: Int) -> PDFActiveSelection? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let (transform, uprightSize) = uprightGeometry(for: page)
        guard uprightSize.width > 1, uprightSize.height > 1 else { return nil }

        let pdfPoint = toPDFPoint(normalizedPoint, uprightSize: uprightSize, transform: transform)
        guard let selection = page.selectionForLine(at: pdfPoint) else { return nil }
        let rects = normalizedRects(from: selection, on: page, uprightSize: uprightSize, transform: transform)
        guard !rects.isEmpty else { return nil }
        let hitsPoint = rects.contains { r in
            normalizedPoint.x >= r.x - 0.015 &&
            normalizedPoint.x <= r.x + r.width + 0.015 &&
            normalizedPoint.y >= r.y - 0.015 &&
            normalizedPoint.y <= r.y + r.height + 0.015
        }
        guard hitsPoint else { return nil }

        let quote = cleanSelectionText(selection.string ?? "")
        guard !quote.isEmpty else { return nil }
        let first = rects.first!
        let last = rects.last!
        return PDFActiveSelection(
            pageIndex: pageIndex,
            startPoint: CGPoint(x: first.x, y: first.y + first.height * 0.5),
            endPoint: CGPoint(x: last.x + last.width, y: last.y + last.height * 0.5),
            rects: rects,
            quote: quote
        )
    }

    func rangeSelection(
        from startNormalized: CGPoint,
        to endNormalized: CGPoint,
        on pageIndex: Int
    ) -> PDFActiveSelection? {
        guard let page = document.page(at: pageIndex) else { return nil }
        let (transform, uprightSize) = uprightGeometry(for: page)
        guard uprightSize.width > 1, uprightSize.height > 1 else { return nil }

        let startPDF = toPDFPoint(startNormalized, uprightSize: uprightSize, transform: transform)
        let endPDF = toPDFPoint(endNormalized, uprightSize: uprightSize, transform: transform)
        guard let selection = page.selection(from: startPDF, to: endPDF) else { return nil }

        let rects = normalizedRects(from: selection, on: page, uprightSize: uprightSize, transform: transform)
        guard !rects.isEmpty else { return nil }
        let quote = cleanSelectionText(selection.string ?? "")
        guard !quote.isEmpty else { return nil }

        let first = rects.first!
        let last = rects.last!
        return PDFActiveSelection(
            pageIndex: pageIndex,
            startPoint: CGPoint(x: first.x, y: first.y + first.height * 0.5),
            endPoint: CGPoint(x: last.x + last.width, y: last.y + last.height * 0.5),
            rects: rects,
            quote: quote
        )
    }

    func hitTestAnnotation(
        at localPoint: CGPoint,
        displaySize: CGSize,
        annotations: [PDFAnnotationItem]
    ) -> PDFAnnotationItem? {
        var best: PDFAnnotationItem?
        for item in annotations {
            let hit = item.rects.contains { normRect in
                normRect.rect(in: displaySize).insetBy(dx: -6, dy: -6).contains(localPoint)
            }
            if hit {
                if let current = best {
                    if item.quote.count < current.quote.count {
                        best = item
                    }
                } else {
                    best = item
                }
            }
        }
        return best
    }

    // MARK: - Coordinate Conversion

    private func uprightGeometry(for page: PDFPage) -> (CGAffineTransform, CGSize) {
        Self.computeUprightGeometry(for: page)
    }

    nonisolated private static func computeUprightGeometry(for page: PDFPage) -> (CGAffineTransform, CGSize) {
        let rawBounds = page.bounds(for: .cropBox)
        let transform = page.transform(for: .cropBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        let size: CGSize
        if rotation == 90 || rotation == 270 {
            size = CGSize(width: rawBounds.height, height: rawBounds.width)
        } else {
            size = rawBounds.size
        }
        return (transform, size)
    }

    private func toPDFPoint(
        _ normalized: CGPoint,
        uprightSize: CGSize,
        transform: CGAffineTransform
    ) -> CGPoint {
        let clampedX = min(max(normalized.x, 0), 1)
        let clampedY = min(max(normalized.y, 0), 1)
        let uprightPoint = CGPoint(
            x: clampedX * uprightSize.width,
            y: (1.0 - clampedY) * uprightSize.height
        )
        return uprightPoint.applying(transform.inverted())
    }

    private func normalizedRects(
        from selection: PDFSelection,
        on page: PDFPage,
        uprightSize: CGSize,
        transform: CGAffineTransform
    ) -> [NormalizedRect] {
        Self.computeNormalizedRects(
            from: selection,
            on: page,
            uprightSize: uprightSize,
            transform: transform
        )
    }

    nonisolated private static func computeNormalizedRects(
        from selection: PDFSelection,
        on page: PDFPage,
        uprightSize: CGSize,
        transform: CGAffineTransform
    ) -> [NormalizedRect] {
        let lineSelections = selection.selectionsByLine()
        let parts = lineSelections.isEmpty ? [selection] : lineSelections
        var results: [NormalizedRect] = []
        results.reserveCapacity(parts.count)

        for part in parts {
            let rawRect = part.bounds(for: page)
            guard !rawRect.isNull, !rawRect.isEmpty, rawRect.width > 0.5, rawRect.height > 0.5 else {
                continue
            }
            let uprightRect = rawRect.applying(transform).standardized
            let nx = Double(uprightRect.minX / uprightSize.width)
            let ny = Double(1.0 - (uprightRect.maxY / uprightSize.height))
            let nw = Double(uprightRect.width / uprightSize.width)
            let nh = Double(uprightRect.height / uprightSize.height)
            guard nw > 0.001, nh > 0.001 else { continue }
            results.append(NormalizedRect(x: nx, y: ny, width: nw, height: nh))
        }
        return results
    }

    private func cleanSelectionText(_ raw: String) -> String {
        Self.sanitizeText(raw)
    }

    nonisolated private static func sanitizeText(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: #"-\s*\n\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
