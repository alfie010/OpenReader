import Foundation
import CoreText
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct TextLayoutStyle: Hashable {
    let fontSize: CGFloat
    let lineSpacing: CGFloat

    init(fontSize: CGFloat, lineSpacingOption: ReaderLineSpacing) {
        self.fontSize = fontSize
        lineSpacing = (fontSize * lineSpacingOption.factor).rounded()
    }
}

struct TextPagination {
    let id = UUID()
    let text: String
    let ranges: [NSRange]
    let pageSize: CGSize
    let style: TextLayoutStyle
    let framesetter: CTFramesetter

    var pageCount: Int {
        max(ranges.count, 1)
    }

    var characterCount: Int {
        (text as NSString).length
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
}

enum TextPaginator {
    static func paginate(
        text: String,
        pageSize: CGSize,
        style: TextLayoutStyle,
        color: ReaderColor
    ) -> TextPagination {
        let safeSize = CGSize(
            width: max(1, pageSize.width.rounded(.down)),
            height: max(1, pageSize.height.rounded(.down))
        )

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
        let framesetter = CTFramesetterCreateWithAttributedString(attributedText)

        guard !text.isEmpty, safeSize.width > 2, safeSize.height > 2 else {
            return TextPagination(
                text: text,
                ranges: [NSRange(location: 0, length: 0)],
                pageSize: safeSize,
                style: style,
                framesetter: framesetter
            )
        }

        let path = CGPath(
            rect: CGRect(origin: .zero, size: safeSize),
            transform: nil
        )

        var ranges: [NSRange] = []
        var location = 0
        let characterCount = attributedText.length

        while location < characterCount {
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
            pageSize: safeSize,
            style: style,
            framesetter: framesetter
        )
    }
}

private extension Array {
    /// Returns the first index for which the predicate is true, assuming it is
    /// true for a suffix of the array.
    func partitioningIndex(where predicate: (Element) -> Bool) -> Int {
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
