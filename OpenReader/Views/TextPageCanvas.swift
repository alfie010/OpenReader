import SwiftUI
import CoreText

struct TextPageCanvas: View {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout
    let annotations: [TextAnnotation]
    let activeSelection: TextRange?
    let focusedAnnotationID: UUID?
    let isDarkTheme: Bool
    let accentColor: ReaderColor

    var body: some View {
        #if os(macOS)
        MacTextCanvas(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pagination.pageText(at: pageIndex))
        #else
        PhoneTextCanvas(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pagination.pageText(at: pageIndex))
        #endif
    }
}

// MARK: - TXT Handwriting Split-Column Coordinate Map

struct TXTPageHandwritingMap: Equatable {
    let canonicalSize: CGSize
    let splitY: CGFloat
    let isSplitTwoColumn: Bool
    let spineScreenX: CGFloat
    let topToScreen: CGAffineTransform
    let bottomToScreen: CGAffineTransform
    let inkScale: CGFloat

    /// Converts a canonical `[0..1000, 0..1000]` normalized point into screen coordinates.
    func screenPoint(fromNormalized normPoint: CGPoint) -> CGPoint {
        let canon = CGPoint(
            x: normPoint.x / TXTCanvasMetrics.canonicalSize.width * canonicalSize.width,
            y: normPoint.y / TXTCanvasMetrics.canonicalSize.height * canonicalSize.height
        )
        let transform = (!isSplitTwoColumn || canon.y < splitY) ? topToScreen : bottomToScreen
        return canon.applying(transform)
    }

    /// Converts a screen point into canonical `[0..1000, 0..1000]` normalized coordinates.
    func normalizedPoint(fromScreen screenPoint: CGPoint) -> CGPoint {
        guard canonicalSize.width > 1, canonicalSize.height > 1 else { return .zero }
        let useBottom = isSplitTwoColumn && screenPoint.x >= spineScreenX
        let transform = useBottom ? bottomToScreen : topToScreen
        let canon = screenPoint.applying(transform.inverted())
        return CGPoint(
            x: canon.x / canonicalSize.width * TXTCanvasMetrics.canonicalSize.width,
            y: canon.y / canonicalSize.height * TXTCanvasMetrics.canonicalSize.height
        )
    }

    /// Affine transform from stored normalized `[0..1000, 0..1000]` space to screen coordinates
    /// for strokes belonging to the top half (`isBottom == false`) or bottom half (`isBottom == true`).
    func normalizedToScreenTransform(isBottom: Bool) -> CGAffineTransform {
        let normToCanon = CGAffineTransform(
            scaleX: canonicalSize.width / TXTCanvasMetrics.canonicalSize.width,
            y: canonicalSize.height / TXTCanvasMetrics.canonicalSize.height
        )
        let canonToScreen = (isSplitTwoColumn && isBottom) ? bottomToScreen : topToScreen
        return normToCanon.concatenating(canonToScreen)
    }

    /// Affine transform from screen coordinates to stored normalized `[0..1000, 0..1000]` space.
    func screenToNormalizedTransform(isRightColumn: Bool) -> CGAffineTransform {
        guard canonicalSize.width > 1, canonicalSize.height > 1 else { return .identity }
        let screenToCanon = (isSplitTwoColumn && isRightColumn) ? bottomToScreen.inverted() : topToScreen.inverted()
        let canonToNorm = CGAffineTransform(
            scaleX: TXTCanvasMetrics.canonicalSize.width / canonicalSize.width,
            y: TXTCanvasMetrics.canonicalSize.height / canonicalSize.height
        )
        return screenToCanon.concatenating(canonToNorm)
    }

    var splitNormalizedY: CGFloat {
        guard canonicalSize.height > 1 else { return TXTCanvasMetrics.canonicalSize.height * 0.5 }
        return (splitY / canonicalSize.height) * TXTCanvasMetrics.canonicalSize.height
    }
}

// MARK: - CoreText Page Geometry (Shared by Drawing, Hit-Testing & Selection)

@MainActor
final class CoreTextPageGeometry {
    struct LineSnapshot {
        let line: CTLine
        let drawOriginX: CGFloat
        let baselineY: CGFloat
        let glyphScale: CGFloat
        let ascent: CGFloat
        let descent: CGFloat
        let localRange: NSRange
        let trimmedLocalEnd: Int
        let viewRect: CGRect
    }

    struct ColumnSnapshot {
        let rect: CGRect
        let lines: [LineSnapshot]
    }

