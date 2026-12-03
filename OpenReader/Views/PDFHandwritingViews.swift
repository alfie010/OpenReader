import SwiftUI
#if canImport(PencilKit) && canImport(UIKit)
import PencilKit
import UIKit
#endif

/// Shared coordinate metrics expanding each PDF page's handwriting canvas into
/// surrounding margins on all four sides so users can write freely on the background
/// while keeping canonical `(0, 0)` anchored at the PDF page's top-left corner.
enum PDFCanvasMetrics {
    static let marginFactor: CGFloat = 0.60

    static func expandedSize(for pageSize: CGSize) -> CGSize {
        CGSize(
            width: pageSize.width * (1 + marginFactor * 2),
            height: pageSize.height * (1 + marginFactor * 2)
        )
    }

    static func pageOriginInExpanded(for pageSize: CGSize) -> CGPoint {
        CGPoint(
            x: pageSize.width * marginFactor,
            y: pageSize.height * marginFactor
        )
    }

    static func expandedCanonicalRect(for canonicalPageSize: CGSize) -> CGRect {
        let padX = canonicalPageSize.width * marginFactor
        let padY = canonicalPageSize.height * marginFactor
        return CGRect(
            x: -padX,
            y: -padY,
            width: canonicalPageSize.width + padX * 2,
            height: canonicalPageSize.height + padY * 2
        )
    }
}

enum TXTCanvasMetrics {
    static let canonicalSize = CGSize(width: 1000, height: 1000)
}

@Observable
@MainActor
final class HandwritingToolController {
    private static let pencilDetectedDefaultsKey = "openreader.handwriting.hasDetectedPencil"

    var tool: HandwritingToolKind = .pen
    var inkColor: HandwritingInkColor = .crimson
    var weight: HandwritingStrokeWeight = .medium
    /// When `false` on iPadOS, PencilKit uses `.pencilOnly` so fingers always zoom/pan/turn pages.
    var allowFingerDrawing = false
    /// Set to `true` automatically once Apple Pencil touches or hovers over a canvas.
    var hasDetectedPencil = false
    /// Tracks whether the user explicitly tapped the finger-drawing toggle in this session.
    var userManuallyEnabledFingerDrawing = false
    var undoToken = 0
    var redoToken = 0
    var clearToken = 0
    var canUndo = false
    var canRedo = false

    static var hasDetectedPencilGlobally: Bool {
        get { UserDefaults.standard.bool(forKey: pencilDetectedDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: pencilDetectedDefaultsKey) }
    }

    static var prefersPencilOnly: Bool {
        #if canImport(UIKit)
        return UIPencilInteraction.prefersPencilOnlyDrawing || hasDetectedPencilGlobally
        #else
        return false
        #endif
    }

    func applyDefaultFingerDrawingPolicy() {
        #if canImport(UIKit)
        if Self.prefersPencilOnly || hasDetectedPencil {
            allowFingerDrawing = false
        } else {
            allowFingerDrawing = true
        }
        #else
        allowFingerDrawing = true
        #endif
    }

    func registerPencilDetected() {
        hasDetectedPencil = true
        Self.hasDetectedPencilGlobally = true
        if allowFingerDrawing && !userManuallyEnabledFingerDrawing {
            allowFingerDrawing = false
        }
    }

    func toggleFingerDrawingManually() {
        allowFingerDrawing.toggle()
        userManuallyEnabledFingerDrawing = allowFingerDrawing
    }

    func triggerUndo() { undoToken &+= 1 }
    func triggerRedo() { redoToken &+= 1 }
    func triggerClear() { clearToken &+= 1 }
}

// MARK: - Floating Handwriting Toolbar

