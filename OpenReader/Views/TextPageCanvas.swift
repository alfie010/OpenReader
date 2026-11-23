import SwiftUI
import CoreText

struct TextPageCanvas: View {
    let pagination: TextPagination
    let pageIndex: Int

    var body: some View {
        #if os(macOS)
        MacTextCanvas(pagination: pagination, pageIndex: pageIndex)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pagination.pageText(at: pageIndex))
        #else
        PhoneTextCanvas(pagination: pagination, pageIndex: pageIndex)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pagination.pageText(at: pageIndex))
        #endif
    }
}

enum CoreTextPageDrawing {
    static func draw(
        pagination: TextPagination,
        pageIndex: Int,
        in context: CGContext
    ) {
        let columnRanges = pagination.columns(at: pageIndex)
        guard !columnRanges.isEmpty else { return }

        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: pagination.pageSize.height)
        context.scaleBy(x: 1, y: -1)

        for (columnIndex, columnRange) in columnRanges.enumerated() {
            guard columnRange.length > 0 else { continue }
            let path = CGPath(
                rect: pagination.layout.columnRect(at: columnIndex),
                transform: nil
            )
            let frame = CTFramesetterCreateFrame(
                pagination.framesetter,
                CFRange(location: columnRange.location, length: 0),
                path,
                nil
            )
            CTFrameDraw(frame, context)
        }

        context.restoreGState()
    }
}

#if os(macOS)
private struct MacTextCanvas: NSViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int

    func makeNSView(context: Context) -> PageTextNSView {
        let view = PageTextNSView(frame: .zero)
        view.update(pagination: pagination, pageIndex: pageIndex)
        return view
    }

    func updateNSView(_ nsView: PageTextNSView, context: Context) {
        nsView.update(pagination: pagination, pageIndex: pageIndex)
    }
}

private final class PageTextNSView: NSView {
    private var pagination: TextPagination?
    private var pageIndex = 0
    private var paginationID: UUID?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(pagination: TextPagination, pageIndex: Int) {
        if paginationID == pagination.id, self.pageIndex == pageIndex {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        paginationID = pagination.id
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let pagination,
              let context = NSGraphicsContext.current?.cgContext
        else {
            return
        }
        CoreTextPageDrawing.draw(
            pagination: pagination,
            pageIndex: pageIndex,
            in: context
        )
    }
}
#else
private struct PhoneTextCanvas: UIViewRepresentable {
    let pagination: TextPagination
    let pageIndex: Int

    func makeUIView(context: Context) -> PageTextUIView {
        let view = PageTextUIView(frame: .zero)
        view.update(pagination: pagination, pageIndex: pageIndex)
        return view
    }

    func updateUIView(_ uiView: PageTextUIView, context: Context) {
        uiView.update(pagination: pagination, pageIndex: pageIndex)
    }
}

private final class PageTextUIView: UIView {
    private var pagination: TextPagination?
    private var pageIndex = 0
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

    func update(pagination: TextPagination, pageIndex: Int) {
        if paginationID == pagination.id, self.pageIndex == pageIndex {
            return
        }
        self.pagination = pagination
        self.pageIndex = pageIndex
        paginationID = pagination.id
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let pagination, let context = UIGraphicsGetCurrentContext() else { return }
        CoreTextPageDrawing.draw(
            pagination: pagination,
            pageIndex: pageIndex,
            in: context
        )
    }
}
#endif