    let pageRange: NSRange
    let pageSize: CGSize
    let canonicalSize: CGSize
    let splitY: CGFloat
    let isSplitTwoColumn: Bool
    let localSpineX: CGFloat
    let localTopTransform: CGAffineTransform
    let localBottomTransform: CGAffineTransform
    let inkScale: CGFloat
    let columns: [ColumnSnapshot]

    private init(
        pageRange: NSRange,
        pageSize: CGSize,
        canonicalSize: CGSize,
        splitY: CGFloat,
        isSplitTwoColumn: Bool,
        localSpineX: CGFloat,
        localTopTransform: CGAffineTransform,
        localBottomTransform: CGAffineTransform,
        inkScale: CGFloat,
        columns: [ColumnSnapshot]
    ) {
        self.pageRange = pageRange
        self.pageSize = pageSize
        self.canonicalSize = canonicalSize
        self.splitY = splitY
        self.isSplitTwoColumn = isSplitTwoColumn
        self.localSpineX = localSpineX
        self.localTopTransform = localTopTransform
        self.localBottomTransform = localBottomTransform
        self.inkScale = inkScale
        self.columns = columns
    }

    func handwritingMap(canvasOrigin: CGPoint) -> TXTPageHandwritingMap {
        let shift = CGAffineTransform(translationX: canvasOrigin.x, y: canvasOrigin.y)
        return TXTPageHandwritingMap(
            canonicalSize: canonicalSize,
            splitY: splitY,
            isSplitTwoColumn: isSplitTwoColumn,
            spineScreenX: canvasOrigin.x + localSpineX,
            topToScreen: localTopTransform.concatenating(shift),
            bottomToScreen: localBottomTransform.concatenating(shift),
            inkScale: inkScale
        )
    }

    private struct CacheKey: Hashable {
        let paginationID: UUID
        let pageIndex: Int
        let renderLayout: TextPageLayout
    }

    private static var cacheOrder: [CacheKey] = []
    private static var cacheMap: [CacheKey: CoreTextPageGeometry] = [:]
    private static let maxCachedPages = 12

