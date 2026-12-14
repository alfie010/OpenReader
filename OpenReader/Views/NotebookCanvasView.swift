import SwiftUI
import Observation
import UniformTypeIdentifiers
#if canImport(PhotosUI) && canImport(UIKit)
import PhotosUI
#endif
#if canImport(PencilKit)
import PencilKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Shared Notebook Viewport State (Zoom & Pan)

@Observable
@MainActor
final class NotebookViewportState {
    static let defaultMinScale: CGFloat = 1.0
    static let maxScale: CGFloat = 4.0

    var minScale: CGFloat = NotebookViewportState.defaultMinScale
    var scale: CGFloat = 1.0
    var offset: CGSize = .zero

    init(minScale: CGFloat = NotebookViewportState.defaultMinScale) {
        self.minScale = minScale
    }

    var isZoomed: Bool {
        abs(scale - 1.0) > 0.01 || abs(offset.width) > 0.5 || abs(offset.height) > 0.5
    }

    var percentLabel: String {
        "\(Int((scale * 100).rounded()))%"
    }

    func canPan(pageSize: CGSize, viewportSize: CGSize) -> Bool {
        let scaledW = pageSize.width * scale
        let scaledH = pageSize.height * scale
        return scale > 1.005
            || scaledW > viewportSize.width + 1
            || scaledH > viewportSize.height + 1
    }

    func clampOffset(
        _ proposed: CGSize,
        scale: CGFloat,
        pageSize: CGSize,
        viewportSize: CGSize
    ) -> CGSize {
        let scaledW = pageSize.width * scale
        let scaledH = pageSize.height * scale
        let overflowX = max(0, (scaledW - viewportSize.width) * 0.5)
        let overflowY = max(0, (scaledH - viewportSize.height) * 0.5)

        let canMoveX = scale > 1.005 || overflowX > 0.5
        let canMoveY = scale > 1.005 || overflowY > 0.5
        guard canMoveX || canMoveY else { return .zero }

        let isFullStage = viewportSize.width > pageSize.width + 8 || viewportSize.height > pageSize.height + 8
        let allowanceX: CGFloat = canMoveX
            ? (isFullStage ? max(96, min(pageSize.width * 0.22 * scale, 180)) : 28)
            : 0
        let allowanceY: CGFloat = canMoveY
            ? (isFullStage ? max(124, min(pageSize.height * 0.24 * scale, 240)) : 44)
            : 0
        let maxX = canMoveX ? (overflowX + allowanceX) : 0
        let maxY = canMoveY ? (overflowY + allowanceY) : 0
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    func setScale(
        _ newScale: CGFloat,
        anchor: CGPoint,
        pageSize: CGSize? = nil,
        viewportSize: CGSize
    ) {
        let clamped = min(max(newScale, minScale), Self.maxScale)
        let effectivePage = pageSize ?? viewportSize
        let ratio = clamped / max(scale, 0.01)
        let cx = viewportSize.width * 0.5
        let cy = viewportSize.height * 0.5
        let proposed = CGSize(
            width: (anchor.x - cx) - (anchor.x - cx - offset.width) * ratio,
            height: (anchor.y - cy) - (anchor.y - cy - offset.height) * ratio
        )
        scale = clamped
        offset = clampOffset(proposed, scale: clamped, pageSize: effectivePage, viewportSize: viewportSize)
    }

    func pan(by delta: CGSize, pageSize: CGSize? = nil, viewportSize: CGSize) {
        let effectivePage = pageSize ?? viewportSize
        guard canPan(pageSize: effectivePage, viewportSize: viewportSize) else {
            offset = .zero
            return
        }
        let proposed = CGSize(width: offset.width + delta.width, height: offset.height + delta.height)
        offset = clampOffset(proposed, scale: scale, pageSize: effectivePage, viewportSize: viewportSize)
    }

    func stepZoom(by delta: CGFloat, pageSize: CGSize? = nil, viewportSize: CGSize) {
        let target = min(max(((scale + delta) * 4).rounded() / 4, minScale), Self.maxScale)
        let center = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        setScale(target, anchor: center, pageSize: pageSize ?? viewportSize, viewportSize: viewportSize)
    }

    func clampForCurrentViewport(pageSize: CGSize, viewportSize: CGSize) {
        offset = clampOffset(offset, scale: scale, pageSize: pageSize, viewportSize: viewportSize)
    }

    func alignToTop(pageSize: CGSize, viewportSize: CGSize, topMargin: CGFloat = 12) {
        let scaledH = pageSize.height * scale
        let topOffsetY = max(0, (scaledH - viewportSize.height) * 0.5 + topMargin)
        offset = clampOffset(
            CGSize(width: 0, height: topOffsetY),
            scale: scale,
            pageSize: pageSize,
            viewportSize: viewportSize
        )
    }

    func reset() {
        scale = 1.0
        offset = .zero
    }
}

// MARK: - Shared Canonical Paper Grid Metrics

/// Single source of truth for paper ruled lines and Markdown baseline alignment.
/// All non-thumbnail values scale strictly linearly with `pageSize.width / 1000.0` so that
/// small previews, full-screen pages, and 400% zoomed views keep identical line counts,
/// identical wrapping, and crisp vector rendering.
struct NotebookPaperGridMetrics: Equatable {
    let template: NotePaperTemplate
    let pageSize: CGSize
    let scale: CGFloat
    let linePitch: CGFloat
    let firstLineY: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let bottomInset: CGFloat
    let sideRuleInset: CGFloat
    let marginX: CGFloat
    let headerY: CGFloat
    let summaryY: CGFloat
    let cueX: CGFloat

    /// Top Y offset for `MarkdownContentView` so line 1's baseline sits neatly right on
    /// `firstLineY`, and every subsequent line sits on `firstLineY + k * linePitch`.
    var markdownTopInset: CGFloat {
        max(0, firstLineY - linePitch * 0.833)
    }

    /// Proportional body font size locked to `linePitch`.
    var markdownBodyFontSize: CGFloat {
        linePitch * 0.54
    }

    init(template: NotePaperTemplate, pageSize: CGSize) {
        self.template = template
        self.pageSize = pageSize
        let s = max(pageSize.width, 1) / NotebookCanvasMetrics.canonicalSize.width
        self.scale = s
        self.sideRuleInset = 44 * s
        self.marginX = pageSize.width * 0.115
        self.headerY = pageSize.height * 0.12
        self.summaryY = pageSize.height * 0.80
        self.cueX = pageSize.width * 0.28

        switch template {
        case .lined:
            self.linePitch = 42 * s
            self.firstLineY = 88 * s
            self.leadingInset = self.marginX + 18 * s
            self.trailingInset = self.sideRuleInset + 8 * s
            self.bottomInset = 28 * s

        case .cornell:
            self.linePitch = 40 * s
            self.firstLineY = self.headerY + self.linePitch
            self.leadingInset = self.cueX + 18 * s
            self.trailingInset = 24 * s
            self.bottomInset = max(20 * s, pageSize.height - self.summaryY + 6 * s)

        case .grid:
            let step = 36 * s
            self.linePitch = step
            self.firstLineY = step * 2
            self.leadingInset = step
            self.trailingInset = step
            self.bottomInset = step

        case .dotGrid:
            let step = 38 * s
            self.linePitch = step
            self.firstLineY = step * 2
            self.leadingInset = step
            self.trailingInset = step
            self.bottomInset = step

        case .blank:
            self.linePitch = 40 * s
            self.firstLineY = 80 * s
            self.leadingInset = 56 * s
            self.trailingInset = 56 * s
            self.bottomInset = 48 * s
        }
    }
}

// MARK: - Crisp Vector Paper Texture Renderer

struct NotePaperBackgroundView: View {
    let template: NotePaperTemplate
    let tone: NotePaperTone
    var isThumbnail: Bool = false

    var body: some View {
        ZStack {
            tone.backgroundColor

            Canvas { context, size in
                guard size.width > 4, size.height > 4 else { return }
                let metrics = NotebookPaperGridMetrics(template: template, pageSize: size)
                let scale = metrics.scale
                let lineColor = tone.ruleLineColor
                let accentColor = tone.marginAccentColor

                // Subtle organic paper texture lines for kraft/warm papers (skipped on tiny thumbnails)
                if !isThumbnail && (tone == .kraft || tone == .warmCream) {
                    let vignetteRect = CGRect(origin: .zero, size: size)
                    context.fill(
                        Path(vignetteRect),
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.white.opacity(tone == .kraft ? 0.05 : 0.08),
                                Color.clear,
                                Color.black.opacity(tone == .kraft ? 0.04 : 0.025)
                            ]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: size.width, y: size.height)
                        )
                    )
                }

