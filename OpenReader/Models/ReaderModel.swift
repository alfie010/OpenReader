import Foundation
import CoreGraphics
import Observation

@Observable
@MainActor
final class ReaderModel {
    let book: ReaderBook

    private(set) var isLoading = true
    private(set) var loadError: String?
    private(set) var text: String?
    private(set) var pagination: TextPagination?
    private(set) var pdfRenderer: PDFDocumentRenderer?
    private(set) var pdfPageSizes: [CGSize] = []
    private(set) var contentRevision = 0

    var currentTextOffset: Int
    private var didLoad = false
    private var lastTextLayoutKey: TextLayoutKey?

    init(book: ReaderBook) {
        self.book = book
        currentTextOffset = book.location.characterOffset
    }

    var isText: Bool { book.format == .text }

    var hasReadableContent: Bool {
        if isText {
            guard let text else { return false }
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !pdfPageSizes.isEmpty
    }

    var pageCount: Int {
        if isText {
            return pagination?.pageCount ?? 1
        }
        return max(pdfPageSizes.count, 1)
    }

    func load(from url: URL) async {
        guard !didLoad else { return }
        didLoad = true
        isLoading = true
        loadError = nil

        do {
            switch book.format {
            case .text:
                let loadedText = try await Task.detached(priority: .userInitiated) {
                    try TextFileLoader.load(from: url)
                }.value
                text = loadedText
            case .pdf:
                let renderer = try PDFDocumentRenderer(url: url)
                pdfRenderer = renderer
                pdfPageSizes = renderer.pageSizes
            }
            contentRevision += 1
        } catch {
            loadError = error.localizedDescription
        }

        isLoading = false
    }

    /// Repaginates text and returns the page holding the current reading position.
    func paginate(
        pageSize: CGSize,
        fontSize: CGFloat,
        lineSpacing: ReaderLineSpacing,
        theme: ReaderTheme
    ) -> Int? {
        guard let text else { return nil }
        guard pageSize.width > 2, pageSize.height > 2 else { return nil }

        let style = TextLayoutStyle(fontSize: fontSize, lineSpacingOption: lineSpacing)
        let key = TextLayoutKey(
            width: pageSize.width.rounded(),
            height: pageSize.height.rounded(),
            style: style,
            theme: theme.rawValue
        )
        guard key != lastTextLayoutKey else {
            return pagination?.pageIndex(containingCharacter: currentTextOffset)
        }

        let result = TextPaginator.paginate(
            text: text,
            pageSize: pageSize,
            style: style,
            color: theme.inkPlatformColor
        )
        lastTextLayoutKey = key
        pagination = result
        return result.pageIndex(containingCharacter: currentTextOffset)
    }

    func accessibilityText(at index: Int) -> String {
        pagination?.pageText(at: index) ?? ""
    }

    func updateTextOffset(forPage index: Int) {
        guard let pagination else { return }
        currentTextOffset = pagination.characterOffset(forPage: index)
    }

    func progress(forPage index: Int) -> Double {
        if isText, let pagination {
            return pagination.fraction(forPage: index)
        }
        guard pageCount > 1 else { return 1 }
        return Double(index) / Double(pageCount - 1)
    }

    func restoredPDFPage() -> Int {
        min(max(book.location.pageIndex, 0), max(pageCount - 1, 0))
    }
}

private struct TextLayoutKey: Hashable {
    let width: CGFloat
    let height: CGFloat
    let style: TextLayoutStyle
    let theme: String
}