    static func geometry(
        for pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout
    ) -> CoreTextPageGeometry {
        let key = CacheKey(
            paginationID: pagination.id,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        if let existing = cacheMap[key] {
            return existing
        }

        let built = build(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        cacheMap[key] = built
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        if cacheOrder.count > maxCachedPages {
            let evicted = cacheOrder.removeFirst()
            cacheMap.removeValue(forKey: evicted)
        }
        return built
    }

    private struct CanonicalLine {
        let line: CTLine
        let originX: CGFloat
        let topY: CGFloat
        let rawAscent: CGFloat
        let rawDescent: CGFloat
        let rawWidth: CGFloat
        let localRange: NSRange
        let trimmedLocalEnd: Int
    }

    private static func build(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout
    ) -> CoreTextPageGeometry {
        let pageRange = pagination.range(at: pageIndex)
        let pageText = pagination.pageAttributedText(at: pageIndex)
        let canonicalSize = CGSize(
            width: max(1, pagination.layout.size.width),
            height: max(1, pagination.layout.size.height)
        )

        guard pageText.length > 0 else {
            return emptyGeometry(pageRange: pageRange, pageSize: renderLayout.size, canonicalSize: canonicalSize, renderLayout: renderLayout)
        }

        // 1. Lay out the page ONCE in its fixed canonical single-column box `(W₀, H₀)`
        // so every line has the EXACT same characters and line breaks in portrait & landscape.
        let nsPageText = pageText.string as NSString
        let framesetter = CTFramesetterCreateWithAttributedString(pageText)
        let canonicalRect = CGRect(origin: .zero, size: canonicalSize)
        let frame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: 0, length: pageText.length),
            CGPath(rect: canonicalRect, transform: nil),
            nil
        )

        let cfLines = CTFrameGetLines(frame) as NSArray
        let lineCount = cfLines.count
        var origins = [CGPoint](repeating: .zero, count: lineCount)
        if lineCount > 0 {
            CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        }

        var canonicalLines: [CanonicalLine] = []
        canonicalLines.reserveCapacity(lineCount)

        for i in 0..<lineCount {
            let line = cfLines[i] as! CTLine
            let origin = origins[i]
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

            let cfRange = CTLineGetStringRange(line)
            let localRange = NSRange(location: cfRange.location, length: cfRange.length)
            var trimmedEnd = NSMaxRange(localRange)
            while trimmedEnd > localRange.location {
                let ch = nsPageText.character(at: trimmedEnd - 1)
                if ch == 0x0A || ch == 0x0D {
                    trimmedEnd -= 1
                } else {
                    break
                }
            }

            let topY = canonicalSize.height - (origin.y + ascent)
            canonicalLines.append(
                CanonicalLine(
                    line: line,
                    originX: origin.x,
                    topY: topY,
                    rawAscent: ascent,
                    rawDescent: descent,
                    rawWidth: max(0, lineWidth),
                    localRange: localRange,
                    trimmedLocalEnd: trimmedEnd
                )
            )
        }

        guard !canonicalLines.isEmpty else {
            return emptyGeometry(pageRange: pageRange, pageSize: renderLayout.size, canonicalSize: canonicalSize, renderLayout: renderLayout)
        }

        // Compute the midpoint line cut separating top half -> left column and bottom half -> right column.
        let splitLineIndex = (canonicalLines.count + 1) / 2
        let splitY: CGFloat = {
            if splitLineIndex > 0, splitLineIndex < canonicalLines.count {
                let lastTopBottom = canonicalLines[splitLineIndex - 1].topY
                    + canonicalLines[splitLineIndex - 1].rawAscent
                    + canonicalLines[splitLineIndex - 1].rawDescent
                let firstBotTop = canonicalLines[splitLineIndex].topY
                return (lastTopBottom + firstBotTop) * 0.5
            }
            return canonicalSize.height * 0.5
        }()

        // 2. Project canonical lines into either 1-column portrait or 2-column landscape.
        if renderLayout.columnCount >= 2 {
            let col0 = renderLayout.columnRect(at: 0)
            let col1 = renderLayout.columnRect(at: 1)
            let colW = max(1, col0.width)
            let colH = max(1, col0.height)

            let topHalfH = max(1, splitY)
            let lastLineBottom: CGFloat = {
                if let last = canonicalLines.last {
                    return max(splitY + 1, last.topY + last.rawAscent + last.rawDescent)
                }
                return canonicalSize.height
            }()
            let bottomHalfH = max(1, max(canonicalSize.height, lastLineBottom) - splitY)
            let maxHalfH = max(topHalfH, bottomHalfH)

            // Uniform horizontal scale so every line fits edge-to-edge in `colW` without re-wrapping.
            let rawSX = colW / canonicalSize.width
            // Generous vertical line-spacing scale so columns fill landscape height comfortably
            // with larger readable text and breathing room without distorting glyph proportions.
            let maxFitSY = colH / maxHalfH
            let sX = min(rawSX, maxFitSY)
            let sY = min(maxFitSY, sX * 1.55)
            let colTopOffset = max(0, (colH - maxHalfH * sY) * 0.45)

            var leftSnapshots: [LineSnapshot] = []
            var rightSnapshots: [LineSnapshot] = []
            leftSnapshots.reserveCapacity(splitLineIndex)
            rightSnapshots.reserveCapacity(max(0, canonicalLines.count - splitLineIndex))

            for (idx, item) in canonicalLines.enumerated() {
                let isRight = idx >= splitLineIndex
                let colOriginX = isRight ? col1.minX : col0.minX
                let drawOriginX = colOriginX + item.originX * sX
                let drawTopY = colTopOffset + (isRight ? (item.topY - splitY) : item.topY) * sY
                let scaledAscent = item.rawAscent * sX
                let scaledDescent = item.rawDescent * sX
                let baselineY = drawTopY + scaledAscent
                let viewRect = CGRect(
                    x: drawOriginX,
                    y: drawTopY,
                    width: item.rawWidth * sX,
                    height: max(1, scaledAscent + scaledDescent)
                )
                let snap = LineSnapshot(
                    line: item.line,
                    drawOriginX: drawOriginX,
                    baselineY: baselineY,
                    glyphScale: sX,
                    ascent: scaledAscent,
                    descent: scaledDescent,
                    localRange: item.localRange,
                    trimmedLocalEnd: item.trimmedLocalEnd,
                    viewRect: viewRect
                )
                if isRight {
                    rightSnapshots.append(snap)
                } else {
                    leftSnapshots.append(snap)
                }
            }

            let topTransform = CGAffineTransform(scaleX: sX, y: sY)
                .concatenating(CGAffineTransform(translationX: col0.minX, y: colTopOffset))
            let bottomTransform = CGAffineTransform(translationX: 0, y: -splitY)
                .concatenating(CGAffineTransform(scaleX: sX, y: sY))
                .concatenating(CGAffineTransform(translationX: col1.minX, y: colTopOffset))

            let spineX = col0.maxX + renderLayout.gutter * 0.5
            return CoreTextPageGeometry(
                pageRange: pageRange,
                pageSize: renderLayout.size,
                canonicalSize: canonicalSize,
                splitY: splitY,
                isSplitTwoColumn: true,
                localSpineX: spineX,
                localTopTransform: topTransform,
                localBottomTransform: bottomTransform,
                inkScale: sX,
                columns: [
                    ColumnSnapshot(rect: col0, lines: leftSnapshots),
                    ColumnSnapshot(rect: col1, lines: rightSnapshots)
                ]
            )
        } else if renderLayout.fillsVerticalHeight {
            let lastLineBottom: CGFloat = {
                if let last = canonicalLines.last {
                    return max(canonicalSize.height, last.topY + last.rawAscent + last.rawDescent)
                }
                return canonicalSize.height
            }()
            let contentH = max(1, lastLineBottom)
            let rawSX = renderLayout.size.width / canonicalSize.width
            let maxFitSY = renderLayout.size.height / contentH
            let sX = min(rawSX, maxFitSY)
            let sY = min(maxFitSY, sX * 1.55)
            let offsetX = max(0, (renderLayout.size.width - canonicalSize.width * sX) * 0.5)
            let offsetY = max(0, (renderLayout.size.height - contentH * sY) * 0.45)

            var snapshots: [LineSnapshot] = []
            snapshots.reserveCapacity(canonicalLines.count)
            for item in canonicalLines {
                let drawOriginX = offsetX + item.originX * sX
                let drawTopY = offsetY + item.topY * sY
                let scaledAscent = item.rawAscent * sX
                let scaledDescent = item.rawDescent * sX
                let baselineY = drawTopY + scaledAscent
                let viewRect = CGRect(
                    x: drawOriginX,
                    y: drawTopY,
                    width: item.rawWidth * sX,
                    height: max(1, scaledAscent + scaledDescent)
                )
                snapshots.append(
                    LineSnapshot(
                        line: item.line,
                        drawOriginX: drawOriginX,
                        baselineY: baselineY,
                        glyphScale: sX,
                        ascent: scaledAscent,
                        descent: scaledDescent,
                        localRange: item.localRange,
                        trimmedLocalEnd: item.trimmedLocalEnd,
                        viewRect: viewRect
                    )
                )
            }

            let transform = CGAffineTransform(scaleX: sX, y: sY)
                .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
            let colRect = CGRect(origin: .zero, size: renderLayout.size)
            return CoreTextPageGeometry(
                pageRange: pageRange,
                pageSize: renderLayout.size,
                canonicalSize: canonicalSize,
                splitY: splitY,
                isSplitTwoColumn: false,
                localSpineX: renderLayout.size.width * 0.5,
                localTopTransform: transform,
                localBottomTransform: transform,
                inkScale: sX,
                columns: [ColumnSnapshot(rect: colRect, lines: snapshots)]
            )
        } else {
            let s = min(
                1.0,
                min(renderLayout.size.width / canonicalSize.width, renderLayout.size.height / canonicalSize.height)
            )
            let offsetX = max(0, (renderLayout.size.width - canonicalSize.width * s) * 0.5)
            let offsetY: CGFloat = 0

            var snapshots: [LineSnapshot] = []
            snapshots.reserveCapacity(canonicalLines.count)
            for item in canonicalLines {
                let drawOriginX = offsetX + item.originX * s
                let drawTopY = offsetY + item.topY * s
                let scaledAscent = item.rawAscent * s
                let scaledDescent = item.rawDescent * s
                let baselineY = drawTopY + scaledAscent
                let viewRect = CGRect(
                    x: drawOriginX,
                    y: drawTopY,
                    width: item.rawWidth * s,
                    height: max(1, scaledAscent + scaledDescent)
                )
                snapshots.append(
                    LineSnapshot(
                        line: item.line,
                        drawOriginX: drawOriginX,
                        baselineY: baselineY,
                        glyphScale: s,
                        ascent: scaledAscent,
                        descent: scaledDescent,
                        localRange: item.localRange,
                        trimmedLocalEnd: item.trimmedLocalEnd,
                        viewRect: viewRect
                    )
                )
            }

            let transform = CGAffineTransform(scaleX: s, y: s)
                .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
            let colRect = CGRect(origin: .zero, size: renderLayout.size)
            return CoreTextPageGeometry(
                pageRange: pageRange,
                pageSize: renderLayout.size,
                canonicalSize: canonicalSize,
                splitY: splitY,
                isSplitTwoColumn: false,
                localSpineX: renderLayout.size.width * 0.5,
                localTopTransform: transform,
                localBottomTransform: transform,
                inkScale: s,
                columns: [ColumnSnapshot(rect: colRect, lines: snapshots)]
            )
        }
    }