                switch template {
                case .blank:
                    break

                case .lined:
                    let spacing = isThumbnail ? max(5.5, 42 * scale) : metrics.linePitch
                    let topInset = isThumbnail ? max(8, 88 * scale) : metrics.firstLineY
                    let sideInset = isThumbnail ? max(4, 44 * scale) : metrics.sideRuleInset
                    let strokeWidth = isThumbnail ? 0.55 : max(0.65, min(1.5, 0.95 * scale))

                    var lines = Path()
                    var y = topInset
                    while y < size.height - spacing * 0.4 {
                        lines.move(to: CGPoint(x: sideInset, y: y))
                        lines.addLine(to: CGPoint(x: size.width - sideInset, y: y))
                        y += spacing
                    }
                    context.stroke(lines, with: .color(lineColor.opacity(0.68)), lineWidth: strokeWidth)

                    // Subtle vertical left margin line
                    let marginX = isThumbnail ? max(sideInset + 10, size.width * 0.115) : metrics.marginX
                    var margin = Path()
                    margin.move(to: CGPoint(x: marginX, y: 0))
                    margin.addLine(to: CGPoint(x: marginX, y: size.height))
                    context.stroke(margin, with: .color(accentColor.opacity(0.42)), lineWidth: strokeWidth)

                case .grid:
                    let step = isThumbnail ? max(6.5, 36 * scale) : metrics.linePitch
                    let thinWidth = isThumbnail ? 0.45 : max(0.5, min(1.2, 0.72 * scale))
                    let majorWidth = isThumbnail ? 0.65 : max(0.75, min(1.7, 1.12 * scale))

                    var minor = Path()
                    var major = Path()

                    var col = 0
                    var x = step
                    while x < size.width - 2 {
                        let target = (col % 5 == 4)
                        if target {
                            major.move(to: CGPoint(x: x, y: 0))
                            major.addLine(to: CGPoint(x: x, y: size.height))
                        } else {
                            minor.move(to: CGPoint(x: x, y: 0))
                            minor.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        x += step
                        col += 1
                    }

                    var row = 0
                    var y = step
                    while y < size.height - 2 {
                        let target = (row % 5 == 4)
                        if target {
                            major.move(to: CGPoint(x: 0, y: y))
                            major.addLine(to: CGPoint(x: size.width, y: y))
                        } else {
                            minor.move(to: CGPoint(x: 0, y: y))
                            minor.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        y += step
                        row += 1
                    }

                    context.stroke(minor, with: .color(lineColor.opacity(0.52)), lineWidth: thinWidth)
                    context.stroke(major, with: .color(lineColor.opacity(0.82)), lineWidth: majorWidth)

                case .dotGrid:
                    let step = isThumbnail ? max(7, 38 * scale) : metrics.linePitch
                    let radius = isThumbnail ? max(0.65, 2.0 * scale) : max(0.85, 2.0 * scale)
                    var dots = Path()
                    var y = step
                    while y < size.height - step * 0.4 {
                        var x = step
                        while x < size.width - step * 0.4 {
                            dots.addEllipse(in: CGRect(
                                x: x - radius,
                                y: y - radius,
                                width: radius * 2,
                                height: radius * 2
                            ))
                            x += step
                        }
                        y += step
                    }
                    context.fill(dots, with: .color(lineColor.opacity(0.88)))

                case .cornell:
                    let headerY = metrics.headerY
                    let summaryY = metrics.summaryY
                    let cueX = metrics.cueX
                    let spacing = isThumbnail ? max(5.5, 40 * scale) : metrics.linePitch
                    let lineW = isThumbnail ? 0.55 : max(0.65, min(1.5, 0.95 * scale))
                    let dividerW = isThumbnail ? 0.8 : max(0.85, min(2.0, 1.35 * scale))
                    let cueGap = isThumbnail ? 2.0 : 10 * scale
                    let edgeGap = isThumbnail ? 4.0 : 18 * scale

                    // Ruled lines inside main note area
                    var notesLines = Path()
                    var y = headerY + spacing
                    while y < summaryY - spacing * 0.35 {
                        notesLines.move(to: CGPoint(x: cueX + cueGap, y: y))
                        notesLines.addLine(to: CGPoint(x: size.width - edgeGap, y: y))
                        y += spacing
                    }
                    // Summary lines
                    var sy = summaryY + spacing
                    while sy < size.height - spacing * 0.35 {
                        notesLines.move(to: CGPoint(x: edgeGap, y: sy))
                        notesLines.addLine(to: CGPoint(x: size.width - edgeGap, y: sy))
                        sy += spacing
                    }
                    context.stroke(notesLines, with: .color(lineColor.opacity(0.58)), lineWidth: lineW)

                    // Structural Cornell dividers
                    var dividers = Path()
                    dividers.move(to: CGPoint(x: 0, y: headerY))
                    dividers.addLine(to: CGPoint(x: size.width, y: headerY))
                    dividers.move(to: CGPoint(x: 0, y: summaryY))
                    dividers.addLine(to: CGPoint(x: size.width, y: summaryY))
                    dividers.move(to: CGPoint(x: cueX, y: headerY))
                    dividers.addLine(to: CGPoint(x: cueX, y: summaryY))
                    context.stroke(dividers, with: .color(accentColor.opacity(0.62)), lineWidth: dividerW)
                }
            }
        }
    }
}

// MARK: - Line-Aligned Notebook Markdown Layer

struct NotebookAlignedMarkdownLayer: View {
    let markdown: String
    let template: NotePaperTemplate
    let tone: NotePaperTone
    let pageSize: CGSize

    private var previewTheme: ReaderTheme {
        switch tone {
        case .nightSlate: .night
        case .sage: .sage
        case .ivory, .warmCream, .kraft: .paper
        }
    }

    var body: some View {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, pageSize.width > 8, pageSize.height > 8 {
            let metrics = NotebookPaperGridMetrics(template: template, pageSize: pageSize)
            MarkdownContentView(
                markdown: markdown,
                theme: previewTheme,
                baseFontSize: metrics.markdownBodyFontSize,
                isCompact: false,
                ruledLinePitch: metrics.linePitch,
                allowsTextSelection: false
            )
            .padding(.top, metrics.markdownTopInset)
            .padding(.leading, metrics.leadingInset)
            .padding(.trailing, metrics.trailingInset)
            .padding(.bottom, metrics.bottomInset)
            .frame(width: pageSize.width, height: pageSize.height, alignment: .topLeading)
            .clipped()
            .environment(\.colorScheme, tone.isDark ? .dark : .light)
        }
    }
}

// MARK: - Static Handwritten + Markdown Notebook Page Preview (For Split Editor)

struct NotebookHandwrittenPagePreview: View {
    let notebookID: UUID
    let pageIndex: Int
    let paperTemplate: NotePaperTemplate
    let paperTone: NotePaperTone
    let markdownText: String
    let store: NotebookStore
    let pageSize: CGSize
    var cornerRadius: CGFloat = 12

    var body: some View {
        let _ = store.drawingRevision

        ZStack(alignment: .topLeading) {
            NotePaperBackgroundView(template: paperTemplate, tone: paperTone)

            NotebookAlignedMarkdownLayer(
                markdown: markdownText,
                template: paperTemplate,
                tone: paperTone,
                pageSize: pageSize
            )

            NotebookPageImagesStaticLayer(
                notebookID: notebookID,
                pageIndex: pageIndex,
                store: store,
                pageSize: pageSize
            )

            #if canImport(PencilKit) && canImport(UIKit)
            NotebookPKStaticOverlay(
                drawingData: store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
                displaySize: pageSize,
                revision: store.drawingRevision
            )
            #else
            NotebookMacStaticOverlay(
                strokes: resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex),
                displaySize: pageSize
            )
            #endif
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(paperTone.inkColor.opacity(paperTone.isDark ? 0.16 : 0.10), lineWidth: 0.8)
        }
        .shadow(
            color: Color.black.opacity(paperTone.isDark ? 0.34 : 0.11),
            radius: 14,
            y: 6
        )
    }
}

// MARK: - Per-Page Inserted Images (Static Layer & Interactive Arrange Overlay)

struct NotebookPageImagesStaticLayer: View {
    let notebookID: UUID
    let pageIndex: Int
    let store: NotebookStore
    let pageSize: CGSize

    var body: some View {
        let _ = store.imageRevision
        let items = store.images(notebookID: notebookID, pageIndex: pageIndex)
        if !items.isEmpty, pageSize.width > 4, pageSize.height > 4 {
            let cornerR = max(3, min(10, pageSize.width * 0.01))
            ZStack(alignment: .topLeading) {
                ForEach(items) { item in
                    let w = max(8, CGFloat(item.width) * pageSize.width)
                    let h = max(8, CGFloat(item.height) * pageSize.height)
                    let x = CGFloat(item.x) * pageSize.width
                    let y = CGFloat(item.y) * pageSize.height

                    NotebookPlatformImageView(
                        image: store.cachedPlatformImage(notebookID: notebookID, fileName: item.fileName)
                    )
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.09), lineWidth: 0.6)
                    }
                    .shadow(color: .black.opacity(0.10), radius: max(2, cornerR * 0.7), y: max(1, cornerR * 0.35))
                    .offset(x: x, y: y)
                }
            }
            .frame(width: pageSize.width, height: pageSize.height, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }
}

private struct NotebookPlatformImageView: View {
    let image: PlatformImage?