struct HandwritingToolbar: View {
    @Bindable var controller: HandwritingToolController
    let theme: ReaderTheme
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Tool picker: Pen, Marker, Eraser
            HStack(spacing: 2) {
                ForEach(HandwritingToolKind.allCases) { kind in
                    Button {
                        controller.tool = kind
                    } label: {
                        Image(systemName: kind.systemImage)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(
                                controller.tool == kind ? theme.pageColor : theme.inkColor
                            )
                            .frame(width: 32, height: 30)
                            .background {
                                if controller.tool == kind {
                                    Capsule().fill(theme.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.title)
                }
            }

            if controller.tool != .eraser {
                divider

                // Ink colors
                HStack(spacing: 6) {
                    ForEach(HandwritingInkColor.allCases) { color in
                        Button {
                            controller.inkColor = color
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: color.hex))
                                    .frame(width: 18, height: 18)
                                if controller.inkColor == color {
                                    Circle()
                                        .strokeBorder(theme.inkColor, lineWidth: 1.7)
                                        .frame(width: 23, height: 23)
                                }
                            }
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.title)
                    }
                }

                divider

                // Stroke weights
                HStack(spacing: 2) {
                    ForEach(HandwritingStrokeWeight.allCases) { weight in
                        Button {
                            controller.weight = weight
                        } label: {
                            Circle()
                                .fill(controller.weight == weight ? theme.accentColor : theme.inkColor.opacity(0.45))
                                .frame(width: weight.dotDiameter, height: weight.dotDiameter)
                                .frame(width: 22, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(weight.rawValue)
                    }
                }
            }

            #if canImport(UIKit)
            divider

            // Finger-drawing toggle (off = Pencil-only so fingers always zoom & pan)
            Button {
                controller.toggleFingerDrawingManually()
            } label: {
                Image(systemName: controller.allowFingerDrawing ? "hand.draw.fill" : "hand.draw")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(
                        controller.allowFingerDrawing ? theme.accentColor : theme.inkColor.opacity(0.50)
                    )
                    .frame(width: 30, height: 30)
                    .background {
                        if controller.allowFingerDrawing {
                            Circle().fill(theme.accentColor.opacity(0.14))
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.allowFingerDrawing ? "关闭手指绘制（改为仅 Pencil 绘制）" : "开启手指绘制")
            #endif

            divider

            // Undo / Redo / Clear
            HStack(spacing: 2) {
                Button {
                    controller.triggerUndo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .opacity(controller.canUndo ? 1 : 0.32)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!controller.canUndo)
                .accessibilityLabel("撤销")

                Button {
                    controller.triggerRedo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .opacity(controller.canRedo ? 1 : 0.32)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!controller.canRedo)
                .accessibilityLabel("重做")

                Button {
                    controller.triggerClear()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.84))
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空本页手写")
            }

            divider

            Button(action: onDone) {
                Text("完成")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.inkColor.opacity(0.12))
            .frame(width: 0.8, height: 18)
    }
}

// MARK: - iOS / iPadOS Static PencilKit Overlay (Margin-Expanded)

#if canImport(PencilKit) && canImport(UIKit)
struct PDFHandwritingStaticOverlay: View {
    let drawingData: Data?
    let canonicalPageSize: CGSize
    let displaySize: CGSize
    var renderZoomScale: CGFloat = 1.0
    let revision: Int

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let drawingData,
           canonicalPageSize.width > 1,
           canonicalPageSize.height > 1,
           displaySize.width > 1,
           displaySize.height > 1,
           let drawing = try? PKDrawing(data: drawingData),
           !drawing.strokes.isEmpty {
            let expandedRect = PDFCanvasMetrics.expandedCanonicalRect(for: canonicalPageSize)
            let expandedDisplay = PDFCanvasMetrics.expandedSize(for: displaySize)
            let maxDimension = max(expandedRect.width, expandedRect.height, 1)
            let renderScale = min(displayScale * max(1.0, renderZoomScale), 3400 / maxDimension, 3.0)
            let image = drawing.image(
                from: expandedRect,
                scale: max(1.0, renderScale)
            )
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: expandedDisplay.width, height: expandedDisplay.height)
                .allowsHitTesting(false)
        }
    }
}