    private static func emptyGeometry(
        pageRange: NSRange,
        pageSize: CGSize,
        canonicalSize: CGSize,
        renderLayout: TextPageLayout
    ) -> CoreTextPageGeometry {
        CoreTextPageGeometry(
            pageRange: pageRange,
            pageSize: pageSize,
            canonicalSize: canonicalSize,
            splitY: canonicalSize.height * 0.5,
            isSplitTwoColumn: renderLayout.columnCount >= 2,
            localSpineX: pageSize.width * 0.5,
            localTopTransform: .identity,
            localBottomTransform: .identity,
            inkScale: 1.0,
            columns: []
        )
    }

    /// Returns ordered visual line rects (in flipped top-left page coordinates)
    /// for a global UTF-16 range intersecting this page.
    func viewRects(for globalRange: TextRange) -> [CGRect] {
        guard let globalIntersection = globalRange.intersection(pageRange) else {
            return []
        }
        let localStart = globalIntersection.location - pageRange.location
        let localEnd = localStart + globalIntersection.length
        guard localEnd > localStart else { return [] }

        var rects: [CGRect] = []
        for column in columns {
            for line in column.lines {
                let lineStart = line.localRange.location
                let lineEnd = line.trimmedLocalEnd
                guard lineEnd > lineStart else { continue }
                if localEnd <= lineStart || localStart >= lineEnd { continue }

                let clampedStart = max(localStart, lineStart)
                let clampedEnd = min(localEnd, lineEnd)
                guard clampedEnd > clampedStart else { continue }

                let startOffset = CTLineGetOffsetForStringIndex(line.line, clampedStart, nil) * line.glyphScale
                let endOffset = CTLineGetOffsetForStringIndex(line.line, clampedEnd, nil) * line.glyphScale
                let minX = line.drawOriginX + min(startOffset, endOffset)
                let maxX = line.drawOriginX + max(startOffset, endOffset)
                let width = maxX - minX
                guard width > 0.5 else { continue }

                let rect = CGRect(
                    x: minX,
                    y: line.viewRect.minY,
                    width: width,
                    height: line.viewRect.height
                )
                rects.append(rect)
            }
        }
        return rects
    }