    var body: some View {
        if let image {
            #if canImport(UIKit)
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
            #elseif canImport(AppKit)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
            #endif
        } else {
            ZStack {
                Color.secondary.opacity(0.12)
                Image(systemName: "photo")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Interactive overlay shown above the ink canvas while arranging/moving/resizing/deleting images.
private struct NotebookPageImagesEditOverlay: View {
    let notebookID: UUID
    let pageIndex: Int
    let store: NotebookStore
    let scaledPageSize: CGSize
    let viewportOffset: CGSize
    let stageSize: CGSize
    @Binding var selectedImageID: UUID?
    let onFinish: () -> Void

    @State private var draggingID: UUID?
    @State private var dragStartItem: NotebookImageItem?
    @State private var liveDraftItem: NotebookImageItem?
    @State private var resizingID: UUID?
    @State private var resizeStartItem: NotebookImageItem?

    var body: some View {
        let _ = store.imageRevision
        let items = store.images(notebookID: notebookID, pageIndex: pageIndex)
        let pageOrigin = CGPoint(
            x: stageSize.width * 0.5 - scaledPageSize.width * 0.5 + viewportOffset.width,
            y: stageSize.height * 0.5 - scaledPageSize.height * 0.5 + viewportOffset.height
        )

        ZStack(alignment: .topLeading) {
            // Tapping empty space finishes image arrangement cleanly.
            Color.black.opacity(0.001)
                .frame(width: stageSize.width, height: stageSize.height)
                .onTapGesture {
                    onFinish()
                }

            ForEach(items) { storedItem in
                let item: NotebookImageItem = (liveDraftItem?.id == storedItem.id) ? (liveDraftItem ?? storedItem) : storedItem
                let isSelected = (selectedImageID == item.id) || (items.count == 1)
                let w = max(24, CGFloat(item.width) * scaledPageSize.width)
                let h = max(24, CGFloat(item.height) * scaledPageSize.height)
                let left = pageOrigin.x + CGFloat(item.x) * scaledPageSize.width
                let top = pageOrigin.y + CGFloat(item.y) * scaledPageSize.height

                ZStack(alignment: .topLeading) {
                    // Transparent hit target + crisp selection border
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(isSelected ? 0.06 : 0.001))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : Color.accentColor.opacity(0.45),
                                    style: StrokeStyle(lineWidth: isSelected ? 2 : 1.2, dash: isSelected ? [] : [5, 4])
                                )
                        }
                        .frame(width: w, height: h)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedImageID = item.id
                        }
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    if draggingID != item.id {
                                        draggingID = item.id
                                        dragStartItem = storedItem
                                        selectedImageID = item.id
                                    }
                                    guard var base = dragStartItem,
                                          scaledPageSize.width > 1,
                                          scaledPageSize.height > 1
                                    else { return }
                                    let dx = Double(value.translation.width / scaledPageSize.width)
                                    let dy = Double(value.translation.height / scaledPageSize.height)
                                    base.x = min(max(base.x + dx, -base.width * 0.35), 1.0 - base.width * 0.25)
                                    base.y = min(max(base.y + dy, -base.height * 0.35), 1.0 - base.height * 0.25)
                                    liveDraftItem = base
                                }
                                .onEnded { _ in
                                    if let committed = liveDraftItem {
                                        store.updateImage(committed, notebookID: notebookID, pageIndex: pageIndex)
                                    }
                                    draggingID = nil
                                    dragStartItem = nil
                                    liveDraftItem = nil
                                }
                        )

                    // Top-right delete badge
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            store.deleteImage(id: item.id, notebookID: notebookID, pageIndex: pageIndex)
                            if selectedImageID == item.id {
                                selectedImageID = nil
                            }
                            if store.images(notebookID: notebookID, pageIndex: pageIndex).isEmpty {
                                onFinish()
                            }
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.red.opacity(0.92), in: Circle())
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
                    }
                    .buttonStyle(.plain)
                    .offset(x: w - 12, y: -12)
                    .help("删除图片")

                    // Bottom-right aspect-preserving resize handle
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(90))
                        .frame(width: 26, height: 26)
                        .background(Color.accentColor, in: Circle())
                        .shadow(color: .black.opacity(0.22), radius: 4, y: 1)
                        .contentShape(Circle())
                        .offset(x: w - 13, y: h - 13)
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if resizingID != item.id {
                                        resizingID = item.id
                                        resizeStartItem = storedItem
                                        selectedImageID = item.id
                                    }
                                    guard var base = resizeStartItem,
                                          scaledPageSize.width > 1,
                                          scaledPageSize.height > 1,
                                          base.width > 0.01,
                                          base.height > 0.01
                                    else { return }
                                    let aspectNorm = base.height / base.width
                                    let dw = Double(value.translation.width / scaledPageSize.width)
                                    let dh = Double(value.translation.height / scaledPageSize.height)
                                    let deltaW = abs(dw) >= abs(dh) ? dw : (dh / max(aspectNorm, 0.01))
                                    var newW = min(max(base.width + deltaW, 0.12), 0.96)
                                    var newH = newW * aspectNorm
                                    if newH > 0.94 {
                                        newH = 0.94
                                        newW = newH / max(aspectNorm, 0.01)
                                    }
                                    base.width = newW
                                    base.height = newH
                                    liveDraftItem = base
                                }
                                .onEnded { _ in
                                    if let committed = liveDraftItem {
                                        store.updateImage(committed, notebookID: notebookID, pageIndex: pageIndex)
                                    }
                                    resizingID = nil
                                    resizeStartItem = nil
                                    liveDraftItem = nil
                                }
                        )
                }
                .offset(x: left, y: top)
            }
        }
        .frame(width: stageSize.width, height: stageSize.height, alignment: .topLeading)
        .clipped()
    }
}

// MARK: - Live Handwritable Notebook Page Canvas

struct NotebookPageCanvasView: View {
    let notebookID: UUID
    let pageIndex: Int
    let paperTemplate: NotePaperTemplate
    let paperTone: NotePaperTone
    let store: NotebookStore
    var toolController: HandwritingToolController
    var viewport: NotebookViewportState? = nil
    /// Optional live Markdown text override (used by the Markdown split editor so every
    /// keystroke renders immediately on top of the interactive handwriting canvas).
    var markdownOverride: String? = nil
    /// Optional unzoomed page size centered inside a larger full-bleed stage (like PDF reader).
    /// When `nil`, the paper fills the entire container bounds.
    var basePageSize: CGSize? = nil
    var stageBackgroundColor: Color? = nil
    var showsPaperCardChrome: Bool = false
    var resetPillBottomPadding: CGFloat = 10
    var imagePillTrailingPadding: CGFloat = 14
    var interactive: Bool = true

    @State private var fallbackViewport = NotebookViewportState()
    @State private var isEditingImages = false
    @State private var selectedImageID: UUID?
    @State private var lastObservedImageCount = 0

    private var activeViewport: NotebookViewportState {
        viewport ?? fallbackViewport
    }

    var body: some View {
        GeometryReader { proxy in
            let stageSize = proxy.size
            let pageSize = basePageSize ?? stageSize
            let vp = activeViewport
            let scaledPageSize = CGSize(
                width: max(1, pageSize.width * vp.scale),
                height: max(1, pageSize.height * vp.scale)
            )
            let paperCornerRadius: CGFloat = showsPaperCardChrome ? 14 * vp.scale : 0
            let _ = store.markdownRevision
            let _ = store.imageRevision
            let pageMarkdown = markdownOverride ?? store.markdownText(notebookID: notebookID, pageIndex: pageIndex)
            let pageImages = store.images(notebookID: notebookID, pageIndex: pageIndex)

            ZStack {
                // Keep the stage strictly sized to `stageSize` and host the oversized zoomed
                // paper/Markdown/images layer in `.overlay` so `NotebookPKCanvasRepresentable` and
                // `NotebookMacInkCanvas` NEVER inherit `scaledPageSize` as their container bounds.
                (stageBackgroundColor ?? paperTone.backgroundColor)
                    .frame(width: stageSize.width, height: stageSize.height)
                    .overlay {
                        ZStack(alignment: .topLeading) {
                            NotePaperBackgroundView(template: paperTemplate, tone: paperTone)

                            NotebookAlignedMarkdownLayer(
                                markdown: pageMarkdown,
                                template: paperTemplate,
                                tone: paperTone,
                                pageSize: scaledPageSize
                            )

                            NotebookPageImagesStaticLayer(
                                notebookID: notebookID,
                                pageIndex: pageIndex,
                                store: store,
                                pageSize: scaledPageSize
                            )
                        }
                        .frame(width: scaledPageSize.width, height: scaledPageSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: paperCornerRadius, style: .continuous))
                        .overlay {
                            if showsPaperCardChrome {
                                RoundedRectangle(cornerRadius: paperCornerRadius, style: .continuous)
                                    .strokeBorder(paperTone.inkColor.opacity(paperTone.isDark ? 0.16 : 0.10), lineWidth: 0.8)
                            }
                        }
                        .shadow(
                            color: showsPaperCardChrome ? Color.black.opacity(paperTone.isDark ? 0.36 : 0.11) : .clear,
                            radius: showsPaperCardChrome ? 18 : 0,
                            y: showsPaperCardChrome ? 8 : 0
                        )
                        .offset(vp.offset)
                    }
                    .clipped()
                    .allowsHitTesting(false)

                #if canImport(PencilKit) && canImport(UIKit)
                if interactive {
                    NotebookPKCanvasRepresentable(
                        notebookID: notebookID,
                        pageIndex: pageIndex,
                        stageSize: stageSize,
                        pageSize: pageSize,
                        isDarkPaper: paperTone.isDark,
                        store: store,
                        toolController: toolController,
                        viewport: vp
                    )
                    .frame(width: stageSize.width, height: stageSize.height)
                    .allowsHitTesting(!isEditingImages)
                } else {
                    Color.clear
                        .frame(width: stageSize.width, height: stageSize.height)
                        .overlay {
                            NotebookPKStaticOverlay(
                                drawingData: store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
                                displaySize: scaledPageSize,
                                revision: store.drawingRevision
                            )
                            .offset(vp.offset)
                        }
                        .clipped()
                        .allowsHitTesting(false)
                }
                #else
                if interactive {
                    NotebookMacInkCanvas(
                        notebookID: notebookID,
                        pageIndex: pageIndex,
                        stageSize: stageSize,
                        pageSize: pageSize,
                        store: store,
                        toolController: toolController,
                        viewport: vp
                    )
                    .frame(width: stageSize.width, height: stageSize.height)
                    .allowsHitTesting(!isEditingImages)
                } else {
                    Color.clear
                        .frame(width: stageSize.width, height: stageSize.height)
                        .overlay {
                            NotebookMacStaticOverlay(
                                strokes: resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex),
                                displaySize: scaledPageSize
                            )
                            .offset(vp.offset)
                        }
                        .clipped()
                        .allowsHitTesting(false)
                }
                #endif

                if interactive && isEditingImages && !pageImages.isEmpty {
                    NotebookPageImagesEditOverlay(
                        notebookID: notebookID,
                        pageIndex: pageIndex,
                        store: store,
                        scaledPageSize: scaledPageSize,
                        viewportOffset: vp.offset,
                        stageSize: stageSize,
                        selectedImageID: $selectedImageID,
                        onFinish: {
                            withAnimation(.snappy(duration: 0.18)) {
                                isEditingImages = false
                                selectedImageID = nil
                            }
                        }
                    )
                    .transition(.opacity)
                }

                if interactive && (vp.isZoomed || !pageImages.isEmpty) {
                    VStack {
                        Spacer()
                        HStack {
                            if vp.isZoomed {
                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        vp.reset()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.counterclockwise")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text("\(vp.percentLabel) · 重置")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .monospacedDigit()
                                    }
                                    .foregroundStyle(paperTone.inkColor.opacity(0.86))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        paperTone.backgroundColor.opacity(0.92),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(paperTone.inkColor.opacity(0.16), lineWidth: 0.7)
                                    }
                                    .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
                                }
                                .buttonStyle(.plain)
                                .padding(.leading, showsPaperCardChrome ? 18 : 10)
                            }

                            Spacer()

                            if !pageImages.isEmpty {
                                Button {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        isEditingImages.toggle()
                                        if isEditingImages {
                                            selectedImageID = pageImages.last?.id
                                        } else {
                                            selectedImageID = nil
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: isEditingImages ? "checkmark" : "photo.on.rectangle.angled")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text(isEditingImages ? "完成调整" : "调整图片")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .foregroundStyle(isEditingImages ? Color.white : paperTone.inkColor.opacity(0.86))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        isEditingImages ? Color.accentColor : paperTone.backgroundColor.opacity(0.92),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                isEditingImages ? Color.clear : paperTone.inkColor.opacity(0.16),
                                                lineWidth: 0.7
                                            )
                                    }
                                    .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, imagePillTrailingPadding)
                                .help(isEditingImages ? "完成图片位置与大小调整，恢复手写" : "拖动、缩放或删除本页插入的图片")
                            }
                        }
                        .padding(.bottom, resetPillBottomPadding)
                    }
                    .frame(width: stageSize.width, height: stageSize.height)
                    .transition(.opacity)
                }
            }
            .frame(width: stageSize.width, height: stageSize.height)
            .clipped()
            .contentShape(Rectangle())
            .onAppear {
                lastObservedImageCount = pageImages.count
            }
            .onChange(of: notebookID) { _, _ in
                isEditingImages = false
                selectedImageID = nil
                lastObservedImageCount = store.images(notebookID: notebookID, pageIndex: pageIndex).count
            }
            .onChange(of: pageIndex) { _, newPage in
                isEditingImages = false
                selectedImageID = nil
                lastObservedImageCount = store.images(notebookID: notebookID, pageIndex: newPage).count
            }
            .onChange(of: pageImages.count) { _, newCount in
                if interactive && newCount > lastObservedImageCount {
                    selectedImageID = pageImages.last?.id
                    withAnimation(.snappy(duration: 0.18)) {
                        isEditingImages = true
                    }
                } else if newCount == 0 {
                    isEditingImages = false
                    selectedImageID = nil
                }
                lastObservedImageCount = newCount
            }
            .onChange(of: stageSize) { _, newStage in
                vp.clampForCurrentViewport(pageSize: basePageSize ?? newStage, viewportSize: newStage)
            }
        }
    }
}