enum TXTHandwritingTransform {
    static func toScreen(_ canonical: PKDrawing, map: TXTPageHandwritingMap) -> PKDrawing {
        guard !canonical.strokes.isEmpty else { return PKDrawing() }
        if !map.isSplitTwoColumn {
            return canonical.transformed(using: map.normalizedToScreenTransform(isBottom: false))
        }
        let splitNormY = map.splitNormalizedY
        let topXform = map.normalizedToScreenTransform(isBottom: false)
        let botXform = map.normalizedToScreenTransform(isBottom: true)
        var topStrokes: [PKStroke] = []
        var botStrokes: [PKStroke] = []
        for stroke in canonical.strokes {
            if stroke.renderBounds.midY < splitNormY {
                topStrokes.append(stroke)
            } else {
                botStrokes.append(stroke)
            }
        }
        var combined: [PKStroke] = []
        combined.reserveCapacity(canonical.strokes.count)
        if !topStrokes.isEmpty {
            combined.append(contentsOf: PKDrawing(strokes: topStrokes).transformed(using: topXform).strokes)
        }
        if !botStrokes.isEmpty {
            combined.append(contentsOf: PKDrawing(strokes: botStrokes).transformed(using: botXform).strokes)
        }
        return PKDrawing(strokes: combined)
    }

    static func toCanonical(_ screen: PKDrawing, map: TXTPageHandwritingMap) -> PKDrawing {
        guard !screen.strokes.isEmpty else { return PKDrawing() }
        if !map.isSplitTwoColumn {
            return screen.transformed(using: map.screenToNormalizedTransform(isRightColumn: false))
        }
        let spineX = map.spineScreenX
        let leftXform = map.screenToNormalizedTransform(isRightColumn: false)
        let rightXform = map.screenToNormalizedTransform(isRightColumn: true)
        var leftStrokes: [PKStroke] = []
        var rightStrokes: [PKStroke] = []
        for stroke in screen.strokes {
            if stroke.renderBounds.midX < spineX {
                leftStrokes.append(stroke)
            } else {
                rightStrokes.append(stroke)
            }
        }
        var combined: [PKStroke] = []
        combined.reserveCapacity(screen.strokes.count)
        if !leftStrokes.isEmpty {
            combined.append(contentsOf: PKDrawing(strokes: leftStrokes).transformed(using: leftXform).strokes)
        }
        if !rightStrokes.isEmpty {
            combined.append(contentsOf: PKDrawing(strokes: rightStrokes).transformed(using: rightXform).strokes)
        }
        return PKDrawing(strokes: combined)
    }
}

struct TXTHandwritingStaticOverlay: View {
    let drawingData: Data?
    let displaySize: CGSize
    let handwritingMap: TXTPageHandwritingMap?
    let revision: Int

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let drawingData,
           displaySize.width > 1,
           displaySize.height > 1,
           let drawing = try? PKDrawing(data: drawingData),
           !drawing.strokes.isEmpty {
            let image: UIImage = {
                if let map = handwritingMap {
                    let screenDrawing = TXTHandwritingTransform.toScreen(drawing, map: map)
                    return screenDrawing.image(
                        from: CGRect(origin: .zero, size: displaySize),
                        scale: min(displayScale, 2.5)
                    )
                }
                return drawing.image(
                    from: CGRect(origin: .zero, size: TXTCanvasMetrics.canonicalSize),
                    scale: min(displayScale, 2.5)
                )
            }()
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: displaySize.width, height: displaySize.height)
                .allowsHitTesting(false)
        }
    }
}

#else

// MARK: - macOS Freehand Ink Overlay & Live Canvas (Margin-Expanded)

struct PDFHandwritingStaticOverlay: View {
    let strokes: [PortableInkStroke]
    let displaySize: CGSize

