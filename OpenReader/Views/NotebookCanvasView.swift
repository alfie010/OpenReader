import SwiftUI
#if canImport(PencilKit) && canImport(UIKit)
import PencilKit
import UIKit
#endif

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
                let scale = size.width / NotebookCanvasMetrics.canonicalSize.width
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
                    let spacing = max(isThumbnail ? 5.5 : 22, 42 * scale)
                    let topInset = max(isThumbnail ? 8 : 34, 88 * scale)
                    let sideInset = max(isThumbnail ? 4 : 18, 44 * scale)
                    let strokeWidth = max(0.5, (isThumbnail ? 0.55 : 0.85))

                    var lines = Path()
                    var y = topInset
                    while y < size.height - spacing * 0.4 {
                        lines.move(to: CGPoint(x: sideInset, y: y))
                        lines.addLine(to: CGPoint(x: size.width - sideInset, y: y))
                        y += spacing
                    }
                    context.stroke(lines, with: .color(lineColor.opacity(0.68)), lineWidth: strokeWidth)

                    // Subtle vertical left margin line
                    let marginX = max(sideInset + 10, size.width * 0.115)
                    var margin = Path()
                    margin.move(to: CGPoint(x: marginX, y: 0))
                    margin.addLine(to: CGPoint(x: marginX, y: size.height))
                    context.stroke(margin, with: .color(accentColor.opacity(0.42)), lineWidth: strokeWidth)

                case .grid:
                    let step = max(isThumbnail ? 6.5 : 18, 36 * scale)
                    let thinWidth = max(0.45, (isThumbnail ? 0.45 : 0.65))
                    let majorWidth = max(0.65, (isThumbnail ? 0.65 : 1.0))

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
                    let step = max(isThumbnail ? 7 : 20, 38 * scale)
                    let radius = max(isThumbnail ? 0.65 : 1.15, 2.0 * scale)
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
                    let headerY = size.height * 0.12
                    let summaryY = size.height * 0.80
                    let cueX = size.width * 0.28
                    let spacing = max(isThumbnail ? 5.5 : 22, 40 * scale)
                    let lineW = max(0.5, isThumbnail ? 0.55 : 0.85)
                    let dividerW = max(0.8, isThumbnail ? 0.8 : 1.35)

                    // Ruled lines inside main note area
                    var notesLines = Path()
                    var y = headerY + spacing
                    while y < summaryY - spacing * 0.35 {
                        notesLines.move(to: CGPoint(x: cueX + (isThumbnail ? 2 : 10), y: y))
                        notesLines.addLine(to: CGPoint(x: size.width - (isThumbnail ? 4 : 18), y: y))
                        y += spacing
                    }
                    // Summary lines
                    var sy = summaryY + spacing
                    while sy < size.height - spacing * 0.35 {
                        notesLines.move(to: CGPoint(x: isThumbnail ? 4 : 18, y: sy))
                        notesLines.addLine(to: CGPoint(x: size.width - (isThumbnail ? 4 : 18), y: sy))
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

// MARK: - Live Handwritable Notebook Page Canvas

struct NotebookPageCanvasView: View {
    let notebookID: UUID
    let pageIndex: Int
    let paperTemplate: NotePaperTemplate
    let paperTone: NotePaperTone
    let store: NotebookStore
    var toolController: HandwritingToolController
    var interactive: Bool = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                NotePaperBackgroundView(template: paperTemplate, tone: paperTone)

                #if canImport(PencilKit) && canImport(UIKit)
                if interactive {
                    NotebookPKCanvasRepresentable(
                        notebookID: notebookID,
                        pageIndex: pageIndex,
                        displaySize: size,
                        isDarkPaper: paperTone.isDark,
                        store: store,
                        toolController: toolController
                    )
                } else {
                    NotebookPKStaticOverlay(
                        drawingData: store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
                        displaySize: size,
                        revision: store.drawingRevision
                    )
                }
                #else
                if interactive {
                    NotebookMacInkCanvas(
                        notebookID: notebookID,
                        pageIndex: pageIndex,
                        displaySize: size,
                        store: store,
                        toolController: toolController
                    )
                } else {
                    NotebookMacStaticOverlay(
                        strokes: store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex),
                        displaySize: size
                    )
                }
                #endif
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }
}

// MARK: - iOS / iPadOS PencilKit Notebook Canvas

#if canImport(PencilKit) && canImport(UIKit)
private struct NotebookPKStaticOverlay: View {
    let drawingData: Data?
    let displaySize: CGSize
    let revision: Int

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let drawingData,
           displaySize.width > 1,
           displaySize.height > 1,
           let drawing = try? PKDrawing(data: drawingData),
           !drawing.strokes.isEmpty {
            let image = drawing.image(
                from: CGRect(origin: .zero, size: NotebookCanvasMetrics.canonicalSize),
                scale: min(displayScale, 2.5)
            )
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: displaySize.width, height: displaySize.height)
                .allowsHitTesting(false)
        }
    }
}