// MARK: - Cross-Platform PencilKit <-> Portable Vector Stroke Converter

#if canImport(PencilKit)
enum NotebookPKStrokeConverter {
    static func portableStrokes(fromPKData data: Data) -> [PortableInkStroke]? {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else {
            return nil
        }
        return portableStrokes(from: drawing)
    }

    static func portableStrokes(from drawing: PKDrawing) -> [PortableInkStroke] {
        let canvasW = NotebookCanvasMetrics.canonicalSize.width
        let canvasH = NotebookCanvasMetrics.canonicalSize.height
        var result: [PortableInkStroke] = []
        result.reserveCapacity(drawing.strokes.count)

        for stroke in drawing.strokes {
            let tx = stroke.transform
            let scaleMag = max(hypot(tx.a, tx.b), hypot(tx.c, tx.d), 0.001)
            let interpolated = stroke.path.interpolatedPoints(by: .distance(max(1.5, 4.0 / scaleMag)))
            var points: [NormalizedPoint] = []
            var maxSize: CGFloat = 0
            for pt in interpolated {
                let loc = pt.location.applying(tx)
                points.append(NormalizedPoint(
                    x: Double(loc.x / canvasW),
                    y: Double(loc.y / canvasH)
                ))
                maxSize = max(maxSize, max(pt.size.width, pt.size.height) * scaleMag)
            }
            guard !points.isEmpty else { continue }
            let tool: HandwritingToolKind = stroke.ink.inkType == .marker ? .marker : .pen
            let color = nearestInkColor(to: stroke.ink.color)
            let widthRatio = Double(max(1.5, maxSize) / canvasW)
            result.append(PortableInkStroke(
                tool: tool,
                color: color,
                widthRatio: widthRatio,
                points: points
            ))
        }
        return result
    }

    #if canImport(UIKit)
    private static func nearestInkColor(to color: UIColor) -> HandwritingInkColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return nearestInkColor(r: r, g: g, b: b)
    }
    #elseif canImport(AppKit)
    private static func nearestInkColor(to color: NSColor) -> HandwritingInkColor {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        return nearestInkColor(r: srgb.redComponent, g: srgb.greenComponent, b: srgb.blueComponent)
    }
    #endif

    private static func nearestInkColor(r: CGFloat, g: CGFloat, b: CGFloat) -> HandwritingInkColor {
        var best: HandwritingInkColor = .ink
        var bestDist = CGFloat.greatestFiniteMagnitude
        for candidate in HandwritingInkColor.allCases {
            let cr = CGFloat((candidate.hex >> 16) & 0xFF) / 255
            let cg = CGFloat((candidate.hex >> 8) & 0xFF) / 255
            let cb = CGFloat(candidate.hex & 0xFF) / 255
            let dist = (r - cr) * (r - cr) + (g - cg) * (g - cg) + (b - cb) * (b - cb)
            if dist < bestDist {
                bestDist = dist
                best = candidate
            }
        }
        return best
    }
}
#endif

// MARK: - Shared Image Insertion Helpers (Photos / File Picker / Clipboard Paste)

@MainActor
enum NotebookImageClipboard {
    static func readImageData() -> (data: Data, ext: String)? {
        #if canImport(UIKit)
        if let image = UIPasteboard.general.image {
            if let png = image.pngData() {
                return (png, "png")
            }
            if let jpg = image.jpegData(compressionQuality: 0.9) {
                return (jpg, "jpg")
            }
        }
        return nil
        #elseif canImport(AppKit)
        let pb = NSPasteboard.general
        if let png = pb.data(forType: .png), !png.isEmpty {
            return (png, "png")
        }
        if let tiff = pb.data(forType: .tiff), !tiff.isEmpty {
            return (tiff, "png")
        }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation {
            return (tiff, "png")
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL] {
            for url in urls where url.isFileURL {
                if let data = try? Data(contentsOf: url), !data.isEmpty {
                    let ext = url.pathExtension.lowercased()
                    if ["png", "jpg", "jpeg", "heic", "webp", "tiff", "gif"].contains(ext) {
                        return (data, ext == "png" ? "png" : "jpg")
                    }
                }
            }
        }
        return nil
        #else
        return nil
        #endif
    }
}

/// Reusable image picker host modifier supporting iOS PhotosPicker, cross-platform Files importer,
/// and direct clipboard paste into a specific notebook page.
struct NotebookImagePickerHostModifier: ViewModifier {
    let notebookID: UUID
    let pageIndex: Int
    let store: NotebookStore
    @Binding var isFileImporterPresented: Bool
    @Binding var isPhotosPickerPresented: Bool

    #if canImport(PhotosUI) && canImport(UIKit)
    @State private var selectedPhotoItem: PhotosPickerItem?
    #endif

    func body(content: Content) -> some View {
        let base = content
            .fileImporter(
                isPresented: $isFileImporterPresented,
                allowedContentTypes: [.image],
                allowsMultipleSelection: true
            ) { result in
                guard case .success(let urls) = result else { return }
                for url in urls {
                    let didAccess = url.startAccessingSecurityScopedResource()
                    defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let ext = url.pathExtension.lowercased() == "png" ? "png" : "jpg"
                        store.addImage(data: data, preferredExtension: ext, notebookID: notebookID, pageIndex: pageIndex)
                    }
                }
            }

        #if canImport(PhotosUI) && canImport(UIKit)
        base
            .photosPicker(
                isPresented: $isPhotosPickerPresented,
                selection: $selectedPhotoItem,
                matching: .images
            )
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                let targetNotebook = notebookID
                let targetPage = pageIndex
                Task {
                    defer { selectedPhotoItem = nil }
                    if let data = try? await newItem.loadTransferable(type: Data.self), !data.isEmpty {
                        store.addImage(data: data, notebookID: targetNotebook, pageIndex: targetPage)
                    }
                }
            }
        #else
        base
        #endif
    }
}

extension View {
    func notebookImagePickerHost(
        notebookID: UUID,
        pageIndex: Int,
        store: NotebookStore,
        isFileImporterPresented: Binding<Bool>,
        isPhotosPickerPresented: Binding<Bool>
    ) -> some View {
        modifier(
            NotebookImagePickerHostModifier(
                notebookID: notebookID,
                pageIndex: pageIndex,
                store: store,
                isFileImporterPresented: isFileImporterPresented,
                isPhotosPickerPresented: isPhotosPickerPresented
            )
        )
    }
}

