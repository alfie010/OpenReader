import Foundation
import CoreText
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

nonisolated struct TextLayoutStyle: Hashable, Sendable {
    let fontSize: CGFloat
    let lineSpacing: CGFloat
}

nonisolated struct TextPageLayout: Hashable, Sendable {
    let size: CGSize
    let columnCount: Int
    let gutter: CGFloat

    init(size: CGSize, columnCount: Int, gutter: CGFloat = 0) {
        self.size = size
        self.columnCount = max(1, columnCount)
        self.gutter = max(0, gutter)
        if self.columnCount > 1 {
            let usableWidth = max(1, self.size.width - CGFloat(self.columnCount - 1) * self.gutter)
            columnWidth = usableWidth / CGFloat(self.columnCount)
        } else {
            columnWidth = self.size.width
        }
    }

    let columnWidth: CGFloat

    func columnRect(at index: Int) -> CGRect {
        CGRect(
            x: CGFloat(index) * (columnWidth + gutter),
            y: 0,
            width: columnWidth,
            height: size.height
        )
    }
}

nonisolated struct TextPagination: @unchecked Sendable {
    let id = UUID()
    let text: String
    let ranges: [NSRange]
    let columnRanges: [[NSRange]]
    let layout: TextPageLayout
    let style: TextLayoutStyle
    let framesetter: CTFramesetter

    var pageCount: Int {
        max(ranges.count, 1)
    }

    var characterCount: Int {
        (text as NSString).length
    }

    var pageSize: CGSize {
        layout.size
    }

    func range(at index: Int) -> NSRange {
        guard ranges.indices.contains(index) else {
            return NSRange(location: 0, length: 0)
        }
        return ranges[index]
    }

    func columns(at index: Int) -> [NSRange] {
        guard columnRanges.indices.contains(index) else {
            return [NSRange(location: 0, length: 0)]
        }
        return columnRanges[index]
    }

    func pageText(at index: Int) -> String {
        let nsText = text as NSString
        let pageRange = range(at: index)
        guard pageRange.location <= nsText.length,
              pageRange.location + pageRange.length <= nsText.length
        else {
            return ""
        }
        return nsText.substring(with: pageRange)
    }

    func pageIndex(containingCharacter offset: Int) -> Int {
        guard !ranges.isEmpty else { return 0 }
        let clamped = min(max(offset, 0), characterCount)
        let insertionIndex = ranges.partitioningIndex { $0.location > clamped }
        return max(0, insertionIndex - 1)
    }

    func characterOffset(forPage index: Int) -> Int {
        range(at: index).location
    }

    func fraction(forPage index: Int) -> Double {
        guard pageCount > 1 else { return 1 }
        if index >= pageCount - 1 { return 1 }
        guard characterCount > 0 else { return 0 }
        return min(max(Double(range(at: index).location) / Double(characterCount), 0), 1)
    }

    nonisolated func replacingFramesetter(_ framesetter: CTFramesetter) -> TextPagination {
        TextPagination(
            text: text,
            ranges: ranges,
            columnRanges: columnRanges,
            layout: layout,
            style: style,
            framesetter: framesetter
        )
    }
}

nonisolated struct TextPaginationPreparation: @unchecked Sendable {
    let text: String
    let layout: TextPageLayout
    let style: TextLayoutStyle
    let framesetter: CTFramesetter
}

enum TextPaginator {
    /// Builds the attributed string and framesetter on the main actor. The
    /// expensive page-layout pass is performed later by `paginate(prepared:)`.
    static func prepare(
        text: String,
        layout: TextPageLayout,
        style: TextLayoutStyle,
        color: ReaderColor
    ) -> TextPaginationPreparation {
        let framesetter = makeFramesetter(text: text, style: style, color: color)
        return TextPaginationPreparation(
            text: text,
            layout: layout,
            style: style,
            framesetter: framesetter
        )
    }

    static func makeFramesetter(
        text: String,
        style: TextLayoutStyle,
        color: ReaderColor
    ) -> CTFramesetter {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        paragraphStyle.lineSpacing = style.lineSpacing
        paragraphStyle.paragraphSpacing = 0
        paragraphStyle.hyphenationFactor = 0
        paragraphStyle.alignment = .natural

        let attributes: [NSAttributedString.Key: Any] = [
            .font: ReaderFonts.body(size: style.fontSize),
            .paragraphStyle: paragraphStyle,
            .foregroundColor: color
        ]
        let attributedText = NSAttributedString(string: text, attributes: attributes)
        return CTFramesetterCreateWithAttributedString(attributedText)
    }

    /// Runs off the main actor. The returned pagination keeps the same
    /// framesetter so rendering uses the exact layout measured here.
    nonisolated static func paginate(
        prepared: TextPaginationPreparation
    ) -> TextPagination? {
        let layout = prepared.layout
        let text = prepared.text
        let style = prepared.style
        let framesetter = prepared.framesetter
        let characterCount = (text as NSString).length
        let pageSize = CGSize(
            width: max(1, layout.size.width.rounded(.down)),
            height: max(1, layout.size.height.rounded(.down))
        )
        let safeLayout = TextPageLayout(
            size: pageSize,
            columnCount: layout.columnCount,
            gutter: layout.gutter
        )

        guard characterCount > 0, pageSize.width > 2, pageSize.height > 2 else {
            return TextPagination(
                text: text,
                ranges: [NSRange(location: 0, length: 0)],
                columnRanges: [[NSRange(location: 0, length: 0)]],
                layout: safeLayout,
                style: style,
                framesetter: framesetter
            )
        }

        var pageRanges: [NSRange] = []
        var pageColumns: [[NSRange]] = []
        var location = 0

        while location < characterCount {
            if Task.isCancelled { return nil }

            var columns: [NSRange] = []
            for columnIndex in 0..<safeLayout.columnCount {
                let path = CGPath(rect: safeLayout.columnRect(at: columnIndex), transform: nil)
                let frame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: location, length: 0),
                    path,
                    nil
                )
                let visibleRange = CTFrameGetVisibleStringRange(frame)
                guard visibleRange.length > 0 else { break }
                let columnRange = NSRange(
                    location: visibleRange.location,
                    length: visibleRange.length
                )
                columns.append(columnRange)
                location = NSMaxRange(columnRange)
                if location >= characterCount { break }
            }

            guard let firstColumn = columns.first, let lastColumn = columns.last else {
                break
            }

            let pageStart = firstColumn.location
            let pageEnd = NSMaxRange(lastColumn)
            pageRanges.append(NSRange(location: pageStart, length: pageEnd - pageStart))
            pageColumns.append(columns)
        }

        if pageRanges.isEmpty {
            pageRanges = [NSRange(location: 0, length: characterCount)]
            pageColumns = [[NSRange(location: 0, length: characterCount)]]
        }

        return TextPagination(
            text: text,
            ranges: pageRanges,
            columnRanges: pageColumns,
            layout: safeLayout,
            style: style,
            framesetter: framesetter
        )
    }

    static func recolored(
        _ pagination: TextPagination,
        color: ReaderColor
    ) -> TextPagination {
        let framesetter = makeFramesetter(
            text: pagination.text,
            style: pagination.style,
            color: color
        )
        return pagination.replacingFramesetter(framesetter)
    }
}

private extension Array {
    /// Returns the first index for which the predicate is true, assuming it is
    /// true for a suffix of the array.
    nonisolated func partitioningIndex(where predicate: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let mid = (low + high) / 2
            if predicate(self[mid]) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }
}