private final class NotebookPKCanvasView: PKCanvasView {
    var onLayoutReady: ((CGSize) -> Void)?
    private var lastReportedSize: CGSize = .zero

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
    let displaySize: CGSize
    let isDarkPaper: Bool
    let store: NotebookStore
    var toolController: HandwritingToolController

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, toolController: toolController)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = NotebookPKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.bouncesZoom = false
        canvas.delegate = context.coordinator
        canvas.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        context.coordinator.canvasView = canvas
        canvas.onLayoutReady = { [weak coordinator = context.coordinator] size in
            coordinator?.handleCanvasLayoutReady(size: size)
        }
        context.coordinator.configure(
            notebookID: notebookID,
            pageIndex: pageIndex,
            displaySize: displaySize,
            isDarkPaper: isDarkPaper
        )
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        context.coordinator.configure(
            notebookID: notebookID,
            pageIndex: pageIndex,
            displaySize: displaySize,
            isDarkPaper: isDarkPaper
        )
        context.coordinator.applyToolState()
        context.coordinator.handleActionTokens()
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        weak var canvasView: PKCanvasView?
        private let store: NotebookStore
        private let toolController: HandwritingToolController

        private var notebookID: UUID?
        private var pageIndex: Int = -1
        private var displaySize: CGSize = .zero
        private var isApplyingProgrammaticChange = false
        private var hasLoadedIntoLiveWindow = false

        private var lastUndoToken = 0
        private var lastRedoToken = 0
        private var lastClearToken = 0
        private var lastLoadedRevision = -1

        init(store: NotebookStore, toolController: HandwritingToolController) {
            self.store = store
            self.toolController = toolController
            self.lastUndoToken = toolController.undoToken
            self.lastRedoToken = toolController.redoToken
            self.lastClearToken = toolController.clearToken
        }

        func handleCanvasLayoutReady(size: CGSize) {
            displaySize = size
            loadCurrentDrawing(resetUndoHistory: !hasLoadedIntoLiveWindow)
        }

        func configure(notebookID: UUID, pageIndex: Int, displaySize: CGSize, isDarkPaper: Bool) {
            let pageChanged = self.notebookID != notebookID || self.pageIndex != pageIndex
            let effectiveSize = (canvasView?.bounds.width ?? 0) > 1 && (canvasView?.bounds.height ?? 0) > 1
                ? canvasView!.bounds.size
                : displaySize
            let sizeChanged = abs(self.displaySize.width - effectiveSize.width) > 0.5
                || abs(self.displaySize.height - effectiveSize.height) > 0.5
            let externalRevisionChanged = store.drawingRevision != lastLoadedRevision

            self.notebookID = notebookID
            self.pageIndex = pageIndex
            self.displaySize = effectiveSize

            if pageChanged {
                hasLoadedIntoLiveWindow = false
            }

            if canvasView?.window != nil && (pageChanged || sizeChanged || externalRevisionChanged || !hasLoadedIntoLiveWindow) {
                loadCurrentDrawing(resetUndoHistory: pageChanged)
            }
            _ = isDarkPaper
        }

        func applyToolState() {
            guard let canvas = canvasView else { return }
            canvas.drawingPolicy = toolController.allowFingerDrawing ? .anyInput : .pencilOnly

            let scaleX = max(displaySize.width, 1) / NotebookCanvasMetrics.canonicalSize.width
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
                  canvas.window != nil,
                  let notebookID
            else { return }
            let targetSize = (canvas.bounds.width > 1 && canvas.bounds.height > 1) ? canvas.bounds.size : displaySize
            guard targetSize.width > 1, targetSize.height > 1 else { return }
            displaySize = targetSize

            let canonicalDrawing: PKDrawing
            if let canonicalData = store.pkDrawingData(notebookID: notebookID, pageIndex: pageIndex),
               let decoded = try? PKDrawing(data: canonicalData) {
                canonicalDrawing = decoded
            } else {
                let portable = store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex)
                canonicalDrawing = portable.isEmpty ? PKDrawing() : Self.pkDrawing(from: portable)
            }
            let sx = targetSize.width / NotebookCanvasMetrics.canonicalSize.width
            let sy = targetSize.height / NotebookCanvasMetrics.canonicalSize.height
            let screenDrawing = canonicalDrawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))

            isApplyingProgrammaticChange = true
            canvas.contentSize = targetSize
            canvas.drawing = PKDrawing()
            canvas.drawing = screenDrawing
            canvas.setNeedsDisplay()
            if resetUndoHistory {
                canvas.undoManager?.removeAllActions()
            }
            isApplyingProgrammaticChange = false
            hasLoadedIntoLiveWindow = true
            lastLoadedRevision = store.drawingRevision
            syncUndoState()
        }

        private func saveCurrentDrawing() {
            guard let canvas = canvasView,
                  hasLoadedIntoLiveWindow,
                  let notebookID
            else { return }
            let targetSize = (canvas.bounds.width > 1 && canvas.bounds.height > 1) ? canvas.bounds.size : displaySize
            guard targetSize.width > 1, targetSize.height > 1 else { return }

            let sx = NotebookCanvasMetrics.canonicalSize.width / targetSize.width
            let sy = NotebookCanvasMetrics.canonicalSize.height / targetSize.height
            let canonical = canvas.drawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
            let data: Data? = canonical.strokes.isEmpty ? nil : canonical.dataRepresentation()
            let portable = Self.portableStrokes(from: canonical)
            store.savePKDrawingData(
                data,
                portableStrokes: portable,
                notebookID: notebookID,
                pageIndex: pageIndex
            )
            lastLoadedRevision = store.drawingRevision
        }

        private static func portableStrokes(from drawing: PKDrawing) -> [PortableInkStroke] {
            let canvasW = NotebookCanvasMetrics.canonicalSize.width
            let canvasH = NotebookCanvasMetrics.canonicalSize.height
            var result: [PortableInkStroke] = []
            result.reserveCapacity(drawing.strokes.count)

            for stroke in drawing.strokes {
                let interpolated = stroke.path.interpolatedPoints(by: .distance(4))
                var points: [NormalizedPoint] = []
                var maxSize: CGFloat = 0
                for pt in interpolated {
                    points.append(NormalizedPoint(
                        x: Double(pt.location.x / canvasW),
                        y: Double(pt.location.y / canvasH)
                    ))
                    maxSize = max(maxSize, max(pt.size.width, pt.size.height))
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

        private static func nearestInkColor(to uiColor: UIColor) -> HandwritingInkColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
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

private struct NotebookMacStaticOverlay: View {
    let strokes: [PortableInkStroke]
    let displaySize: CGSize

    var body: some View {
        if !strokes.isEmpty, displaySize.width > 1, displaySize.height > 1 {
            Canvas { context, _ in
                for stroke in strokes {
                    drawNotebookStroke(stroke, in: &context, size: displaySize)
                }
            }
            .frame(width: displaySize.width, height: displaySize.height)
            .allowsHitTesting(false)
        }
    }
}

private struct NotebookMacInkCanvas: View {
    let notebookID: UUID
    let pageIndex: Int
    let displaySize: CGSize
    let store: NotebookStore
    var toolController: HandwritingToolController

    @State private var strokes: [PortableInkStroke] = []
    @State private var undoStack: [[PortableInkStroke]] = []
    @State private var redoStack: [[PortableInkStroke]] = []
    @State private var activeStroke: PortableInkStroke?

    var body: some View {
        Canvas { context, _ in
            for stroke in strokes {
                drawNotebookStroke(stroke, in: &context, size: displaySize)
            }
            if let activeStroke {
                drawNotebookStroke(activeStroke, in: &context, size: displaySize)
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    let nx = Double(min(max(value.location.x / max(displaySize.width, 1), 0), 1))
                    let ny = Double(min(max(value.location.y / max(displaySize.height, 1), 0), 1))
                    let pt = NormalizedPoint(x: nx, y: ny)

                    if toolController.tool == .eraser {
                        eraseNear(point: value.location)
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
        .onAppear { loadStrokes() }
        .onChange(of: notebookID) { _, _ in loadStrokes() }
        .onChange(of: pageIndex) { _, _ in loadStrokes() }
        .onChange(of: store.drawingRevision) { _, _ in
            let latest = store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex)
            if latest != strokes {
                strokes = latest
            }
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
            guard !strokes.isEmpty else { return }
            undoStack.append(strokes)
            redoStack.removeAll()
            strokes.removeAll()
            persistStrokes()
        }
    }

    private func loadStrokes() {
        strokes = store.portableStrokes(notebookID: notebookID, pageIndex: pageIndex)
        undoStack.removeAll()
        redoStack.removeAll()
        activeStroke = nil
        syncUndoState()
    }

    private func persistStrokes() {
        store.savePortableStrokes(strokes, notebookID: notebookID, pageIndex: pageIndex)
        syncUndoState()
    }

    private func eraseNear(point: CGPoint) {
        let hitRadius: CGFloat = 14
        let before = strokes.count
        let remaining = strokes.filter { stroke in
            !stroke.points.contains { np in
                let px = CGFloat(np.x) * displaySize.width
                let py = CGFloat(np.y) * displaySize.height
                return hypot(px - point.x, py - point.y) <= hitRadius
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
                        Text(item.rawValue).tag(item)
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