/// Clean popover menu content matching `NotePaperPickerView` for inserting images
/// without macOS `Menu(.borderlessButton)` chrome/chevron mismatches.
struct NotebookImageInsertPopoverView: View {
    let theme: ReaderTheme
    var onRequestScreenshot: (() -> Void)? = nil
    let onPickPhotos: (() -> Void)?
    let onPickFiles: () -> Void
    let onPasteClipboard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("插入图像")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 2)

            if let onRequestScreenshot {
                popoverActionRow(
                    title: "从当前阅读页面截图",
                    systemImage: "crop",
                    accent: true,
                    action: onRequestScreenshot
                )
                Divider()
                    .opacity(0.25)
                    .padding(.vertical, 2)
            }

            if let onPickPhotos {
                popoverActionRow(
                    title: "从相册选择图片",
                    systemImage: "photo.on.rectangle",
                    accent: false,
                    action: onPickPhotos
                )
            }

            popoverActionRow(
                title: "从文件选择图片",
                systemImage: "folder",
                accent: false,
                action: onPickFiles
            )

            popoverActionRow(
                title: "粘贴剪贴板图片",
                systemImage: "doc.on.clipboard",
                accent: false,
                action: onPasteClipboard
            )
        }
        .padding(8)
        .frame(width: 210)
    }

    private func popoverActionRow(
        title: LocalizedStringKey,
        systemImage: String,
        accent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(accent ? theme.accentColor : theme.inkColor.opacity(0.82))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: accent ? .semibold : .regular))
                    .foregroundStyle(accent ? theme.accentColor : theme.inkColor)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent ? theme.accentColor.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - iOS / iPadOS PencilKit Notebook Canvas (Native Zoom & Pan)

#if canImport(PencilKit) && canImport(UIKit)
struct NotebookPKStaticOverlay: View {
    let drawingData: Data?
    let displaySize: CGSize
    let revision: Int

    @Environment(\.displayScale) private var displayScale
    @State private var renderedImage: UIImage?

    private struct RenderKey: Equatable {
        let revision: Int
        let dataCount: Int
        let dataHash: Int
        let widthBucket: Int
        let heightBucket: Int
        let scaleBucket: Int
    }

    private var renderKey: RenderKey {
        RenderKey(
            revision: revision,
            dataCount: drawingData?.count ?? 0,
            dataHash: drawingData?.hashValue ?? 0,
            widthBucket: Int((displaySize.width / 8).rounded()),
            heightBucket: Int((displaySize.height / 8).rounded()),
            scaleBucket: Int((displayScale * 10).rounded())
        )
    }

    var body: some View {
        Group {
            if let renderedImage, displaySize.width > 1, displaySize.height > 1 {
                Image(uiImage: renderedImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: displaySize.width, height: displaySize.height)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: renderKey, initial: true) { _, _ in
            rebuildImage()
        }
    }

    private func rebuildImage() {
        guard let drawingData,
              displaySize.width > 1,
              displaySize.height > 1,
              let drawing = try? PKDrawing(data: drawingData),
              !drawing.strokes.isEmpty
        else {
            renderedImage = nil
            return
        }
        let zoomRatio = max(1.0, displaySize.width / NotebookCanvasMetrics.canonicalSize.width)
        let renderScale = min(max(displayScale * zoomRatio, displayScale), 3.5)
        renderedImage = drawing.image(
            from: CGRect(origin: .zero, size: NotebookCanvasMetrics.canonicalSize),
            scale: renderScale
        )
    }
}

private final class NotebookPKContainerView: UIView {
    var onLayoutReady: ((CGSize) -> Void)?
    private var lastReportedSize: CGSize = .zero

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(point)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        reportIfReady(force: true)
        if window != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, self.window != nil else { return }
                self.reportIfReady(force: true)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reportIfReady(force: false)
    }

    private func reportIfReady(force: Bool) {
        guard window != nil, bounds.width > 1, bounds.height > 1 else { return }
        if force
            || abs(bounds.width - lastReportedSize.width) > 0.5
            || abs(bounds.height - lastReportedSize.height) > 0.5 {
            lastReportedSize = bounds.size
            onLayoutReady?(bounds.size)
        }
    }
}

