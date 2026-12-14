import Foundation
import CoreText
import os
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
    let fillsVerticalHeight: Bool

    init(size: CGSize, columnCount: Int, gutter: CGFloat = 0, fillsVerticalHeight: Bool = false) {
        self.size = size
        self.columnCount = max(1, columnCount)
        self.gutter = max(0, gutter)
        self.fillsVerticalHeight = fillsVerticalHeight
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
    let nsText: NSString
    let ranges: [NSRange]
    let layout: TextPageLayout
    let style: TextLayoutStyle
    let font: ReaderFont
    let color: ReaderColor
    let isComplete: Bool
    private let pageAttributes: [NSAttributedString.Key: Any]

    init(
        nsText: NSString,
        ranges: [NSRange],
        layout: TextPageLayout,
        style: TextLayoutStyle,
        font: ReaderFont,
        color: ReaderColor,
        isComplete: Bool = true
    ) {
        self.nsText = nsText
        self.ranges = ranges
        self.layout = layout
        self.style = style
        self.font = font
        self.color = color
        self.isComplete = isComplete
        self.pageAttributes = TextPaginator.makeAttributes(
            style: style,
            font: font,
            color: color
        )
    }

    var pageCount: Int {
        max(ranges.count, 1)
    }

    var characterCount: Int {
        nsText.length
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
        let pageRange = range(at: index)
        guard pageRange.location >= 0,
              pageRange.location <= nsText.length,
              pageRange.location + pageRange.length <= nsText.length
        else {
            return ""
        }
        return nsText.substring(with: pageRange)
    }

    /// Builds an attributed string only for the requested page (a few hundred
    /// characters) instead of retaining a full-book NSAttributedString.
    func pageAttributedText(at index: Int) -> NSAttributedString {
        let pageString = pageText(at: index)
        guard !pageString.isEmpty else { return NSAttributedString() }
        return NSAttributedString(string: pageString, attributes: pageAttributes)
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
        guard characterCount > 0 else { return 0 }
        let pageRange = range(at: index)
        if isComplete {
            guard pageCount > 1 else { return 1 }
            if index >= pageCount - 1 { return 1 }
        } else if NSMaxRange(pageRange) >= characterCount {
            return 1
        }
        return min(max(Double(pageRange.location) / Double(characterCount), 0), 1)
    }

    func recolored(_ newColor: ReaderColor) -> TextPagination {
        TextPagination(
            nsText: nsText,
            ranges: ranges,
            layout: layout,
            style: style,
            font: font,
            color: newColor,
            isComplete: isComplete
        )
    }
}

enum TextPaginator {
    /// Threshold above which two-phase progressive pagination is used on cache miss.
    nonisolated static let progressiveThreshold = 60_000
    private nonisolated static let defaultChunkSize = 48_000
    private nonisolated static let chunkLookaheadMargin = 6_000
    private nonisolated static let newlineScanLimit = 4_000
    private nonisolated static let windowLookback = 8_000
    private nonisolated static let windowLookahead = 28_000
    /// Minimum non-whitespace characters between chapter page breaks so consecutive
    /// part + chapter headings (e.g. "第一部" followed immediately by "序") stay together.
    private nonisolated static let minimumCharsBeforeChapterBreak = 40

    nonisolated static func makeParagraphStyle(lineSpacing: CGFloat) -> NSParagraphStyle {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        paragraphStyle.lineSpacing = lineSpacing
        paragraphStyle.paragraphSpacing = 0
        paragraphStyle.hyphenationFactor = 0
        paragraphStyle.alignment = .natural
        return paragraphStyle
    }

