import SwiftUI
import CoreText

struct TextPageCanvas: View {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout

    var body: some View {
        #if os(macOS)
        MacTextCanvas(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pagination.pageText(at: pageIndex))
        #else
        PhoneTextCanvas(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pagination.pageText(at: pageIndex))
        #endif
    }
}

enum CoreTextPageDrawing {
    private struct FittedLayout {
        let framesetter: CTFramesetter
        let columnRanges: [NSRange]
    }

    static func draw(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout,
        in context: CGContext
    ) {
        let pageText = pagination.pageAttributedText(at: pageIndex)
        guard pageText.length > 0 else { return }

        let fitted = fittedLayout(for: pageText, in: renderLayout)
        guard !fitted.columnRanges.isEmpty else { return }

        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: renderLayout.size.height)
        context.scaleBy(x: 1, y: -1)

        for (columnIndex, columnRange) in fitted.columnRanges.enumerated() {
            guard columnRange.length > 0 else { continue }
            let path = CGPath(
                rect: renderLayout.columnRect(at: columnIndex),
                transform: nil
            )
            let frame = CTFramesetterCreateFrame(
                fitted.framesetter,
                CFRange(location: columnRange.location, length: 0),
                path,
                nil
            )
            CTFrameDraw(frame, context)
        }

        context.restoreGState()
    }

    /// The logical page comes from portrait pagination. If landscape columns
    /// are a hair too short for the same page, tighten the leading only for
    /// this drawing, keeping the text range and page number untouched.
    private static func fittedLayout(
        for pageText: NSAttributedString,
        in layout: TextPageLayout
    ) -> FittedLayout {
        let baseParagraphStyle = pageText.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle
        let baseSpacing = baseParagraphStyle?.lineSpacing ?? 0

        var fallback: FittedLayout?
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
            let columnRanges = columnRanges(
                for: framesetter,
                textLength: candidate.length,
                in: layout
            )
            let fitted = FittedLayout(
                framesetter: framesetter,
                columnRanges: columnRanges
            )

            if fallback == nil {
                fallback = fitted
            }

            let coveredLength = columnRanges.last.map(NSMaxRange) ?? 0
            if coveredLength >= candidate.length || spacing == 0 {
                return fitted
            }
        }

        return fallback ?? FittedLayout(
            framesetter: CTFramesetterCreateWithAttributedString(pageText),
            columnRanges: []
        )
    }

    private static func columnRanges(
        for framesetter: CTFramesetter,
        textLength: Int,
        in layout: TextPageLayout
    ) -> [NSRange] {
        var ranges: [NSRange] = []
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
            let range = NSRange(
                location: visibleRange.location,
                length: min(visibleRange.length, textLength - visibleRange.location)
            )
            ranges.append(range)
            location = NSMaxRange(range)
        }

        return ranges
    }
}

#if os(macOS)
private struct MacTextCanvas: NSViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout

    func makeNSView(context: Context) -> PageTextNSView {
        let view = PageTextNSView(frame: .zero)
        view.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        return view
    }

    func updateNSView(_ nsView: PageTextNSView, context: Context) {
        nsView.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
    }
}

private final class PageTextNSView: NSView {
    private var pagination: TextPagination?
    private var pageIndex = 0
    private var renderLayout: TextPageLayout?
    private var paginationID: UUID?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        pagination: TextPagination,
        pageIndex: Int,
        renderLayout: TextPageLayout
    ) {
        if paginationID == pagination.id,
           self.pageIndex == pageIndex,
           self.renderLayout == renderLayout {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        self.renderLayout = renderLayout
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
            in: context
        )
    }
}
#else
private struct PhoneTextCanvas: UIViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int
    let renderLayout: TextPageLayout

    func makeUIView(context: Context) -> PageTextUIView {
        let view = PageTextUIView(frame: .zero)
        view.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        return view
    }

    func updateUIView(_ uiView: PageTextUIView, context: Context) {
        uiView.update(
            pagination: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
    }
}

private final class PageTextUIView: UIView {
    private var pagination: TextPagination?
    private var pageIndex = 0
    private var renderLayout: TextPageLayout?
    private var paginationID: UUID?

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
        renderLayout: TextPageLayout
    ) {
        if paginationID == pagination.id,
           self.pageIndex == pageIndex,
           self.renderLayout == renderLayout {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        self.renderLayout = renderLayout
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
            in: context
        )
    }
}
#endif