    /// Maps a point in flipped top-left page coordinates to a global UTF-16 character offset.
    func characterOffset(at viewPoint: CGPoint, strict: Bool) -> Int? {
        guard !columns.isEmpty else { return nil }

        let targetColumn: ColumnSnapshot
        if let containing = columns.first(where: { $0.rect.insetBy(dx: -8, dy: -8).contains(viewPoint) }) {
            targetColumn = containing
        } else if strict {
            return nil
        } else {
            targetColumn = columns.min(by: {
                abs(viewPoint.x - $0.rect.midX) < abs(viewPoint.x - $1.rect.midX)
            })!
        }

        guard !targetColumn.lines.isEmpty else { return nil }

        let targetLine: LineSnapshot
        if let hit = targetColumn.lines.first(where: {
            viewPoint.y >= $0.viewRect.minY - 6 && viewPoint.y <= $0.viewRect.maxY + 6
        }) {
            if strict {
                guard hit.trimmedLocalEnd > hit.localRange.location,
                      viewPoint.x >= hit.viewRect.minX - 6,
                      viewPoint.x <= hit.viewRect.maxX + 6
                else {
                    return nil
                }
            }
            targetLine = hit
        } else if strict {
            return nil
        } else if viewPoint.y < targetColumn.lines.first!.viewRect.minY {
            targetLine = targetColumn.lines.first!
        } else if viewPoint.y > targetColumn.lines.last!.viewRect.maxY {
            targetLine = targetColumn.lines.last!
        } else {
            targetLine = targetColumn.lines.min(by: {
                abs(viewPoint.y - $0.viewRect.midY) < abs(viewPoint.y - $1.viewRect.midY)
            })!
        }

        let localX = (viewPoint.x - targetLine.drawOriginX) / max(targetLine.glyphScale, 0.01)
        let rawIndex = CTLineGetStringIndexForPosition(targetLine.line, CGPoint(x: localX, y: 0))
        let localIndex: Int
        if rawIndex == kCFNotFound {
            localIndex = localX <= 0 ? targetLine.localRange.location : targetLine.trimmedLocalEnd
        } else {
            localIndex = min(max(rawIndex, targetLine.localRange.location), targetLine.trimmedLocalEnd)
        }
        return pageRange.location + localIndex
    }