    var body: some View {
        if !strokes.isEmpty, displaySize.width > 1, displaySize.height > 1 {
            let expanded = PDFCanvasMetrics.expandedSize(for: displaySize)
            let origin = PDFCanvasMetrics.pageOriginInExpanded(for: displaySize)
            Canvas { context, _ in
                for stroke in strokes {
                    drawStroke(stroke, in: &context, pageSize: displaySize, pageOrigin: origin)
                }
            }
            .frame(width: expanded.width, height: expanded.height)
            .allowsHitTesting(false)
        }
    }
}

struct TXTHandwritingStaticOverlay: View {
    let strokes: [PortableInkStroke]
    let displaySize: CGSize
    var handwritingMap: TXTPageHandwritingMap? = nil

    var body: some View {
        if !strokes.isEmpty, displaySize.width > 1, displaySize.height > 1 {
            Canvas { context, _ in
                for stroke in strokes {
                    if let map = handwritingMap {
                        drawMappedTXTStroke(stroke, in: &context, map: map)
                    } else {
                        drawStroke(stroke, in: &context, pageSize: displaySize, pageOrigin: .zero)
                    }
                }
            }
            .frame(width: displaySize.width, height: displaySize.height)
            .allowsHitTesting(false)
        }
    }
}

struct TXTHandwritingLiveCanvas: View {
    let bookID: UUID
    let pageIndex: Int
    let displaySize: CGSize
    var handwritingMap: TXTPageHandwritingMap? = nil
    let store: PDFDrawingStore
    var toolController: HandwritingToolController

    @State private var strokes: [PortableInkStroke] = []
    @State private var redoStack: [[PortableInkStroke]] = []
    @State private var undoStack: [[PortableInkStroke]] = []
    @State private var activeStroke: PortableInkStroke?