    nonisolated static func makeAttributes(
        style: TextLayoutStyle,
        font: ReaderFont,
        color: ReaderColor?
    ) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: makeParagraphStyle(lineSpacing: style.lineSpacing)
        ]
        if let color {
            attributes[.foregroundColor] = color
        }
        return attributes
    }

    /// Splits the document into independent chapter segments so every chapter starts
    /// cleanly at the top of a new page. Consecutive bare part titles without body text
    /// between them (e.g. "第一部\n\n序") are kept in the same segment.
    nonisolated static func chapterSegments(
        totalLength: Int,
        chapters: [TextChapter],
        in nsText: NSString
    ) -> [NSRange] {
        guard totalLength > 0 else { return [] }
        guard !chapters.isEmpty else {
            return [NSRange(location: 0, length: totalLength)]
        }

        var breakOffsets: [Int] = [0]
        for chapter in chapters {
            let offset = min(max(chapter.characterOffset, 0), totalLength)
            let lastBreak = breakOffsets[breakOffsets.count - 1]
            guard offset > lastBreak else { continue }
            if hasAtLeastNonWhitespace(
                minimumCharsBeforeChapterBreak,
                in: NSRange(location: lastBreak, length: offset - lastBreak),
                of: nsText
            ) {
                breakOffsets.append(offset)
            }
        }

        var segments: [NSRange] = []
        segments.reserveCapacity(breakOffsets.count)

        for i in 0..<breakOffsets.count {
            var start = breakOffsets[i]
            var end = (i + 1 < breakOffsets.count) ? breakOffsets[i + 1] : totalLength

            // Trim leading/trailing newlines so each chapter begins flush at the top margin
            // and the previous chapter never emits an empty blank tail page.
            while start < end && isNewline(nsText.character(at: start)) {
                start += 1
            }
            while end > start && isNewline(nsText.character(at: end - 1)) {
                end -= 1
            }
            if end > start {
                segments.append(NSRange(location: start, length: end - start))
            }
        }

        if segments.isEmpty {
            return [NSRange(location: 0, length: totalLength)]
        }
        return segments
    }

    /// Instant first-paint pagination around `targetOffset` for large books on cache miss.
    /// When chapter segments exist, paginates the exact current chapter (plus neighbors)
    /// so Phase 1 pages match Phase 2 identically with zero text shift!
    nonisolated static func paginateWindow(
        nsText: NSString,
        targetOffset: Int,
        chapters: [TextChapter] = [],
        layout: TextPageLayout,
        style: TextLayoutStyle,
        font: ReaderFont,
        color: ReaderColor
    ) -> TextPagination? {
        let totalLength = nsText.length
        let safeLayout = normalizedSingleColumnLayout(from: layout)

        guard totalLength > 0, safeLayout.size.width > 2, safeLayout.size.height > 2 else {
            return TextPagination(
                nsText: nsText,
                ranges: [NSRange(location: 0, length: 0)],
                layout: safeLayout,
                style: style,
                font: font,
                color: color,
                isComplete: true
            )
        }

        let clampedTarget = min(max(targetOffset, 0), totalLength)
        let segments = chapterSegments(totalLength: totalLength, chapters: chapters, in: nsText)

        // Chapter-aligned fast first paint: paginate [current-1, current, current+1] chapters.
        if segments.count > 1 {
            let insertion = segments.partitioningIndex { $0.location > clampedTarget }
            let activeIndex = max(0, insertion - 1)
            let lo = max(0, activeIndex - 1)
            let hi = min(segments.count - 1, activeIndex + 1)
            let isComplete = (lo == 0 && hi == segments.count - 1)

            var ranges: [NSRange] = []
            for segIdx in lo...hi {
                if Task.isCancelled { return nil }
                guard let segRanges = paginateSegment(
                    nsText: nsText,
                    segment: segments[segIdx],
                    pageSize: safeLayout.size,
                    style: style,
                    font: font
                ) else {
                    return nil
                }
                ranges.append(contentsOf: segRanges)
            }

            if ranges.isEmpty {
                ranges = [segments[activeIndex]]
            }
            return TextPagination(
                nsText: nsText,
                ranges: ranges,
                layout: safeLayout,
                style: style,
                font: font,
                color: color,
                isComplete: isComplete
            )
        }

        // Unstructured TXT (no detected chapters): local paragraph window around targetOffset.
        let windowStart: Int
        if clampedTarget <= windowLookback + 4_000 {
            windowStart = 0
        } else {
            let roughStart = max(0, clampedTarget - windowLookback)
            windowStart = snapToParagraphStart(in: nsText, around: roughStart, maxBound: clampedTarget)
        }

        let roughEnd = min(totalLength, max(clampedTarget + windowLookahead, windowStart + defaultChunkSize))
        let windowEnd = snapToParagraphEnd(in: nsText, around: roughEnd, totalLength: totalLength)

        let sliceRange = NSRange(location: windowStart, length: windowEnd - windowStart)
        let slice = nsText.substring(with: sliceRange)
        let measureAttributes = makeAttributes(style: style, font: font, color: nil)
        let attributedSlice = NSAttributedString(string: slice, attributes: measureAttributes)
        let framesetter = CTFramesetterCreateWithAttributedString(attributedSlice)
        let path = CGPath(rect: CGRect(origin: .zero, size: safeLayout.size), transform: nil)

        var ranges: [NSRange] = []
        var localLocation = 0
        let sliceLength = sliceRange.length

        while localLocation < sliceLength {
            if Task.isCancelled { return nil }
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: localLocation, length: 0),
                path,
                nil
            )
            let visibleRange = CTFrameGetVisibleStringRange(frame)
            guard visibleRange.length > 0 else { break }

            let nextLocation = visibleRange.location + visibleRange.length
            if windowEnd < totalLength,
               nextLocation >= sliceLength,
               !ranges.isEmpty,
               windowStart + visibleRange.location > clampedTarget {
                break
            }

            ranges.append(
                NSRange(
                    location: windowStart + visibleRange.location,
                    length: visibleRange.length
                )
            )
            localLocation = nextLocation
        }

        if ranges.isEmpty {
            ranges = [NSRange(location: windowStart, length: sliceLength)]
        }

        let isComplete = (windowStart == 0 && windowEnd == totalLength)
        return TextPagination(
            nsText: nsText,
            ranges: ranges,
            layout: safeLayout,
            style: style,
            font: font,
            color: color,
            isComplete: isComplete
        )
    }

    /// Full-book pagination.
    /// - When chapters are detected, paginates every chapter independently across all CPU cores
    ///   so each chapter starts cleanly on a new page and full pagination runs 3-4x faster.
    /// - When no chapters exist, runs single-stream sliding-window CoreText pagination.
    nonisolated static func paginateFull(
        nsText: NSString,
        chapters: [TextChapter] = [],
        layout: TextPageLayout,
        style: TextLayoutStyle,
        font: ReaderFont,
        color: ReaderColor,
        reusablePrefixRanges: [NSRange] = []
    ) -> TextPagination? {
        let totalLength = nsText.length
        let safeLayout = normalizedSingleColumnLayout(from: layout)

        guard totalLength > 0, safeLayout.size.width > 2, safeLayout.size.height > 2 else {
            return TextPagination(
                nsText: nsText,
                ranges: [NSRange(location: 0, length: 0)],
                layout: safeLayout,
                style: style,
                font: font,
                color: color,
                isComplete: true
            )
        }

        let segments = chapterSegments(totalLength: totalLength, chapters: chapters, in: nsText)
        let pageSize = safeLayout.size

        // Multi-core parallel chapter pagination!
        if segments.count > 1 {
            let segmentCount = segments.count
            let resultsBox = ParallelSegmentResults(count: segmentCount)
            let cancelledBox = AtomicCancelFlag()

            DispatchQueue.concurrentPerform(iterations: segmentCount) { index in
                if cancelledBox.isCancelled || Task.isCancelled {
                    cancelledBox.cancel()
                    return
                }
                guard let segRanges = paginateSegment(
                    nsText: nsText,
                    segment: segments[index],
                    pageSize: pageSize,
                    style: style,
                    font: font,
                    cancelCheck: { cancelledBox.isCancelled || Task.isCancelled }
                ) else {
                    cancelledBox.cancel()
                    return
                }
                resultsBox.set(segRanges, at: index)
            }

            if cancelledBox.isCancelled || Task.isCancelled {
                return nil
            }

            let allRanges = resultsBox.flattened()
            let finalRanges = allRanges.isEmpty ? [NSRange(location: 0, length: totalLength)] : allRanges

            return TextPagination(
                nsText: nsText,
                ranges: finalRanges,
                layout: safeLayout,
                style: style,
                font: font,
                color: color,
                isComplete: true
            )
        }

        // Single continuous segment (unstructured TXT): sliding-window pagination.
        guard let ranges = paginateSegment(
            nsText: nsText,
            segment: segments[0],
            pageSize: pageSize,
            style: style,
            font: font,
            reusablePrefixRanges: reusablePrefixRanges
        ) else {
            return nil
        }

        return TextPagination(
            nsText: nsText,
            ranges: ranges.isEmpty ? [NSRange(location: 0, length: totalLength)] : ranges,
            layout: safeLayout,
            style: style,
            font: font,
            color: color,
            isComplete: true
        )
    }

    /// Paginates one independent segment `[segment.location, NSMaxRange(segment))`
    /// using sliding-window CoreText framesetters.
    private nonisolated static func paginateSegment(
        nsText: NSString,
        segment: NSRange,
        pageSize: CGSize,
        style: TextLayoutStyle,
        font: ReaderFont,
        reusablePrefixRanges: [NSRange] = [],
        cancelCheck: () -> Bool = { Task.isCancelled }
    ) -> [NSRange]? {
        let segmentStart = segment.location
        let segmentEnd = NSMaxRange(segment)
        guard segmentEnd > segmentStart else { return [] }

        let measureAttributes = makeAttributes(style: style, font: font, color: nil)
        let path = CGPath(rect: CGRect(origin: .zero, size: pageSize), transform: nil)

        var ranges: [NSRange] = []
        var location = segmentStart

        if segmentStart == 0,
           let first = reusablePrefixRanges.first,
           first.location == 0,
           reusablePrefixRanges.count > 2 {
            let safePrefix = reusablePrefixRanges.dropLast(2)
            ranges.append(contentsOf: safePrefix)
            if let lastSafe = safePrefix.last {
                location = NSMaxRange(lastSafe)
            }
        }

        var currentChunkSize = defaultChunkSize

        while location < segmentEnd {
            if cancelCheck() { return nil }

            let roughEnd = min(segmentEnd, location + currentChunkSize)
            let chunkEnd = snapToParagraphEnd(in: nsText, around: roughEnd, totalLength: segmentEnd)
            let chunkLength = chunkEnd - location
            guard chunkLength > 0 else { break }

            let isFinalChunk = chunkEnd >= segmentEnd
            let slice = nsText.substring(with: NSRange(location: location, length: chunkLength))
            let attributedSlice = NSAttributedString(string: slice, attributes: measureAttributes)
            let framesetter = CTFramesetterCreateWithAttributedString(attributedSlice)

            var localLocation = 0
            var emittedInChunk = 0

            while localLocation < chunkLength {
                if cancelCheck() { return nil }

                let frame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: localLocation, length: 0),
                    path,
                    nil
                )
                let visibleRange = CTFrameGetVisibleStringRange(frame)
                guard visibleRange.length > 0 else { break }

                let localEnd = visibleRange.location + visibleRange.length

                if !isFinalChunk {
                    if localEnd >= chunkLength {
                        break
                    }
                    if emittedInChunk > 0 && (chunkLength - localEnd) < chunkLookaheadMargin {
                        break
                    }
                }

                ranges.append(
                    NSRange(
                        location: location + visibleRange.location,
                        length: visibleRange.length
                    )
                )
                localLocation = localEnd
                emittedInChunk += 1
            }

            if emittedInChunk == 0 {
                if isFinalChunk {
                    ranges.append(NSRange(location: location, length: chunkLength))
                    location = segmentEnd
                } else {
                    currentChunkSize *= 2
                }
            } else {
                location += localLocation
                currentChunkSize = defaultChunkSize
            }
        }

        return ranges
    }

    nonisolated static func normalizedSingleColumnLayout(from layout: TextPageLayout) -> TextPageLayout {
        let pageSize = CGSize(
            width: max(1, layout.size.width.rounded(.down)),
            height: max(1, layout.size.height.rounded(.down))
        )
        return TextPageLayout(size: pageSize, columnCount: 1)
    }

    private nonisolated static func hasAtLeastNonWhitespace(
        _ minimum: Int,
        in range: NSRange,
        of nsText: NSString
    ) -> Bool {
        var count = 0
        let end = NSMaxRange(range)
        var i = range.location
        while i < end {
            let ch = nsText.character(at: i)
            if ch != 0x20 && ch != 0x0A && ch != 0x0D && ch != 0x09 && ch != 0x3000 && ch != 0x00A0 {
                count += 1
                if count >= minimum {
                    return true
                }
            }
            i += 1
        }
        return false
    }

    private nonisolated static func isNewline(_ ch: unichar) -> Bool {
        ch == 0x0A || ch == 0x0D
    }

    private nonisolated static func snapToParagraphStart(
        in nsText: NSString,
        around offset: Int,
        maxBound: Int
    ) -> Int {
        guard offset > 0 else { return 0 }
        let searchStart = max(0, offset - newlineScanLimit)
        let searchRange = NSRange(location: searchStart, length: offset - searchStart)
        let found = nsText.range(of: "\n", options: .backwards, range: searchRange)
        if found.location != NSNotFound {
            let candidate = NSMaxRange(found)
            if candidate <= maxBound {
                return candidate
            }
        }
        return offset
    }

    private nonisolated static func snapToParagraphEnd(
        in nsText: NSString,
        around offset: Int,
        totalLength: Int
    ) -> Int {
        guard offset < totalLength else { return totalLength }
        let scanLength = min(newlineScanLimit, totalLength - offset)
        let searchRange = NSRange(location: offset, length: scanLength)
        let found = nsText.range(of: "\n", options: [], range: searchRange)
        if found.location != NSNotFound {
            return NSMaxRange(found)
        }
        return offset
    }
}

private nonisolated final class ParallelSegmentResults: Sendable {
    private let state: OSAllocatedUnfairLock<[[NSRange]]>

    init(count: Int) {
        state = OSAllocatedUnfairLock(initialState: Array(repeating: [], count: count))
    }

    func set(_ ranges: [NSRange], at index: Int) {
        state.withLock { storage in
            storage[index] = ranges
        }
    }

    func flattened() -> [NSRange] {
        state.withLock { storage in
            let total = storage.reduce(0) { $0 + $1.count }
            var result: [NSRange] = []
            result.reserveCapacity(total)
            for segRanges in storage {
                result.append(contentsOf: segRanges)
            }
            return result
        }
    }
}

private nonisolated final class AtomicCancelFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isCancelled: Bool {
        state.withLock { $0 }
    }

    func cancel() {
        state.withLock { $0 = true }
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
