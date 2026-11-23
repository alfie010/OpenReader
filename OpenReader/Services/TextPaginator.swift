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
    let layout: TextPageLayout
    let style: TextLayoutStyle
    let attributedText: NSAttributedString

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

    func pageAttributedText(at index: Int) -> NSAttributedString {
        let pageRange = range(at: index)
        guard pageRange.location >= 0,
              pageRange.location + pageRange.length <= attributedText.length
        else {
            return NSAttributedString()
        }
        return attributedText.attributedSubstring(from: pageRange)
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

    nonisolated func recolored(_ attributedText: NSAttributedString) -> TextPagination {
        TextPagination(
            text: text,
            ranges: ranges,
            layout: layout,
            style: style,
            attributedText: attributedText
        )
    }
}

nonisolated struct TextPaginationPreparation: @unchecked Sendable {
    let text: String
    let layout: TextPageLayout
    let style: TextLayoutStyle
    let attributedText: NSAttributedString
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
        let attributedText = makeAttributedText(text: text, style: style, color: color)
        let framesetter = CTFramesetterCreateWithAttributedString(attributedText)
        return TextPaginationPreparation(
            text: text,
            layout: layout,
            style: style,
            attributedText: attributedText,
            framesetter: framesetter
        )
    }

    static func makeAttributedText(
        text: String,
        style: TextLayoutStyle,
        color: ReaderColor
    ) -> NSAttributedString {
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
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// Runs off the main actor. Pages are always measured as a single column;
    /// the current orientation only changes how those fixed pages are drawn.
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
            columnCount: 1
        )

        guard characterCount > 0, pageSize.width > 2, pageSize.height > 2 else {
            return TextPagination(
                text: text,
                ranges: [NSRange(location: 0, length: 0)],
                layout: safeLayout,
                style: style,
                attributedText: prepared.attributedText
            )
        }

        let path = CGPath(
            rect: CGRect(origin: .zero, size: pageSize),
            transform: nil
        )

        var ranges: [NSRange] = []
        var location = 0

        while location < characterCount {
            if Task.isCancelled { return nil }

            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: location, length: 0),
                path,
                nil
            )
            let visibleRange = CTFrameGetVisibleStringRange(frame)
            guard visibleRange.length > 0 else { break }
            let range = NSRange(location: visibleRange.location, length: visibleRange.length)
            ranges.append(range)
            location = NSMaxRange(range)
        }

        if ranges.isEmpty {
            ranges = [NSRange(location: 0, length: characterCount)]
        }

        return TextPagination(
            text: text,
            ranges: ranges,
            layout: safeLayout,
            style: style,
            attributedText: prepared.attributedText
        )
    }

    static func recolored(
        _ pagination: TextPagination,
        color: ReaderColor
    ) -> TextPagination {
        let attributedText = makeAttributedText(
            text: pagination.text,
            style: pagination.style,
            color: color
        )
        return pagination.recolored(attributedText)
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