private struct NotebookPKCanvasRepresentable: UIViewRepresentable {
    let notebookID: UUID
    let pageIndex: Int
    let stageSize: CGSize
    let pageSize: CGSize
    let isDarkPaper: Bool
    let store: NotebookStore
    var toolController: HandwritingToolController
    var viewport: NotebookViewportState

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, toolController: toolController, viewport: viewport)
    }

    func makeUIView(context: Context) -> UIView {
        let container = NotebookPKContainerView(frame: .zero)
        container.backgroundColor = .clear
        container.clipsToBounds = true
        container.isMultipleTouchEnabled = true

        let canvas = PKCanvasView(frame: .zero)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.clipsToBounds = true
        canvas.isScrollEnabled = false
        canvas.bounces = false
        canvas.bouncesZoom = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.contentInset = UIEdgeInsets(top: 2400, left: 2400, bottom: 2400, right: 2400)
        canvas.minimumZoomScale = viewport.minScale
        canvas.maximumZoomScale = NotebookViewportState.maxScale
        canvas.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        canvas.delegate = context.coordinator
        context.coordinator.disableInternalScrollAndPinch(on: canvas)
        container.addSubview(canvas)

        let zoomContent = UIView(frame: .zero)
        zoomContent.backgroundColor = .clear
        zoomContent.isUserInteractionEnabled = false
        canvas.addSubview(zoomContent)

        let coordinator = context.coordinator
        coordinator.containerView = container
        coordinator.canvasView = canvas
        coordinator.zoomContentView = zoomContent

        let fingerOnly = [NSNumber(value: UITouch.TouchType.direct.rawValue)]

        let pinch = UIPinchGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        pinch.allowedTouchTypes = fingerOnly
        pinch.delegate = coordinator
        container.addGestureRecognizer(pinch)
        coordinator.pinchRecognizer = pinch

        let pan = UIPanGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.minimumNumberOfTouches = toolController.allowFingerDrawing ? 2 : 1
        pan.maximumNumberOfTouches = 2
        pan.allowedTouchTypes = fingerOnly
        pan.delegate = coordinator
        container.addGestureRecognizer(pan)
        coordinator.panRecognizer = pan

        let twoFingerDoubleTap = UITapGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleResetDoubleTap(_:))
        )
        twoFingerDoubleTap.numberOfTapsRequired = 2
        twoFingerDoubleTap.numberOfTouchesRequired = 2
        twoFingerDoubleTap.allowedTouchTypes = fingerOnly
        twoFingerDoubleTap.delegate = coordinator
        container.addGestureRecognizer(twoFingerDoubleTap)

        // Passive Apple Pencil detector (touch & hover) so connecting/using Apple Pencil
        // immediately disables finger drawing without blocking PKCanvasView strokes.
        let pencilOnly = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        let pencilTouchDetector = UILongPressGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handlePencilContact(_:))
        )
        pencilTouchDetector.minimumPressDuration = 0
        pencilTouchDetector.allowableMovement = .greatestFiniteMagnitude
        pencilTouchDetector.allowedTouchTypes = pencilOnly
        pencilTouchDetector.cancelsTouchesInView = false
        pencilTouchDetector.delaysTouchesBegan = false
        pencilTouchDetector.delaysTouchesEnded = false
        pencilTouchDetector.delegate = coordinator
        container.addGestureRecognizer(pencilTouchDetector)
        coordinator.pencilContactRecognizer = pencilTouchDetector

        let pencilHoverDetector = UIHoverGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handlePencilHover(_:))
        )
        pencilHoverDetector.allowedTouchTypes = pencilOnly
        container.addGestureRecognizer(pencilHoverDetector)

        container.onLayoutReady = { [weak coordinator] size in
            coordinator?.handleCanvasLayoutReady(stageSize: size)
        }
        coordinator.configure(
            notebookID: notebookID,
            pageIndex: pageIndex,
            stageSize: stageSize,
            pageSize: pageSize,
            isDarkPaper: isDarkPaper,
            viewport: viewport
        )
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.canvasView?.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        context.coordinator.configure(
            notebookID: notebookID,
            pageIndex: pageIndex,
            stageSize: stageSize,
            pageSize: pageSize,
            isDarkPaper: isDarkPaper,
            viewport: viewport
        )
        context.coordinator.applyToolState()
        context.coordinator.syncViewportTransform()
        context.coordinator.handleActionTokens()
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        weak var containerView: UIView?
        weak var canvasView: PKCanvasView?
        weak var zoomContentView: UIView?
        weak var pinchRecognizer: UIPinchGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var pencilContactRecognizer: UILongPressGestureRecognizer?

        private let store: NotebookStore
        private let toolController: HandwritingToolController
        private var viewport: NotebookViewportState

        private var notebookID: UUID?
        private var pageIndex: Int = -1
        private var stageSize: CGSize = .zero
        private var pageSize: CGSize = .zero
        private var isApplyingProgrammaticChange = false
        private var hasLoadedIntoLiveWindow = false

        private var isPinching = false
        private var pinchStartScale: CGFloat = 1.0
        private var lastSettledZoomScale: CGFloat = 1.0

        private var lastUndoToken = 0
        private var lastRedoToken = 0
        private var lastClearToken = 0
        private var lastLoadedRevision = -1

        init(store: NotebookStore, toolController: HandwritingToolController, viewport: NotebookViewportState) {
            self.store = store
            self.toolController = toolController
            self.viewport = viewport
            self.lastUndoToken = toolController.undoToken
            self.lastRedoToken = toolController.redoToken
            self.lastClearToken = toolController.clearToken
        }

        func disableInternalScrollAndPinch(on canvas: PKCanvasView) {
            canvas.panGestureRecognizer.isEnabled = false
            canvas.pinchGestureRecognizer?.isEnabled = false
        }

        func handleCanvasLayoutReady(stageSize: CGSize) {
            if let container = containerView, let canvas = canvasView, container.bounds.width > 1 {
                canvas.frame = container.bounds
            }
            self.stageSize = stageSize
            if pageSize.width <= 1 || pageSize.height <= 1 {
                pageSize = stageSize
            }
            loadCurrentDrawing(resetUndoHistory: !hasLoadedIntoLiveWindow)
            syncViewportTransform()
        }

        func configure(
            notebookID: UUID,
            pageIndex: Int,
            stageSize: CGSize,
            pageSize: CGSize,
            isDarkPaper: Bool,
            viewport: NotebookViewportState
        ) {
            self.viewport = viewport
            let pageChanged = self.notebookID != notebookID || self.pageIndex != pageIndex
            let effectiveStage = (containerView?.bounds.width ?? 0) > 1 && (containerView?.bounds.height ?? 0) > 1
                ? containerView!.bounds.size
                : stageSize
            let effectivePage = (pageSize.width > 1 && pageSize.height > 1) ? pageSize : effectiveStage
            let pageSizeChanged = abs(self.pageSize.width - effectivePage.width) > 0.5
                || abs(self.pageSize.height - effectivePage.height) > 0.5
            let externalRevisionChanged = store.drawingRevision != lastLoadedRevision

            if let container = containerView, let canvas = canvasView, container.bounds.width > 1 {
                if canvas.frame != container.bounds {
                    canvas.frame = container.bounds
                }
            }

            self.notebookID = notebookID
            self.pageIndex = pageIndex
            self.stageSize = effectiveStage
            self.pageSize = effectivePage

            if pageChanged {
                hasLoadedIntoLiveWindow = false
            }

            if canvasView?.window != nil && (pageChanged || pageSizeChanged || externalRevisionChanged || !hasLoadedIntoLiveWindow) {
                loadCurrentDrawing(resetUndoHistory: pageChanged)
            }
            _ = isDarkPaper
        }

        func applyToolState() {
            guard let canvas = canvasView else { return }
            disableInternalScrollAndPinch(on: canvas)
            canvas.drawingPolicy = toolController.allowFingerDrawing ? .anyInput : .pencilOnly
            // 1 finger draws + 2 fingers pan/zoom when finger drawing is on;
            // Apple Pencil draws + 1 finger pans + 2 fingers zoom when finger drawing is off.
            panRecognizer?.minimumNumberOfTouches = toolController.allowFingerDrawing ? 2 : 1

            let scaleX = max(pageSize.width, 1) / NotebookCanvasMetrics.canonicalSize.width
            let uiColor = uiColorForInk(toolController.inkColor)

            switch toolController.tool {
            case .pen:
                let width = max(1.0, toolController.weight.penWidth * max(0.55, scaleX))
                canvas.tool = PKInkingTool(.pen, color: uiColor, width: width)
            case .marker:
                let width = max(4.0, toolController.weight.markerWidth * max(0.55, scaleX))
                canvas.tool = PKInkingTool(.marker, color: uiColor.withAlphaComponent(0.45), width: width)
            case .eraser:
                canvas.tool = PKEraserTool(.vector)
            }
        }

        func syncViewportTransform() {
            guard let canvas = canvasView,
                  stageSize.width > 1,
                  stageSize.height > 1,
                  pageSize.width > 1,
                  pageSize.height > 1
            else { return }
            disableInternalScrollAndPinch(on: canvas)

            if abs(canvas.minimumZoomScale - viewport.minScale) > 0.001 {
                canvas.minimumZoomScale = viewport.minScale
            }
            let targetScale = min(max(viewport.scale, canvas.minimumZoomScale), canvas.maximumZoomScale)
            if abs(canvas.zoomScale - targetScale) > 0.0005 {
                canvas.zoomScale = targetScale
            }

            if !isPinching && abs(lastSettledZoomScale - targetScale) > 0.01 {
                lastSettledZoomScale = targetScale
                canvas.setNeedsLayout()
                canvas.layoutIfNeeded()
            }

            let desiredOffset = CGPoint(
                x: pageSize.width * 0.5 * targetScale - stageSize.width * 0.5 - viewport.offset.width,
                y: pageSize.height * 0.5 * targetScale - stageSize.height * 0.5 - viewport.offset.height
            )
            if abs(canvas.contentOffset.x - desiredOffset.x) > 0.1 ||
                abs(canvas.contentOffset.y - desiredOffset.y) > 0.1 {
                canvas.contentOffset = desiredOffset
            }
        }

        // MARK: - Pinch / Pan / Reset Gestures

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let container = containerView, container.bounds.width > 1 else { return }
            let vpSize = container.bounds.size
            let location = recognizer.location(in: container)

            switch recognizer.state {
            case .began:
                isPinching = true
                pinchStartScale = viewport.scale
            case .changed:
                let newScale = pinchStartScale * recognizer.scale
                viewport.setScale(newScale, anchor: location, pageSize: pageSize, viewportSize: vpSize)
                syncViewportTransform()
            case .ended, .cancelled, .failed:
                isPinching = false
                if viewport.minScale >= 0.99 && viewport.scale < 1.03 {
                    viewport.reset()
                } else if abs(viewport.scale - 1.0) < 0.025 {
                    viewport.setScale(
                        1.0,
                        anchor: CGPoint(x: vpSize.width * 0.5, y: vpSize.height * 0.5),
                        pageSize: pageSize,
                        viewportSize: vpSize
                    )
                }
                syncViewportTransform()
            default:
                break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let container = containerView, container.bounds.width > 1 else { return }
            let vpSize = container.bounds.size
            if recognizer.state == .changed {
                let translation = recognizer.translation(in: container)
                recognizer.setTranslation(.zero, in: container)
                viewport.pan(
                    by: CGSize(width: translation.x, height: translation.y),
                    pageSize: pageSize,
                    viewportSize: vpSize
                )
                syncViewportTransform()
            }
        }

        @objc func handleResetDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            viewport.reset()
            syncViewportTransform()
        }

        @objc func handlePencilContact(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began {
                toolController.registerPencilDetected()
                applyToolState()
            }
        }

        @objc func handlePencilHover(_ recognizer: UIHoverGestureRecognizer) {
            if recognizer.state == .began || recognizer.state == .changed {
                toolController.registerPencilDetected()
                applyToolState()
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === pencilContactRecognizer || otherGestureRecognizer === pencilContactRecognizer {
                return true
            }
            if (gestureRecognizer === pinchRecognizer && otherGestureRecognizer === panRecognizer)
                || (gestureRecognizer === panRecognizer && otherGestureRecognizer === pinchRecognizer) {
                return true
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === panRecognizer {
                let vpSize = (containerView?.bounds.width ?? 0) > 1 ? containerView!.bounds.size : stageSize
                return viewport.canPan(pageSize: pageSize, viewportSize: vpSize) || isPinching
            }
            return true
        }

        // MARK: - UIScrollViewDelegate

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            zoomContentView
        }

        func handleActionTokens() {
            guard let canvas = canvasView else { return }
            if toolController.undoToken != lastUndoToken {
                lastUndoToken = toolController.undoToken
                canvas.undoManager?.undo()
                saveCurrentDrawing()
                syncUndoState()
            }
            if toolController.redoToken != lastRedoToken {
                lastRedoToken = toolController.redoToken
                canvas.undoManager?.redo()
                saveCurrentDrawing()
                syncUndoState()
            }
            if toolController.clearToken != lastClearToken {
                lastClearToken = toolController.clearToken
                if !canvas.drawing.strokes.isEmpty {
                    isApplyingProgrammaticChange = true
                    canvas.drawing = PKDrawing()
                    isApplyingProgrammaticChange = false
                    saveCurrentDrawing()
                    syncUndoState()
                }
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingProgrammaticChange, hasLoadedIntoLiveWindow else { return }
            saveCurrentDrawing()
            syncUndoState()
        }

        private func loadCurrentDrawing(resetUndoHistory: Bool) {
            guard let canvas = canvasView,
                  let zoomContent = zoomContentView,
                  canvas.window != nil,
                  let notebookID
            else { return }
            let targetPage = pageSize
            guard targetPage.width > 1, targetPage.height > 1 else { return }

            let canonicalDrawing: PKDrawing
            if let canonicalData = store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
               let decoded = try? PKDrawing(data: canonicalData) {
                canonicalDrawing = decoded
            } else {
                let portable = store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex)
                canonicalDrawing = portable.isEmpty ? PKDrawing() : Self.pkDrawing(from: portable)
            }
            let sx = targetPage.width / NotebookCanvasMetrics.canonicalSize.width
            let sy = targetPage.height / NotebookCanvasMetrics.canonicalSize.height
            let screenDrawing = canonicalDrawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))

            isApplyingProgrammaticChange = true
            canvas.zoomScale = 1.0
            zoomContent.transform = .identity
            zoomContent.frame = CGRect(origin: .zero, size: targetPage)
            canvas.contentSize = targetPage
            lastSettledZoomScale = 1.0
            canvas.drawing = PKDrawing()
            canvas.drawing = screenDrawing
            canvas.setNeedsDisplay()
            if resetUndoHistory {
                canvas.undoManager?.removeAllActions()
            }
            isApplyingProgrammaticChange = false
            hasLoadedIntoLiveWindow = true
            lastLoadedRevision = store.drawingRevision
            syncViewportTransform()
            syncUndoState()
        }

        private func saveCurrentDrawing() {
            guard let canvas = canvasView,
                  hasLoadedIntoLiveWindow,
                  let notebookID
            else { return }
            let targetPage = pageSize
            guard targetPage.width > 1, targetPage.height > 1 else { return }

            let sx = NotebookCanvasMetrics.canonicalSize.width / targetPage.width
            let sy = NotebookCanvasMetrics.canonicalSize.height / targetPage.height
            let canonical = canvas.drawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
            let data: Data? = canonical.strokes.isEmpty ? nil : canonical.dataRepresentation()
            let portable = NotebookPKStrokeConverter.portableStrokes(from: canonical)
            store.savePKDrawingData(
                data,
                portableStrokes: portable,
                notebookID: notebookID,
                pageIndex: pageIndex
            )
            lastLoadedRevision = store.drawingRevision
        }

        private static func pkDrawing(from strokes: [PortableInkStroke]) -> PKDrawing {
            let canvasW = NotebookCanvasMetrics.canonicalSize.width
            let canvasH = NotebookCanvasMetrics.canonicalSize.height
            var pkStrokes: [PKStroke] = []
            pkStrokes.reserveCapacity(strokes.count)

            for item in strokes {
                guard !item.points.isEmpty else { continue }
                let inkType: PKInk.InkType = item.tool == .marker ? .marker : .pen
                let hex = item.color.hex
                let baseColor = UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: item.tool == .marker ? 0.45 : 1.0
                )
                let ink = PKInk(inkType, color: baseColor)
                let strokeW = max(1.5, CGFloat(item.widthRatio) * canvasW)
                let controlPoints = item.points.enumerated().map { idx, pt in
                    PKStrokePoint(
                        location: CGPoint(x: CGFloat(pt.x) * canvasW, y: CGFloat(pt.y) * canvasH),
                        timeOffset: TimeInterval(idx) * 0.01,
                        size: CGSize(width: strokeW, height: strokeW),
                        opacity: 1.0,
                        force: 1.0,
                        azimuth: 0,
                        altitude: .pi / 2
                    )
                }
                let path = PKStrokePath(controlPoints: controlPoints, creationDate: .now)
                pkStrokes.append(PKStroke(ink: ink, path: path))
            }
            return PKDrawing(strokes: pkStrokes)
        }

        private func syncUndoState() {
            guard let canvas = canvasView else { return }
            toolController.canUndo = canvas.undoManager?.canUndo ?? false
            toolController.canRedo = canvas.undoManager?.canRedo ?? false
        }

        private func uiColorForInk(_ color: HandwritingInkColor) -> UIColor {
            let hex = color.hex
            let r = CGFloat((hex >> 16) & 0xFF) / 255
            let g = CGFloat((hex >> 8) & 0xFF) / 255
            let b = CGFloat(hex & 0xFF) / 255
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        }
    }
}