    /// Returns the full visual line range containing `viewPoint` when clicked strictly over text.
    func lineRange(at viewPoint: CGPoint) -> TextRange? {
        for column in columns {
            guard column.rect.insetBy(dx: -8, dy: -8).contains(viewPoint) else { continue }
            for line in column.lines {
                guard line.trimmedLocalEnd > line.localRange.location,
                      viewPoint.y >= line.viewRect.minY - 6,
                      viewPoint.y <= line.viewRect.maxY + 6,
                      viewPoint.x >= line.viewRect.minX - 6,
                      viewPoint.x <= line.viewRect.maxX + 6
                else {
                    continue
                }
                let start = pageRange.location + line.localRange.location
                let length = line.trimmedLocalEnd - line.localRange.location
                guard length > 0 else { return nil }
                return TextRange(location: start, length: length)
            }
        }
        return nil
    }

    /// Expands a tapped character offset to a smart word/phrase range within this page.
    func wordRange(containing globalOffset: Int, in nsText: NSString) -> TextRange? {
        guard pageRange.length > 0 else { return nil }
        let pageStart = pageRange.location
        let pageEnd = NSMaxRange(pageRange)
        let clamped = min(max(globalOffset, pageStart), pageEnd - 1)

        let searchStart = max(pageStart, clamped - 64)
        let searchEnd = min(pageEnd, clamped + 64)
        let searchRange = NSRange(location: searchStart, length: searchEnd - searchStart)

        var matched: NSRange?
        nsText.enumerateSubstrings(in: searchRange, options: [.byWords, .substringNotRequired]) { _, substringRange, _, stop in
            if clamped >= substringRange.location && clamped < NSMaxRange(substringRange) {
                matched = substringRange
                stop.pointee = true
            } else if substringRange.location > clamped {
                stop.pointee = true
            }
        }

        if let matched, matched.length > 0 {
            let start = max(pageStart, matched.location)
            let end = min(pageEnd, NSMaxRange(matched))
            if end > start {
                return TextRange(location: start, length: end - start)
            }
        }

        // Fallback: select the tapped non-whitespace character (or nearest character).
        var fallbackStart = clamped
        while fallbackStart < pageEnd {
            let ch = nsText.character(at: fallbackStart)
            if ch != 0x20 && ch != 0x0A && ch != 0x0D && ch != 0x09 {
                break
            }
            fallbackStart += 1
        }
        if fallbackStart >= pageEnd {
            fallbackStart = clamped
        }
        let fallbackRange = nsText.rangeOfComposedCharacterSequence(at: fallbackStart)
        let start = max(pageStart, fallbackRange.location)
        let end = min(pageEnd, NSMaxRange(fallbackRange))
        guard end > start else { return nil }
        return TextRange(location: start, length: end - start)
    }

    /// Finds the most specific annotation whose visual rects hit `viewPoint`.
    func hitTestAnnotation(at viewPoint: CGPoint, annotations: [TextAnnotation]) -> TextAnnotation? {
        var best: TextAnnotation?
        for annotation in annotations {
            let rects = viewRects(for: annotation.range)
            if rects.contains(where: { $0.insetBy(dx: -5, dy: -5).contains(viewPoint) }) {
                if let current = best {
                    if annotation.range.length < current.range.length {
                        best = annotation
                    }
                } else {
                    best = annotation
                }
            }
        }
        return best
    }

    // MARK: - Fitted Column Layout

    private static func fittedColumnFrames(
        for pageText: NSAttributedString,
        in layout: TextPageLayout
    ) -> [CTFrame] {
        let baseParagraphStyle = pageText.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle
        let baseSpacing = baseParagraphStyle?.lineSpacing ?? 0

        var fallback: [CTFrame]?
        let attempts = max(1, Int(ceil(baseSpacing)) + 1)

        for attempt in 0..<attempts {
            var candidate = pageText
            let spacing = max(0, baseSpacing - CGFloat(attempt))

            if attempt > 0 {
                guard let paragraphStyle = baseParagraphStyle?.mutableCopy() as? NSMutableParagraphStyle
                else { break }
                paragraphStyle.lineSpacing = spacing

                let mutable = NSMutableAttributedString(attributedString: pageText)
                mutable.addAttribute(
                    .paragraphStyle,
                    value: paragraphStyle,
                    range: NSRange(location: 0, length: mutable.length)
                )
                candidate = mutable
            }

            let framesetter = CTFramesetterCreateWithAttributedString(candidate)
            let (frames, coveredLength) = buildColumnFrames(
                for: framesetter,
                textLength: candidate.length,
                in: layout
            )

            if fallback == nil {
                fallback = frames
            }

            if coveredLength >= candidate.length || spacing == 0 {
                return frames
            }
        }

        return fallback ?? []
    }