    var body: some View {
        Canvas { context, _ in
            for stroke in strokes {
                if let map = handwritingMap {
                    drawMappedTXTStroke(stroke, in: &context, map: map)
                } else {
                    drawStroke(stroke, in: &context, pageSize: displaySize, pageOrigin: .zero)
                }
            }
            if let activeStroke {
                if let map = handwritingMap {
                    drawMappedTXTStroke(activeStroke, in: &context, map: map)
                } else {
                    drawStroke(activeStroke, in: &context, pageSize: displaySize, pageOrigin: .zero)
                }
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    let pt: NormalizedPoint
                    if let map = handwritingMap {
                        let norm = map.normalizedPoint(fromScreen: value.location)
                        pt = NormalizedPoint(
                            x: Double(norm.x / TXTCanvasMetrics.canonicalSize.width),
                            y: Double(norm.y / TXTCanvasMetrics.canonicalSize.height)
                        )
                    } else {
                        let nx = Double(min(max(value.location.x / max(displaySize.width, 1), 0), 1))
                        let ny = Double(min(max(value.location.y / max(displaySize.height, 1), 0), 1))
                        pt = NormalizedPoint(x: nx, y: ny)
                    }

                    if toolController.tool == .eraser {
                        eraseNear(point: value.location)
                    } else if activeStroke == nil {
                        let baseWidth = toolController.tool == .marker
                            ? toolController.weight.markerWidth
                            : toolController.weight.penWidth
                        let denom = handwritingMap?.canonicalSize.width ?? max(displaySize.width, 1)
                        let ratio = Double(baseWidth / max(denom, 1))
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
        .onAppear { loadStrokes() }
        .onChange(of: pageIndex) { _, _ in loadStrokes() }
        .onChange(of: toolController.undoToken) { _, _ in
            guard let previous = undoStack.popLast() else { return }
            redoStack.append(strokes)
            strokes = previous
            persistStrokes()
        }
        .onChange(of: toolController.redoToken) { _, _ in
            guard let next = redoStack.popLast() else { return }
            undoStack.append(strokes)
            strokes = next
            persistStrokes()
        }
        .onChange(of: toolController.clearToken) { _, _ in
            guard !strokes.isEmpty else { return }
            undoStack.append(strokes)
            redoStack.removeAll()
            strokes.removeAll()
            persistStrokes()
        }
    }

    private func loadStrokes() {
        strokes = store.portableStrokes(bookID: bookID, pageIndex: pageIndex)
        undoStack.removeAll()
        redoStack.removeAll()
        activeStroke = nil
        syncUndoState()
    }

    private func persistStrokes() {
        store.savePortableStrokes(strokes, bookID: bookID, pageIndex: pageIndex)
        syncUndoState()
    }

    private func eraseNear(point: CGPoint) {
        let hitRadius: CGFloat = 14
        let beforeCount = strokes.count
        let remaining = strokes.filter { stroke in
            !stroke.points.contains { np in
                let screenPt: CGPoint
                if let map = handwritingMap {
                    let normPt = CGPoint(
                        x: CGFloat(np.x) * TXTCanvasMetrics.canonicalSize.width,
                        y: CGFloat(np.y) * TXTCanvasMetrics.canonicalSize.height
                    )
                    screenPt = map.screenPoint(fromNormalized: normPt)
                } else {
                    screenPt = CGPoint(
                        x: CGFloat(np.x) * displaySize.width,
                        y: CGFloat(np.y) * displaySize.height
                    )
                }
                return hypot(screenPt.x - point.x, screenPt.y - point.y) <= hitRadius
            }
        }
        if remaining.count != beforeCount {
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

struct PDFHandwritingLiveCanvas: View {
    let bookID: UUID
    let pageIndex: Int
    let canonicalPageSize: CGSize
    let displaySize: CGSize
    let store: PDFDrawingStore
    var toolController: HandwritingToolController

    @State private var strokes: [PortableInkStroke] = []
    @State private var redoStack: [[PortableInkStroke]] = []
    @State private var undoStack: [[PortableInkStroke]] = []
    @State private var activeStroke: PortableInkStroke?

    var body: some View {
        let expanded = PDFCanvasMetrics.expandedSize(for: displaySize)
        let origin = PDFCanvasMetrics.pageOriginInExpanded(for: displaySize)

        Canvas { context, _ in
            for stroke in strokes {
                drawStroke(stroke, in: &context, pageSize: displaySize, pageOrigin: origin)
            }
            if let activeStroke {
                drawStroke(activeStroke, in: &context, pageSize: displaySize, pageOrigin: origin)
            }
        }
        .frame(width: expanded.width, height: expanded.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    // Normalize relative to PDF page top-left without clamping to [0, 1]
                    // so strokes can extend freely into the surrounding background margins.
                    let nx = Double((value.location.x - origin.x) / max(displaySize.width, 1))
                    let ny = Double((value.location.y - origin.y) / max(displaySize.height, 1))
                    let pt = NormalizedPoint(x: nx, y: ny)

                    if toolController.tool == .eraser {
                        eraseNear(point: value.location, pageOrigin: origin)
                    } else if activeStroke == nil {
                        let baseWidth = toolController.tool == .marker
                            ? toolController.weight.markerWidth
                            : toolController.weight.penWidth
                        let ratio = Double(baseWidth / max(displaySize.width, 1))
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
        .onAppear {
            loadStrokes()
        }
        .onChange(of: pageIndex) { _, _ in
            loadStrokes()
        }
        .onChange(of: toolController.undoToken) { _, _ in
            guard let previous = undoStack.popLast() else { return }
            redoStack.append(strokes)
            strokes = previous
            persistStrokes()
        }
        .onChange(of: toolController.redoToken) { _, _ in
            guard let next = redoStack.popLast() else { return }
            undoStack.append(strokes)
            strokes = next
            persistStrokes()
        }
        .onChange(of: toolController.clearToken) { _, _ in
            guard !strokes.isEmpty else { return }
            undoStack.append(strokes)
            redoStack.removeAll()
            strokes.removeAll()
            persistStrokes()
        }
    }

    private func loadStrokes() {
        strokes = store.portableStrokes(bookID: bookID, pageIndex: pageIndex)
        undoStack.removeAll()
        redoStack.removeAll()
        activeStroke = nil
        syncUndoState()
    }

    private func persistStrokes() {
        store.savePortableStrokes(strokes, bookID: bookID, pageIndex: pageIndex)
        syncUndoState()
    }

    private func eraseNear(point: CGPoint, pageOrigin: CGPoint) {
        let hitRadius: CGFloat = 14
        let beforeCount = strokes.count
        let remaining = strokes.filter { stroke in
            !stroke.points.contains { np in
                let px = pageOrigin.x + CGFloat(np.x) * displaySize.width
                let py = pageOrigin.y + CGFloat(np.y) * displaySize.height
                return hypot(px - point.x, py - point.y) <= hitRadius
            }
        }
        if remaining.count != beforeCount {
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

private func drawMappedTXTStroke(
    _ stroke: PortableInkStroke,
    in context: inout GraphicsContext,
    map: TXTPageHandwritingMap
) {
    guard !stroke.points.isEmpty else { return }
    let screenPoints = stroke.points.map { np -> CGPoint in
        let normPt = CGPoint(
            x: CGFloat(np.x) * TXTCanvasMetrics.canonicalSize.width,
            y: CGFloat(np.y) * TXTCanvasMetrics.canonicalSize.height
        )
        return map.screenPoint(fromNormalized: normPt)
    }
    var path = Path()
    path.move(to: screenPoints[0])
    if screenPoints.count == 1 {
        path.addLine(to: CGPoint(x: screenPoints[0].x + 0.5, y: screenPoints[0].y + 0.5))
    } else {
        for i in 1..<screenPoints.count {
            let prev = screenPoints[i - 1]
            let curr = screenPoints[i]
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let lastPt = screenPoints.last {
            path.addLine(to: lastPt)
        }
    }

    let lineWidth = max(1.2, CGFloat(stroke.widthRatio) * map.canonicalSize.width * map.inkScale)
    let opacity: Double = stroke.tool == .marker ? 0.34 : 0.92
    let strokeStyle = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    context.stroke(path, with: .color(Color(hex: stroke.color.hex, opacity: opacity)), style: strokeStyle)
}

private func drawStroke(
    _ stroke: PortableInkStroke,
    in context: inout GraphicsContext,
    pageSize: CGSize,
    pageOrigin: CGPoint
) {
    guard !stroke.points.isEmpty else { return }
    var path = Path()
    let first = CGPoint(
        x: pageOrigin.x + stroke.points[0].x * pageSize.width,
        y: pageOrigin.y + stroke.points[0].y * pageSize.height
    )
    path.move(to: first)
    if stroke.points.count == 1 {
        path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
    } else {
        for i in 1..<stroke.points.count {
            let prev = CGPoint(
                x: pageOrigin.x + stroke.points[i - 1].x * pageSize.width,
                y: pageOrigin.y + stroke.points[i - 1].y * pageSize.height
            )
            let curr = CGPoint(
                x: pageOrigin.x + stroke.points[i].x * pageSize.width,
                y: pageOrigin.y + stroke.points[i].y * pageSize.height
            )
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let lastPt = stroke.points.last {
            path.addLine(to: CGPoint(
                x: pageOrigin.x + lastPt.x * pageSize.width,
                y: pageOrigin.y + lastPt.y * pageSize.height
            ))
        }
    }

    let lineWidth = max(1.2, CGFloat(stroke.widthRatio) * pageSize.width)
    let opacity: Double = stroke.tool == .marker ? 0.34 : 0.92
    let strokeStyle = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    context.stroke(path, with: .color(Color(hex: stroke.color.hex, opacity: opacity)), style: strokeStyle)
}
#endif