#else

// MARK: - macOS Vector Ink Notebook Canvas

/// Resolves the most accurate strokes on macOS for a notebook page:
/// if iPad PencilKit `.pkdrawing` binary data exists (meaning iPad made the latest edit),
/// decode directly via `NotebookPKStrokeConverter` with `stroke.transform` applied so
/// both newly synced and previously synced iPad strokes align 1:1 with the paper grid.
@MainActor
private func resolvedMacNotebookStrokes(
    store: NotebookStore,
    notebookID: UUID,
    pageIndex: Int
) -> [PortableInkStroke] {
    #if canImport(PencilKit)
    if let pkData = store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
       let decoded = NotebookPKStrokeConverter.portableStrokes(fromPKData: pkData),
       !decoded.isEmpty {
        return decoded
    }
    #endif
    return store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex)
}

/// Value-typed stroke renderer so macOS SwiftUI always invalidates `Canvas` when strokes,
/// activeStroke, or zoomed size change (including immediately after switching to Markdown mode).
private struct NotebookMacStrokesCanvas: View {
    let strokes: [PortableInkStroke]
    let activeStroke: PortableInkStroke?
    let canvasSize: CGSize

    var body: some View {
        Canvas { context, _ in
            for stroke in strokes {
                drawNotebookStroke(stroke, in: &context, size: canvasSize)
            }
            if let activeStroke {
                drawNotebookStroke(activeStroke, in: &context, size: canvasSize)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .allowsHitTesting(false)
    }
}

struct NotebookMacStaticOverlay: View {
    let strokes: [PortableInkStroke]
    let displaySize: CGSize

    var body: some View {
        if !strokes.isEmpty, displaySize.width > 1, displaySize.height > 1 {
            NotebookMacStrokesCanvas(
                strokes: strokes,
                activeStroke: nil,
                canvasSize: displaySize
            )
        }
    }
}

private final class MacCanvasMetricsBox {
    var pageSize: CGSize = .zero
    var stageSize: CGSize = .zero
    var isHovering: Bool = false
}

private struct NotebookMacInkCanvas: View {
    let notebookID: UUID
    let pageIndex: Int
    let stageSize: CGSize
    let pageSize: CGSize
    let store: NotebookStore
    var toolController: HandwritingToolController
    var viewport: NotebookViewportState

    @State private var strokes: [PortableInkStroke] = []
    @State private var hasLoadedStrokes = false
    @State private var undoStack: [[PortableInkStroke]] = []
    @State private var redoStack: [[PortableInkStroke]] = []
    @State private var activeStroke: PortableInkStroke?
    @State private var pinchStartScale: CGFloat?
    @State private var metricsBox = MacCanvasMetricsBox()
    @State private var scrollMonitor: Any?

    var body: some View {
        let _ = store.drawingRevision
        let renderedStrokes = hasLoadedStrokes
            ? strokes
            : resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex)
        let scaledPageSize = CGSize(
            width: max(1, pageSize.width * viewport.scale),
            height: max(1, pageSize.height * viewport.scale)
        )
        let _ = {
            metricsBox.pageSize = pageSize
            metricsBox.stageSize = stageSize
        }()

        // Keep layout strictly bounded to `stageSize`; render zoomed vector ink inside `.overlay`.
        Color.clear
            .frame(width: stageSize.width, height: stageSize.height)
            .overlay {
                NotebookMacStrokesCanvas(
                    strokes: renderedStrokes,
                    activeStroke: activeStroke,
                    canvasSize: scaledPageSize
                )
                .offset(viewport.offset)
            }
            .clipped()
            .contentShape(Rectangle())
            .onHover { hovering in
                metricsBox.isHovering = hovering
            }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    if !hasLoadedStrokes {
                        strokes = resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex)
                        hasLoadedStrokes = true
                    }
                    let paperPt = screenToPaper(value.location)
                    let nx = Double(paperPt.x / max(pageSize.width, 1))
                    let ny = Double(paperPt.y / max(pageSize.height, 1))
                    let pt = NormalizedPoint(x: nx, y: ny)

                    if toolController.tool == .eraser {
                        eraseNear(paperPoint: paperPt)
                    } else if activeStroke == nil {
                        let baseWidth = toolController.tool == .marker
                            ? toolController.weight.markerWidth
                            : toolController.weight.penWidth
                        let ratio = Double(baseWidth / NotebookCanvasMetrics.canonicalSize.width)
                        activeStroke = PortableInkStroke(
                            tool: toolController.tool,
                            color: toolController.inkColor,
                            widthRatio: ratio,
                            points: [pt]
                        )
                    } else {
                        activeStroke?.points.append(pt)
                    }
                }
                .onEnded { _ in
                    if let finished = activeStroke {
                        undoStack.append(strokes)
                        redoStack.removeAll()
                        strokes.append(finished)
                        activeStroke = nil
                        persistStrokes()
                    }
                }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchStartScale == nil {
                        pinchStartScale = viewport.scale
                    }
                    let base = pinchStartScale ?? viewport.scale
                    let anchor = CGPoint(
                        x: value.startAnchor.x * stageSize.width,
                        y: value.startAnchor.y * stageSize.height
                    )
                    viewport.setScale(
                        base * value.magnification,
                        anchor: anchor,
                        pageSize: pageSize,
                        viewportSize: stageSize
                    )
                }
                .onEnded { _ in
                    pinchStartScale = nil
                    if viewport.minScale >= 0.99 && viewport.scale < 1.03 {
                        viewport.reset()
                    }
                }
        )
        .onAppear {
            loadStrokes()
            installScrollMonitor()
        }
        .onDisappear {
            removeScrollMonitor()
        }
        .onChange(of: notebookID) { _, _ in loadStrokes() }
        .onChange(of: pageIndex) { _, _ in loadStrokes() }
        .onChange(of: store.drawingRevision) { _, _ in
            let latest = resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex)
            if latest != strokes {
                strokes = latest
            }
            hasLoadedStrokes = true
        }
        .onChange(of: toolController.undoToken) { _, _ in
            guard let prev = undoStack.popLast() else { return }
            redoStack.append(strokes)
            strokes = prev
            persistStrokes()
        }
        .onChange(of: toolController.redoToken) { _, _ in
            guard let next = redoStack.popLast() else { return }
            undoStack.append(strokes)
            strokes = next
            persistStrokes()
        }
        .onChange(of: toolController.clearToken) { _, _ in
            if !hasLoadedStrokes {
                strokes = resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex)
                hasLoadedStrokes = true
            }
            guard !strokes.isEmpty else { return }
            undoStack.append(strokes)
            redoStack.removeAll()
            strokes.removeAll()
            persistStrokes()
        }
    }

    private func screenToPaper(_ point: CGPoint) -> CGPoint {
        let stageCenterX = stageSize.width * 0.5
        let stageCenterY = stageSize.height * 0.5
        let s = max(viewport.scale, 0.01)
        return CGPoint(
            x: (point.x - stageCenterX - viewport.offset.width) / s + pageSize.width * 0.5,
            y: (point.y - stageCenterY - viewport.offset.height) / s + pageSize.height * 0.5
        )
    }

    private func installScrollMonitor() {
        guard scrollMonitor == nil else { return }
        let box = metricsBox
        let vp = viewport
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard box.isHovering else { return event }
            let liveStage = box.stageSize
            let livePage = box.pageSize
            guard liveStage.width > 1, liveStage.height > 1 else { return event }

            if event.modifierFlags.contains(.command) {
                let factor: CGFloat = event.scrollingDeltaY >= 0 ? 1.06 : 0.94
                let center = CGPoint(x: liveStage.width * 0.5, y: liveStage.height * 0.5)
                vp.setScale(vp.scale * factor, anchor: center, pageSize: livePage, viewportSize: liveStage)
                return nil
            } else if vp.canPan(pageSize: livePage, viewportSize: liveStage) {
                let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 8.0
                vp.pan(
                    by: CGSize(
                        width: event.scrollingDeltaX * multiplier,
                        height: event.scrollingDeltaY * multiplier
                    ),
                    pageSize: livePage,
                    viewportSize: liveStage
                )
                return nil
            }
            return event
        }
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    private func loadStrokes() {
        strokes = resolvedMacNotebookStrokes(store: store, notebookID: notebookID, pageIndex: pageIndex)
        hasLoadedStrokes = true
        undoStack.removeAll()
        redoStack.removeAll()
        activeStroke = nil
        syncUndoState()
    }

    private func persistStrokes() {
        store.savePortableStrokes(strokes, notebookID: notebookID, pageIndex: pageIndex)
        syncUndoState()
    }

    private func eraseNear(paperPoint: CGPoint) {
        let hitRadius: CGFloat = 14 / max(viewport.scale, 1.0)
        let before = strokes.count
        let remaining = strokes.filter { stroke in
            !stroke.points.contains { np in
                let px = CGFloat(np.x) * pageSize.width
                let py = CGFloat(np.y) * pageSize.height
                return hypot(px - paperPoint.x, py - paperPoint.y) <= hitRadius
            }
        }
        if remaining.count != before {
            undoStack.append(strokes)
            redoStack.removeAll()
            strokes = remaining
            persistStrokes()
        }
    }

    private func syncUndoState() {
        toolController.canUndo = !undoStack.isEmpty
        toolController.canRedo = !redoStack.isEmpty
    }
}