    private static func buildColumnFrames(
        for framesetter: CTFramesetter,
        textLength: Int,
        in layout: TextPageLayout
    ) -> ([CTFrame], Int) {
        var frames: [CTFrame] = []
        frames.reserveCapacity(layout.columnCount)
        var location = 0

        for columnIndex in 0..<layout.columnCount {
            guard location < textLength else { break }
            let path = CGPath(
                rect: layout.columnRect(at: columnIndex),
                transform: nil
            )
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: location, length: 0),
                path,
                nil
            )
            let visibleRange = CTFrameGetVisibleStringRange(frame)
            guard visibleRange.length > 0 else { break }
            frames.append(frame)
            location = min(textLength, visibleRange.location + visibleRange.length)
        }

        return (frames, location)
    }
}

// MARK: - CoreText Page Drawing

@MainActor
enum CoreTextPageDrawing {
    static func draw(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout,
        annotations: [TextAnnotation],
        activeSelection: TextRange?,
        focusedAnnotationID: UUID?,
        isDarkTheme: Bool,
        accentColor: ReaderColor,
        in context: CGContext
    ) {
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        guard !geometry.columns.isEmpty else { return }

        // 1. Draw saved annotations in flipped top-left view coordinates.
        for annotation in annotations {
            let rects = geometry.viewRects(for: annotation.range)
            guard !rects.isEmpty else { continue }
            let isFocused = (annotation.id == focusedAnnotationID)

            switch annotation.style {
            case .highlight:
                context.setFillColor(annotation.color.highlightCGColor(isDarkTheme: isDarkTheme))
                for rect in rects {
                    let padded = rect.insetBy(dx: -1.5, dy: -1.0)
                    let path = CGPath(roundedRect: padded, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
                    context.addPath(path)
                    context.fillPath()
                }
                if isFocused {
                    context.setStrokeColor(annotation.color.underlineCGColor(isDarkTheme: isDarkTheme))
                    context.setLineWidth(1.2)
                    for rect in rects {
                        let padded = rect.insetBy(dx: -1.5, dy: -1.0)
                        let path = CGPath(roundedRect: padded, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
                        context.addPath(path)
                        context.strokePath()
                    }
                }
            case .underline:
                if isFocused {
                    context.setFillColor(annotation.color.highlightCGColor(isDarkTheme: isDarkTheme))
                    for rect in rects {
                        let padded = rect.insetBy(dx: -1.0, dy: -0.5)
                        let path = CGPath(roundedRect: padded, cornerWidth: 3, cornerHeight: 3, transform: nil)
                        context.addPath(path)
                        context.fillPath()
                    }
                }
                context.setStrokeColor(annotation.color.underlineCGColor(isDarkTheme: isDarkTheme))
                context.setLineWidth(1.8)
                context.setLineCap(.round)
                for rect in rects {
                    let y = rect.maxY + 1.2
                    context.move(to: CGPoint(x: rect.minX, y: y))
                    context.addLine(to: CGPoint(x: rect.maxX, y: y))
                    context.strokePath()
                }
            }

            // Draw a subtle dot indicator at the end of passages that have a note.
            if annotation.hasNote, let lastRect = rects.last {
                let dotRadius: CGFloat = 2.6
                let dotCenter = CGPoint(
                    x: min(renderLayout.size.width - dotRadius, lastRect.maxX + 3.5),
                    y: lastRect.minY + 3.5
                )
                let dotRect = CGRect(
                    x: dotCenter.x - dotRadius,
                    y: dotCenter.y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )
                context.setFillColor(annotation.color.underlineCGColor(isDarkTheme: isDarkTheme))
                context.fillEllipse(in: dotRect)
            }
        }

        // 2. Draw active text selection overlay.
        if let activeSelection {
            let selectionRects = geometry.viewRects(for: activeSelection)
            if !selectionRects.isEmpty {
                let fillCG = accentColor.withAlphaComponent(isDarkTheme ? 0.30 : 0.22).cgColor
                context.setFillColor(fillCG)
                for rect in selectionRects {
                    let padded = rect.insetBy(dx: -1.0, dy: -1.0)
                    let path = CGPath(roundedRect: padded, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                    context.addPath(path)
                    context.fillPath()
                }
            }
        }

        // 3. Draw crisp CoreText glyphs line-by-line (preserving identical line breaks
        // and uniform aspect-true glyphs in both portrait and split two-column landscape).
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: renderLayout.size.height)
        context.scaleBy(x: 1, y: -1)

        for column in geometry.columns {
            for line in column.lines {
                let unflippedBaselineY = renderLayout.size.height - line.baselineY
                context.saveGState()
                context.translateBy(x: line.drawOriginX, y: unflippedBaselineY)
                if abs(line.glyphScale - 1.0) > 0.0005 {
                    context.scaleBy(x: line.glyphScale, y: line.glyphScale)
                }
                context.textPosition = .zero
                CTLineDraw(line.line, context)
                context.restoreGState()
            }
        }

        context.restoreGState()
    }
}

// MARK: - Platform Canvas Views

#if os(macOS)
private struct MacTextCanvas: NSViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout
    let annotations: [TextAnnotation]
    let activeSelection: TextRange?
    let focusedAnnotationID: UUID?
    let isDarkTheme: Bool
    let accentColor: ReaderColor

    func makeNSView(context: Context) -> PageTextNSView {
        let view = PageTextNSView(frame: .zero)
        view.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
        return view
    }

    func updateNSView(_ nsView: PageTextNSView, context: Context) {
        nsView.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
    }
}

private final class PageTextNSView: NSView {
    private var pagination: TextPagination?
    private var pageIndex = 0
    private var renderLayout: TextPageLayout?
    private var paginationID: UUID?
    private var annotations: [TextAnnotation] = []
    private var activeSelection: TextRange?
    private var focusedAnnotationID: UUID?
    private var isDarkTheme = false
    private var accentColor: ReaderColor = .controlAccentColor

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout,
        annotations: [TextAnnotation],
        activeSelection: TextRange?,
        focusedAnnotationID: UUID?,
        isDarkTheme: Bool,
        accentColor: ReaderColor
    ) {
        if paginationID == pagination.id,
           self.pageIndex == pageIndex,
           self.renderLayout == renderLayout,
           self.annotations == annotations,
           self.activeSelection == activeSelection,
           self.focusedAnnotationID == focusedAnnotationID,
           self.isDarkTheme == isDarkTheme {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        self.renderLayout = renderLayout
        self.annotations = annotations
        self.activeSelection = activeSelection
        self.focusedAnnotationID = focusedAnnotationID
        self.isDarkTheme = isDarkTheme
        self.accentColor = accentColor
        paginationID = pagination.id
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let pagination,
              let renderLayout,
              let context = NSGraphicsContext.current?.cgContext
        else {
            return
        }
        CoreTextPageDrawing.draw(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor,
            in: context
        )
    }
}
#else
private struct PhoneTextCanvas: UIViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout
    let annotations: [TextAnnotation]
    let activeSelection: TextRange?
    let focusedAnnotationID: UUID?
    let isDarkTheme: Bool
    let accentColor: ReaderColor