private func drawNotebookStroke(
    _ stroke: PortableInkStroke,
    in context: inout GraphicsContext,
    size: CGSize
) {
    guard !stroke.points.isEmpty else { return }
    var path = Path()
    let first = CGPoint(x: stroke.points[0].x * size.width, y: stroke.points[0].y * size.height)
    path.move(to: first)
    if stroke.points.count == 1 {
        path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
    } else {
        for i in 1..<stroke.points.count {
            let prev = CGPoint(x: stroke.points[i - 1].x * size.width, y: stroke.points[i - 1].y * size.height)
            let curr = CGPoint(x: stroke.points[i].x * size.width, y: stroke.points[i].y * size.height)
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = stroke.points.last {
            path.addLine(to: CGPoint(x: last.x * size.width, y: last.y * size.height))
        }
    }

    let lineWidth = max(1.1, CGFloat(stroke.widthRatio) * size.width)
    let opacity: Double = stroke.tool == .marker ? 0.34 : 0.92
    context.stroke(
        path,
        with: .color(Color(hex: stroke.color.hex, opacity: opacity)),
        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    )
}
#endif

// MARK: - Paper Template & Tone Picker Popover

struct NotePaperPickerView: View {
    @Binding var template: NotePaperTemplate
    @Binding var tone: NotePaperTone
    let theme: ReaderTheme
    var popoverWidth: CGFloat? = 296

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("纸张材质")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                ForEach(NotePaperTemplate.allCases) { item in
                    let selected = template == item
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            template = item
                        }
                    } label: {
                        VStack(spacing: 6) {
                            NotePaperBackgroundView(template: item, tone: tone, isThumbnail: true)
                                .frame(height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            selected ? theme.accentColor : theme.inkColor.opacity(0.14),
                                            lineWidth: selected ? 2 : 0.8
                                        )
                                }

                            Text(item.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? theme.accentColor : theme.inkColor)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()
                .opacity(0.25)

            Text("纸张色调")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            HStack(spacing: 10) {
                ForEach(NotePaperTone.allCases) { item in
                    let selected = tone == item
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            tone = item
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(item.backgroundColor)
                                .frame(width: 28, height: 28)
                                .overlay {
                                    Circle()
                                        .strokeBorder(
                                            selected ? theme.accentColor : theme.inkColor.opacity(0.20),
                                            lineWidth: selected ? 2.2 : 0.9
                                        )
                                }
                            Text(item.title)
                                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? theme.accentColor : theme.secondaryInkColor)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(popoverWidth != nil ? 16 : 0)
        .frame(width: popoverWidth)
        .frame(maxWidth: popoverWidth == nil ? .infinity : nil, alignment: .leading)
    }
}

// MARK: - Create Notebook Sheet (Used in Library & Sidebar)

struct CreateNotebookSheet: View {
    let defaultTitle: String
    let theme: ReaderTheme
    let onCreate: (String, NotePaperTemplate, NotePaperTone) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var template: NotePaperTemplate = .lined
    @State private var tone: NotePaperTone = .warmCream

    init(
        defaultTitle: String = "",
        theme: ReaderTheme,
        onCreate: @escaping (String, NotePaperTemplate, NotePaperTone) -> Void
    ) {
        self.defaultTitle = defaultTitle
        self.theme = theme
        self.onCreate = onCreate
        _title = State(initialValue: defaultTitle)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("笔记名称")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)

                        TextField("输入笔记名称（留空自动命名）", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(theme.inkColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(theme.inkColor.opacity(0.05))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(theme.inkColor.opacity(0.10), lineWidth: 0.8)
                                    }
                            }
                    }

                    // Live paper preview
                    VStack(alignment: .leading, spacing: 7) {
                        Text("纸张预览")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)

                        NotePaperBackgroundView(template: template, tone: tone)
                            .frame(height: 128)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.inkColor.opacity(0.12), lineWidth: 0.8)
                            }
                            .overlay(alignment: .bottomTrailing) {
                                Text("\(template.title) · \(tone.title)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(tone.inkColor.opacity(0.70))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(tone.backgroundColor.opacity(0.85)))
                                    .padding(10)
                            }
                    }

                    NotePaperPickerView(template: $template, tone: $tone, theme: theme, popoverWidth: nil)
                }
                .padding(20)
            }
            .background(theme.backgroundColor.ignoresSafeArea())
            .navigationTitle("新建手写笔记")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        onCreate(title, template, tone)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }
}

// MARK: - Bind Note Picker Sheet (For Book or Annotation)

struct BindNotePickerSheet: View {
    let headerTitle: String
    let subtitle: String?
    let suggestedNewTitle: String
    let currentLinkedNotebookID: UUID?
    let notebooks: [ReaderNotebook]
    let theme: ReaderTheme
    let onBindExisting: (UUID) -> Void
    let onCreateAndBind: (String, NotePaperTemplate, NotePaperTone) -> Void
    let onUnbind: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var mode: PickerMode = .existing
    @State private var newTitle: String
    @State private var newTemplate: NotePaperTemplate = .lined
    @State private var newTone: NotePaperTone = .warmCream

    private enum PickerMode: String, CaseIterable, Identifiable {
        case existing = "已有笔记"
        case create = "新建笔记"
        var id: String { rawValue }
        var title: String { L10n.tr(rawValue) }
    }

    init(
        headerTitle: String,
        subtitle: String? = nil,
        suggestedNewTitle: String,
        currentLinkedNotebookID: UUID?,
        notebooks: [ReaderNotebook],
        theme: ReaderTheme,
        onBindExisting: @escaping (UUID) -> Void,
        onCreateAndBind: @escaping (String, NotePaperTemplate, NotePaperTone) -> Void,
        onUnbind: (() -> Void)? = nil
    ) {
        self.headerTitle = headerTitle
        self.subtitle = subtitle
        self.suggestedNewTitle = suggestedNewTitle
        self.currentLinkedNotebookID = currentLinkedNotebookID
        self.notebooks = notebooks
        self.theme = theme
        self.onBindExisting = onBindExisting
        self.onCreateAndBind = onCreateAndBind
        self.onUnbind = onUnbind
        _newTitle = State(initialValue: suggestedNewTitle)
        _mode = State(initialValue: notebooks.isEmpty ? .create : .existing)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                }

                Picker("模式", selection: $mode) {
                    ForEach(PickerMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)

                if mode == .existing {
                    if notebooks.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "note.text")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                            Text("还没有已有笔记")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                            Button("去新建一篇笔记") {
                                mode = .create
                            }
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(24)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(notebooks) { notebook in
                                    let isBound = notebook.id == currentLinkedNotebookID
                                    Button {
                                        onBindExisting(notebook.id)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 12) {
                                            NotePaperBackgroundView(
                                                template: notebook.paperTemplate,
                                                tone: notebook.paperTone,
                                                isThumbnail: true
                                            )
                                            .frame(width: 38, height: 48)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(theme.inkColor.opacity(0.14), lineWidth: 0.7)
                                            }

                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(notebook.title)
                                                    .font(.system(size: 14.5, weight: .semibold))
                                                    .foregroundStyle(theme.inkColor)
                                                    .lineLimit(1)
                                                Text("\(notebook.paperTemplate.title) · \(notebook.paperTone.title) · \(notebook.pageCount) 页")
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(theme.secondaryInkColor)
                                            }

                                            Spacer()

                                            if isBound {
                                                Label("已绑定", systemImage: "checkmark.circle.fill")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(theme.accentColor)
                                            } else {
                                                Image(systemName: "link.badge.plus")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(theme.secondaryInkColor)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(isBound ? theme.accentColor.opacity(0.08) : theme.pageColor.opacity(0.7))
                                                .overlay {
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(
                                                            isBound ? theme.accentColor.opacity(0.45) : theme.inkColor.opacity(0.08),
                                                            lineWidth: 0.8
                                                        )
                                                }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.bottom, 18)
                        }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            TextField("输入笔记名称", text: $newTitle)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(theme.inkColor)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(theme.inkColor.opacity(0.05))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(theme.inkColor.opacity(0.10), lineWidth: 0.8)
                                        }
                                }

                            NotePaperPickerView(template: $newTemplate, tone: $newTone, theme: theme, popoverWidth: nil)

                            Button {
                                onCreateAndBind(newTitle, newTemplate, newTone)
                                dismiss()
                            } label: {
                                Text("新建并绑定笔记")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 6)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                    }
                }
            }
            .background(theme.backgroundColor.ignoresSafeArea())
            .navigationTitle(headerTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if currentLinkedNotebookID != nil, let onUnbind {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("解除绑定", role: .destructive) {
                            onUnbind()
                            dismiss()
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }
}