    func makeUIView(context: Context) -> PageTextUIView {
        let view = PageTextUIView(frame: .zero)
        view.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
        return view
    }

    func updateUIView(_ uiView: PageTextUIView, context: Context) {
        uiView.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor
        )
    }
}

private final class PageTextUIView: UIView {
    private var pagination: TextPagination?
    private var pageIndex = 0
    private var renderLayout: TextPageLayout?
    private var paginationID: UUID?
    private var annotations: [TextAnnotation] = []
    private var activeSelection: TextRange?
    private var focusedAnnotationID: UUID?
    private var isDarkTheme = false
    private var accentColor: ReaderColor = .tintColor

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout,
        annotations: [TextAnnotation],
        activeSelection: TextRange?,
        focusedAnnotationID: UUID?,
        isDarkTheme: Bool,
        accentColor: ReaderColor
    ) {
        if paginationID == pagination.id,
           self.pageIndex == pageIndex,
           self.renderLayout == renderLayout,
           self.annotations == annotations,
           self.activeSelection == activeSelection,
           self.focusedAnnotationID == focusedAnnotationID,
           self.isDarkTheme == isDarkTheme {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        self.renderLayout = renderLayout
        self.annotations = annotations
        self.activeSelection = activeSelection
        self.focusedAnnotationID = focusedAnnotationID
        self.isDarkTheme = isDarkTheme
        self.accentColor = accentColor
        paginationID = pagination.id
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let pagination,
              let renderLayout,
              let context = UIGraphicsGetCurrentContext()
        else {
            return
        }
        CoreTextPageDrawing.draw(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout,
            annotations: annotations,
            activeSelection: activeSelection,
            focusedAnnotationID: focusedAnnotationID,
            isDarkTheme: isDarkTheme,
            accentColor: accentColor,
            in: context
        )
    }
}
#endif
