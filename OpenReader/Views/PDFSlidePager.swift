import SwiftUI
#if canImport(PencilKit) && canImport(UIKit)
import PencilKit
import UIKit
#endif

/// Shared zoom & pan state for PDF reading so the slide pager, PDF text locator,
/// annotation handles, and live handwriting canvas share exact geometry at any zoom level.
@Observable
@MainActor
final class PDFViewportState {
    static let minScale: CGFloat = 1.0
    static let maxScale: CGFloat = 4.0
    static let doubleTapScale: CGFloat = 2.2

    var scale: CGFloat = 1.0
    var settledScale: CGFloat = 1.0
    var panOffset: CGSize = .zero

    var isZoomed: Bool {
        scale > 1.01
    }

    var percentLabel: String {
        "\(Int((scale * 100).rounded()))%"
    }

    func clampedPan(
        _ proposed: CGSize,
        scale: CGFloat,
        basePageSize: CGSize,
        viewportSize: CGSize,
        contentHeight: CGFloat
    ) -> CGSize {
        guard scale > 1.005 else { return .zero }
        let scaledWidth = basePageSize.width * scale
        let scaledHeight = basePageSize.height * scale
        // Allow generous panning even into the margin area so users can write on
        // background margins comfortably while zoomed in.
        let marginAllowanceX = min(basePageSize.width * 0.28 * scale, 180)
        let marginAllowanceY = min(basePageSize.height * 0.16 * scale, 120)
        let maxX = max(marginAllowanceX * 0.4, (scaledWidth - max(1, viewportSize.width - 24)) / 2 + marginAllowanceX)
        let maxY = max(marginAllowanceY * 0.4, (scaledHeight - max(1, contentHeight)) / 2 + marginAllowanceY)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    func setZoom(
        to targetScale: CGFloat,
        anchor: CGPoint?,
        baseCenter: CGPoint,
        basePageSize: CGSize,
        viewportSize: CGSize,
        contentHeight: CGFloat,
        animated: Bool
    ) {
        let clampedScale = min(max(targetScale, Self.minScale), Self.maxScale)
        let newPan: CGSize
        if clampedScale <= 1.01 {
            newPan = .zero
        } else if let anchor, scale > 0.01 {
            let ratio = clampedScale / scale
            let currentCenter = CGPoint(
                x: baseCenter.x + panOffset.width,
                y: baseCenter.y + panOffset.height
            )
            let newCenter = CGPoint(
                x: anchor.x - (anchor.x - currentCenter.x) * ratio,
                y: anchor.y - (anchor.y - currentCenter.y) * ratio
            )
            let proposed = CGSize(
                width: newCenter.x - baseCenter.x,
                height: newCenter.y - baseCenter.y
            )
            newPan = clampedPan(
                proposed,
                scale: clampedScale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
        } else {
            newPan = clampedPan(
                panOffset,
                scale: clampedScale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
        }

        let finalScale = clampedScale <= 1.01 ? 1.0 : clampedScale
        if animated {
            withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                scale = finalScale
                panOffset = newPan
            }
        } else {
            scale = finalScale
            panOffset = newPan
        }
        commitSettledScale()
    }

    func toggleDoubleTapZoom(
        at point: CGPoint,
        baseCenter: CGPoint,
        basePageSize: CGSize,
        viewportSize: CGSize,
        contentHeight: CGFloat
    ) {
        let target: CGFloat = isZoomed ? 1.0 : Self.doubleTapScale
        setZoom(
            to: target,
            anchor: point,
            baseCenter: baseCenter,
            basePageSize: basePageSize,
            viewportSize: viewportSize,
            contentHeight: contentHeight,
            animated: true
        )
    }

    func stepZoom(
        by delta: CGFloat,
        baseCenter: CGPoint,
        basePageSize: CGSize,
        viewportSize: CGSize,
        contentHeight: CGFloat
    ) {
        let next = ((scale + delta) * 4).rounded() / 4
        setZoom(
            to: next,
            anchor: baseCenter,
            baseCenter: baseCenter,
            basePageSize: basePageSize,
            viewportSize: viewportSize,
            contentHeight: contentHeight,
            animated: true
        )
    }

    func restore(
        scale savedScale: Double,
        normalizedPanX: Double,
        normalizedPanY: Double,
        basePageSize: CGSize,
        viewportSize: CGSize,
        contentHeight: CGFloat
    ) {
        let clampedScale = min(max(CGFloat(savedScale), Self.minScale), Self.maxScale)
        guard clampedScale > 1.01, basePageSize.width > 1, basePageSize.height > 1 else {
            reset(animated: false)
            return
        }
        let proposed = CGSize(
            width: CGFloat(normalizedPanX) * basePageSize.width,
            height: CGFloat(normalizedPanY) * basePageSize.height
        )
        scale = clampedScale
        panOffset = clampedPan(
            proposed,
            scale: clampedScale,
            basePageSize: basePageSize,
            viewportSize: viewportSize,
            contentHeight: contentHeight
        )
        commitSettledScale()
    }

    func normalizedPan(for basePageSize: CGSize) -> (x: Double, y: Double) {
        guard isZoomed, basePageSize.width > 1, basePageSize.height > 1 else {
            return (0, 0)
        }
        return (
            Double(panOffset.width / basePageSize.width),
            Double(panOffset.height / basePageSize.height)
        )
    }

    func commitSettledScale() {
        let quantized = max(1.0, (scale * 4).rounded() / 4)
        if abs(settledScale - quantized) >= 0.01 {
            settledScale = quantized
        }
    }

    func reset(animated: Bool = false) {
        if animated {
            withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                scale = 1.0
                panOffset = .zero
            }
        } else {
            scale = 1.0
            panOffset = .zero
        }
        settledScale = 1.0
    }
}

/// Smooth horizontal slide-translation pager with pinch-to-zoom, double-tap zoom,
/// 2D panning, zero-flash page identity preservation, and native Pencil-first drawing.
struct PDFSlidePager<PageContent: View>: View {
    let bookID: UUID
    let controller: PagerController
    let viewport: PDFViewportState
    let isInteractionEnabled: Bool
    let isHandwritingMode: Bool
    let drawingStore: PDFDrawingStore
    let handwritingController: HandwritingToolController
    let canonicalPageSize: CGSize
    let basePageSize: CGSize
    let basePageCenter: CGPoint
    let contentHeight: CGFloat
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    var onTapIntercept: ((CGPoint) -> Bool)? = nil
    var canBeginLongPressSelection: ((CGPoint) -> Bool)? = nil
    var onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Bool)? = nil
    var isPointOverSelectableText: ((CGPoint) -> Bool)? = nil
    var onMacClick: ((CGPoint, Int) -> Bool)? = nil
    var onMacDragSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil
    var onPencilDrawingStarted: (() -> Void)? = nil
    var onViewportChanged: (() -> Void)? = nil
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    @ViewBuilder let content: (Int) -> PageContent

    @State private var slideOffsetX: CGFloat = 0
    @State private var isAnimatingSlide = false
    @State private var slideGeneration = 0
    @State private var lastHandledRequestID: UUID?

    #if !canImport(UIKit)
    private enum MacScrollAxis {
        case undecided
        case horizontal
        case vertical
    }

    @State private var macScrollAxis: MacScrollAxis = .undecided
    @State private var macScrollAccumX: CGFloat = 0
    @State private var macScrollAccumY: CGFloat = 0
    @State private var macScrollLastDeltaX: CGFloat = 0
    @State private var macScrollCommittedTurn = false
    @State private var macLastDiscreteWheelTime: CFTimeInterval = 0
    @State private var macZoomCommitTask: Task<Void, Never>?
    #endif

    private let pageSpacing: CGFloat = 24

    /// Keeping all visible pages in a single `ForEach` keyed by page index guarantees
    /// SwiftUI never destroys and recreates `PDFPageView` when `currentPage` advances,
    /// eliminating the 1-frame white flash on every page turn.
    private var visiblePageIndices: [Int] {
        guard controller.isReady, controller.pageCount > 0 else { return [] }
        let cur = controller.currentPage
        var indices: [Int] = []
        if cur > 0 { indices.append(cur - 1) }
        indices.append(cur)
        if cur + 1 < controller.pageCount { indices.append(cur + 1) }
        return indices
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let stride = max(1, size.width + pageSpacing)

            ZStack {
                if controller.isReady, controller.pageCount > 0 {
                    ForEach(visiblePageIndices, id: \.self) { index in
                        let relative = index - controller.currentPage
                        let isNeighbor = (relative != 0)
                        content(index)
                            .frame(width: size.width, height: size.height)
                            .offset(x: CGFloat(relative) * stride + slideOffsetX)
                            .opacity(viewport.isZoomed && isNeighbor ? 0 : 1)
                            .zIndex(relative == 0 ? 1 : 0)
                            .allowsHitTesting(relative == 0)
                    }
                }

                #if canImport(PencilKit) && canImport(UIKit)
                PDFInteractiveStageOverlay(
                    bookID: bookID,
                    pageIndex: controller.currentPage,
                    isInteractionEnabled: isInteractionEnabled && controller.isReady,
                    isHandwritingMode: isHandwritingMode,
                    isZoomed: viewport.isZoomed,
                    hasLongPressSelection: onLongPressSelection != nil,
                    canonicalPageSize: canonicalPageSize,
                    basePageSize: basePageSize,
                    basePageCenter: basePageCenter,
                    liveScale: viewport.scale,
                    settledScale: viewport.settledScale,
                    panOffset: viewport.panOffset,
                    slideOffsetX: slideOffsetX,
                    drawingStore: drawingStore,
                    toolController: handwritingController,
                    onPencilDrawingStarted: {
                        onPencilDrawingStarted?()
                    },
                    onPinchChanged: { scaleDelta, centroid, translation in
                        handlePinchChanged(
                            scaleDelta: scaleDelta,
                            centroid: centroid,
                            translation: translation,
                            viewportSize: size
                        )
                    },
                    onPinchEnded: {
                        handlePinchEnded(viewportSize: size)
                    },
                    onPanChanged: { translation, delta in
                        handlePanChanged(
                            translation: translation,
                            delta: delta,
                            viewportSize: size
                        )
                    },
                    onPanEnded: { translation, velocity in
                        handlePanEnded(
                            translation: translation,
                            velocity: velocity,
                            viewportSize: size,
                            stride: stride
                        )
                    },
                    onSingleTap: { point in
                        handleSingleTap(at: point, viewportSize: size, stride: stride)
                    },
                    onDoubleTap: { point in
                        handleDoubleTap(at: point, viewportSize: size)
                    },
                    canBeginLongPress: { point in
                        canBeginLongPressSelection?(point) ?? false
                    },
                    onLongPress: { phase, point in
                        onLongPressSelection?(phase, point) ?? false
                    }
                )
                .frame(width: size.width, height: size.height)
                .zIndex(2)
                #else
                MacReaderInputOverlay(
                    isEnabled: isInteractionEnabled && controller.isReady,
                    isHandwritingMode: isHandwritingMode,
                    isPointOverSelectableText: isPointOverSelectableText,
                    onScroll: { event in
                        handleMacScroll(event, viewportSize: size, stride: stride)
                    },
                    onMagnify: { event in
                        handleMacMagnify(event, viewportSize: size)
                    },
                    onClick: { point, clickCount in
                        handleMacClick(at: point, clickCount: clickCount, viewportSize: size)
                    },
                    onDragSelection: { phase, point in
                        onMacDragSelection?(phase, point)
                    }
                )
                .frame(width: size.width, height: size.height)
                .zIndex(2)
                #endif
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .onChange(of: controller.request?.id) { _, _ in
                handleProgrammaticRequest(stride: stride)
            }
            .onChange(of: controller.configurationToken) { _, _ in
                cancelSlide()
            }
            .onChange(of: size) { _, newSize in
                if viewport.isZoomed {
                    viewport.panOffset = viewport.clampedPan(
                        viewport.panOffset,
                        scale: viewport.scale,
                        basePageSize: basePageSize,
                        viewportSize: newSize,
                        contentHeight: contentHeight
                    )
                }
            }
        }
    }

    // MARK: - Pinch, Pan, Tap & Slide Transitions

    private func handlePinchChanged(
        scaleDelta: CGFloat,
        centroid: CGPoint,
        translation: CGSize,
        viewportSize: CGSize
    ) {
        guard !isAnimatingSlide else { return }
        let oldScale = viewport.scale
        let newScale = min(max(oldScale * scaleDelta, 0.85), PDFViewportState.maxScale)
        let ratio = oldScale > 0.01 ? (newScale / oldScale) : 1.0

        let currentCenter = CGPoint(
            x: basePageCenter.x + viewport.panOffset.width,
            y: basePageCenter.y + viewport.panOffset.height
        )
        let newCenter = CGPoint(
            x: centroid.x - (centroid.x - currentCenter.x) * ratio + translation.width,
            y: centroid.y - (centroid.y - currentCenter.y) * ratio + translation.height
        )
        let proposedPan = CGSize(
            width: newCenter.x - basePageCenter.x,
            height: newCenter.y - basePageCenter.y
        )

        viewport.scale = newScale
        if newScale > 1.0 {
            viewport.panOffset = viewport.clampedPan(
                proposedPan,
                scale: newScale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
        } else {
            viewport.panOffset = .zero
        }
        if slideOffsetX != 0 {
            slideOffsetX = 0
        }
    }

    private func handlePinchEnded(viewportSize: CGSize) {
        if viewport.scale < 1.04 {
            viewport.reset(animated: true)
        } else {
            let clampedScale = min(viewport.scale, PDFViewportState.maxScale)
            let clampedPan = viewport.clampedPan(
                viewport.panOffset,
                scale: clampedScale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
            let needsClampAnimation =
                abs(clampedScale - viewport.scale) > 0.001 ||
                abs(clampedPan.width - viewport.panOffset.width) > 0.5 ||
                abs(clampedPan.height - viewport.panOffset.height) > 0.5
            if needsClampAnimation {
                withAnimation(.snappy(duration: 0.18, extraBounce: 0)) {
                    viewport.scale = clampedScale
                    viewport.panOffset = clampedPan
                }
            }
            viewport.commitSettledScale()
        }
        onViewportChanged?()
    }

    private func handlePanChanged(
        translation: CGSize,
        delta: CGSize,
        viewportSize: CGSize
    ) {
        guard !isAnimatingSlide else { return }
        if viewport.isZoomed {
            let proposed = CGSize(
                width: viewport.panOffset.width + delta.width,
                height: viewport.panOffset.height + delta.height
            )
            viewport.panOffset = viewport.clampedPan(
                proposed,
                scale: viewport.scale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
        } else if !(isHandwritingMode && handwritingController.allowFingerDrawing) {
            var dx = translation.width
            if (dx > 0 && controller.isFirstPage) || (dx < 0 && controller.isLastPage) {
                dx *= 0.24
            }
            controller.isInteracting = true
            slideOffsetX = dx
        }
    }

    private func handlePanEnded(
        translation: CGSize,
        velocity: CGPoint,
        viewportSize: CGSize,
        stride: CGFloat
    ) {
        if viewport.isZoomed {
            viewport.panOffset = viewport.clampedPan(
                viewport.panOffset,
                scale: viewport.scale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
            onViewportChanged?()
            return
        }

        if isHandwritingMode && handwritingController.allowFingerDrawing {
            return
        }

        controller.isInteracting = false
        guard !isAnimatingSlide else { return }

        let threshold = min(130, viewportSize.width * 0.18)
        let projectedX = slideOffsetX + velocity.x * 0.14

        if (slideOffsetX < -threshold || velocity.x < -360 || projectedX < -viewportSize.width * 0.30),
           !controller.isLastPage {
            animateSlide(to: controller.currentPage + 1, stride: stride)
        } else if (slideOffsetX > threshold || velocity.x > 360 || projectedX > viewportSize.width * 0.30),
                  !controller.isFirstPage {
            animateSlide(to: controller.currentPage - 1, stride: stride)
        } else {
            snapBackSlide()
        }
    }

    private func handleSingleTap(at point: CGPoint, viewportSize: CGSize, stride: CGFloat) {
        guard controller.isReady, isInteractionEnabled, !isAnimatingSlide else { return }
        if let onTapIntercept, onTapIntercept(point) { return }
        guard point.y > tapTopInset, point.y < viewportSize.height - tapBottomInset else { return }

        if viewport.isZoomed {
            onCenterTap()
            return
        }

        let edgeWidth = viewportSize.width * 0.22
        if point.x < edgeWidth {
            guard !controller.isFirstPage else { return }
            animateSlide(to: controller.currentPage - 1, stride: stride)
        } else if point.x > viewportSize.width - edgeWidth {
            guard !controller.isLastPage else { return }
            animateSlide(to: controller.currentPage + 1, stride: stride)
        } else {
            onCenterTap()
        }
    }

    private func handleDoubleTap(at point: CGPoint, viewportSize: CGSize) {
        guard controller.isReady, isInteractionEnabled, !isAnimatingSlide else { return }
        guard point.y > tapTopInset, point.y < viewportSize.height - tapBottomInset else { return }
        viewport.toggleDoubleTapZoom(
            at: point,
            baseCenter: basePageCenter,
            basePageSize: basePageSize,
            viewportSize: viewportSize,
            contentHeight: contentHeight
        )
        onViewportChanged?()
    }

    private func handleProgrammaticRequest(stride: CGFloat) {
        guard let request = controller.request,
              request.id != lastHandledRequestID,
              !isAnimatingSlide
        else {
            return
        }
        lastHandledRequestID = request.id
        let target = min(max(request.target, 0), max(controller.pageCount - 1, 0))
        guard target != controller.currentPage else { return }

        if viewport.isZoomed {
            viewport.reset(animated: false)
        }

        if abs(target - controller.currentPage) == 1 {
            animateSlide(to: target, stride: stride)
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                controller.setCurrentPage(target)
                slideOffsetX = 0
            }
            onPageCommitted(target)
        }
    }

    private func animateSlide(to target: Int, stride: CGFloat) {
        guard target >= 0, target < controller.pageCount, target != controller.currentPage else {
            snapBackSlide()
            return
        }

        let isForward = target > controller.currentPage
        let targetOffsetX: CGFloat = isForward ? -stride : stride
        let remainingFraction = min(1.0, max(0.2, abs(targetOffsetX - slideOffsetX) / max(stride, 1)))
        let duration = max(0.16, 0.28 * remainingFraction)
        let generation = slideGeneration
        isAnimatingSlide = true

        withAnimation(.timingCurve(0.22, 0.84, 0.28, 1.0, duration: duration)) {
            slideOffsetX = targetOffsetX
        } completion: {
            guard generation == slideGeneration else { return }
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                controller.setCurrentPage(target)
                slideOffsetX = 0
                isAnimatingSlide = false
            }
            viewport.reset(animated: false)
            onPageCommitted(target)
            Task { @MainActor in
                await Task.yield()
                handleProgrammaticRequest(stride: stride)
            }
        }
    }

    private func snapBackSlide() {
        guard abs(slideOffsetX) > 0.5 else {
            slideOffsetX = 0
            return
        }
        let generation = slideGeneration
        isAnimatingSlide = true
        withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
            slideOffsetX = 0
        } completion: {
            guard generation == slideGeneration else { return }
            isAnimatingSlide = false
        }
    }

    private func cancelSlide() {
        slideGeneration &+= 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            slideOffsetX = 0
            isAnimatingSlide = false
        }
        controller.isInteracting = false
    }

    // MARK: - macOS Trackpad & Mouse Gestures

    #if !canImport(UIKit)
    private func handleMacClick(at point: CGPoint, clickCount: Int, viewportSize: CGSize) {
        guard controller.isReady, isInteractionEnabled, !isHandwritingMode, !isAnimatingSlide else { return }
        if let onMacClick, onMacClick(point, clickCount) {
            return
        }
        guard point.y > tapTopInset, point.y < viewportSize.height - tapBottomInset else { return }
        if clickCount >= 2 {
            handleDoubleTap(at: point, viewportSize: viewportSize)
        } else {
            onCenterTap()
        }
    }

    private func handleMacMagnify(_ event: MacMagnifyEvent, viewportSize: CGSize) {
        guard isInteractionEnabled, controller.isReady, !isAnimatingSlide else { return }
        let scaleDelta = max(0.5, min(2.0, 1.0 + event.magnification))
        handlePinchChanged(
            scaleDelta: scaleDelta,
            centroid: event.location,
            translation: .zero,
            viewportSize: viewportSize
        )
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            handlePinchEnded(viewportSize: viewportSize)
        }
    }

    private func handleMacScroll(_ event: MacScrollEvent, viewportSize: CGSize, stride: CGFloat) {
        guard isInteractionEnabled, controller.isReady else { return }

        // Command + scroll wheel zooms smoothly around the pointer.
        if event.modifierFlags.contains(.command) {
            guard !isAnimatingSlide else { return }
            let scaleDelta = max(0.75, min(1.35, exp(event.deltaY * 0.0055)))
            handlePinchChanged(
                scaleDelta: scaleDelta,
                centroid: event.location,
                translation: .zero,
                viewportSize: viewportSize
            )
            macZoomCommitTask?.cancel()
            macZoomCommitTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                handlePinchEnded(viewportSize: viewportSize)
            }
            return
        }

        // When zoomed in, two-finger scroll/drag smoothly pans in 2D (including momentum glide).
        if viewport.isZoomed {
            guard !isAnimatingSlide else { return }
            let proposed = CGSize(
                width: viewport.panOffset.width + event.deltaX,
                height: viewport.panOffset.height + event.deltaY
            )
            viewport.panOffset = viewport.clampedPan(
                proposed,
                scale: viewport.scale,
                basePageSize: basePageSize,
                viewportSize: viewportSize,
                contentHeight: contentHeight
            )
            let finishedGesture =
                event.phase.contains(.ended) ||
                event.phase.contains(.cancelled) ||
                event.momentumPhase.contains(.ended) ||
                event.momentumPhase.contains(.cancelled) ||
                (!event.hasPreciseDeltas && event.phase.isEmpty && event.momentumPhase.isEmpty)
            if finishedGesture {
                onViewportChanged?()
            }
            return
        }

        // Unzoomed: two-finger trackpad scroll or mouse wheel flips pages.
        if event.hasPreciseDeltas {
            if event.phase.contains(.mayBegin) || event.phase.contains(.began) {
                macScrollAxis = .undecided
                macScrollAccumX = 0
                macScrollAccumY = 0
                macScrollLastDeltaX = 0
                macScrollCommittedTurn = false
            }

            // Ignore trackpad inertia momentum after finger lift so one swipe flips at most 1 page.
            if event.phase.isEmpty && !event.momentumPhase.isEmpty {
                return
            }

            macScrollAccumX += event.deltaX
            macScrollAccumY += event.deltaY
            if abs(event.deltaX) > 0.1 {
                macScrollLastDeltaX = event.deltaX
            }

            if macScrollAxis == .undecided && max(abs(macScrollAccumX), abs(macScrollAccumY)) >= 4 {
                if abs(macScrollAccumX) >= abs(macScrollAccumY) * 0.85 {
                    macScrollAxis = .horizontal
                } else {
                    macScrollAxis = .vertical
                }
            }

            switch macScrollAxis {
            case .horizontal:
                guard !isAnimatingSlide else { return }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    controller.isInteracting = false
                    let threshold = min(92, viewportSize.width * 0.12)
                    if (slideOffsetX < -threshold || (slideOffsetX < -16 && macScrollLastDeltaX < -7)),
                       !controller.isLastPage {
                        animateSlide(to: controller.currentPage + 1, stride: stride)
                    } else if (slideOffsetX > threshold || (slideOffsetX > 16 && macScrollLastDeltaX > 7)),
                              !controller.isFirstPage {
                        animateSlide(to: controller.currentPage - 1, stride: stride)
                    } else {
                        snapBackSlide()
                    }
                    macScrollAxis = .undecided
                    macScrollAccumX = 0
                    macScrollAccumY = 0
                    macScrollLastDeltaX = 0
                } else {
                    var dx = macScrollAccumX
                    if (dx > 0 && controller.isFirstPage) || (dx < 0 && controller.isLastPage) {
                        dx *= 0.24
                    }
                    controller.isInteracting = true
                    slideOffsetX = dx
                }

            case .vertical:
                if !macScrollCommittedTurn && !isAnimatingSlide {
                    let verticalThreshold: CGFloat = 48
                    if macScrollAccumY <= -verticalThreshold, !controller.isLastPage {
                        macScrollCommittedTurn = true
                        animateSlide(to: controller.currentPage + 1, stride: stride)
                    } else if macScrollAccumY >= verticalThreshold, !controller.isFirstPage {
                        macScrollCommittedTurn = true
                        animateSlide(to: controller.currentPage - 1, stride: stride)
                    }
                }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    macScrollAxis = .undecided
                    macScrollAccumX = 0
                    macScrollAccumY = 0
                    macScrollCommittedTurn = false
                }

            case .undecided:
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    if abs(slideOffsetX) > 0.5 {
                        snapBackSlide()
                    }
                    controller.isInteracting = false
                    macScrollAccumX = 0
                    macScrollAccumY = 0
                }
            }
        } else {
            // Discrete mouse wheel notch
            guard !isAnimatingSlide else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - macLastDiscreteWheelTime >= 0.24 else { return }
            let dominant = abs(event.deltaX) > abs(event.deltaY) ? event.deltaX : event.deltaY
            guard abs(dominant) >= 1 else { return }
            if dominant < 0, !controller.isLastPage {
                macLastDiscreteWheelTime = now
                animateSlide(to: controller.currentPage + 1, stride: stride)
            } else if dominant > 0, !controller.isFirstPage {
                macLastDiscreteWheelTime = now
                animateSlide(to: controller.currentPage - 1, stride: stride)
            }
        }
    }
    #endif
}

// MARK: - iOS / iPadOS Unified PencilKit + Direct-Touch Finger Gesture Stage

#if canImport(PencilKit) && canImport(UIKit)
private final class PDFStageContainerView: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onLayout?()
        }
    }
}

private struct PDFInteractiveStageOverlay: UIViewRepresentable {
    let bookID: UUID
    let pageIndex: Int
    let isInteractionEnabled: Bool
    let isHandwritingMode: Bool
    let isZoomed: Bool
    let hasLongPressSelection: Bool
    let canonicalPageSize: CGSize
    let basePageSize: CGSize
    let basePageCenter: CGPoint
    let liveScale: CGFloat
    let settledScale: CGFloat
    let panOffset: CGSize
    let slideOffsetX: CGFloat
    let drawingStore: PDFDrawingStore
    let toolController: HandwritingToolController
    let onPencilDrawingStarted: () -> Void
    let onPinchChanged: (CGFloat, CGPoint, CGSize) -> Void
    let onPinchEnded: () -> Void
    let onPanChanged: (CGSize, CGSize) -> Void
    let onPanEnded: (CGSize, CGPoint) -> Void
    let onSingleTap: (CGPoint) -> Void
    let onDoubleTap: (CGPoint) -> Void
    let canBeginLongPress: (CGPoint) -> Bool
    let onLongPress: (PageLongPressPhase, CGPoint) -> Bool

    private var isFingerDrawingActive: Bool {
        isHandwritingMode && toolController.allowFingerDrawing
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let container = PDFStageContainerView(frame: .zero)
        container.backgroundColor = .clear
        container.clipsToBounds = true
        container.isMultipleTouchEnabled = true

        // Use PKCanvasView's native UIScrollView zooming (`zoomScale`, `contentOffset`,
        // `viewForZooming`) while keeping its own scroll/pinch recognizers disabled.
        // PencilKit's internal PKTiledView then re-tessellates & re-rasterizes vector
        // strokes natively at full Retina resolution for any zoom level (100%–400%),
        // eliminating blurriness while keeping strokes & undo history intact.
        let canvas = PKCanvasView(frame: .zero)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.bounces = false
        canvas.bouncesZoom = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.showsVerticalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.contentInset = UIEdgeInsets(top: 4000, left: 4000, bottom: 4000, right: 4000)
        canvas.minimumZoomScale = 0.5
        canvas.maximumZoomScale = PDFViewportState.maxScale
        canvas.drawingPolicy = .pencilOnly
        // Assign delegate BEFORE disabling UIScrollView's built-in pinch recognizer,
        // because UIScrollView lazily creates `pinchGestureRecognizer` once `delegate`
        // responds to `viewForZooming(in:)`.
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
        container.onLayout = { [weak coordinator] in
            coordinator?.syncCanvasLayoutAndDrawing(forceReload: false)
        }

        // All navigation/zoom/selection gestures accept ONLY `.direct` finger touches,
        // so Apple Pencil touches ALWAYS route directly to PKCanvasView on frame 0!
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
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.allowedTouchTypes = fingerOnly
        pan.delegate = coordinator
        container.addGestureRecognizer(pan)
        coordinator.panRecognizer = pan

        let longPress = UILongPressGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.35
        longPress.allowableMovement = 8
        longPress.allowedTouchTypes = fingerOnly
        longPress.delegate = coordinator
        container.addGestureRecognizer(longPress)
        coordinator.longPressRecognizer = longPress

        let doubleTap = UITapGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        doubleTap.allowedTouchTypes = fingerOnly
        doubleTap.delegate = coordinator
        container.addGestureRecognizer(doubleTap)
        coordinator.doubleTapRecognizer = doubleTap

        let singleTap = UITapGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.allowedTouchTypes = fingerOnly
        singleTap.require(toFail: doubleTap)
        singleTap.require(toFail: longPress)
        singleTap.delegate = coordinator
        container.addGestureRecognizer(singleTap)
        coordinator.singleTapRecognizer = singleTap

        // Observe Apple Pencil touches directly so touching with Pencil auto-enters
        // Pencil-only mode even if finger-drawing had previously been toggled on.
        let pencilDetector = UILongPressGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.handlePencilContact(_:))
        )
        pencilDetector.minimumPressDuration = 0.0
        pencilDetector.allowableMovement = .greatestFiniteMagnitude
        pencilDetector.cancelsTouchesInView = false
        pencilDetector.delaysTouchesBegan = false
        pencilDetector.delaysTouchesEnded = false
        pencilDetector.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        pencilDetector.delegate = coordinator
        container.addGestureRecognizer(pencilDetector)
        coordinator.pencilDetectorRecognizer = pencilDetector

        coordinator.syncCanvasLayoutAndDrawing(forceReload: true)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        let enabled = isInteractionEnabled || coordinator.isLongPressActive
        container.isUserInteractionEnabled = enabled

        guard let canvas = coordinator.canvasView else { return }

        // PencilKit policy: `.pencilOnly` by default (fingers zoom/pan/slide freely);
        // `.anyInput` only when user explicitly enables finger drawing without Pencil.
        let desiredPolicy: PKCanvasViewDrawingPolicy = isFingerDrawingActive ? .anyInput : .pencilOnly
        if canvas.drawingPolicy != desiredPolicy {
            canvas.drawingPolicy = desiredPolicy
        }
        coordinator.disableInternalScrollAndPinch(on: canvas)
        canvas.isUserInteractionEnabled = isInteractionEnabled

        // In finger-drawing mode, 1 finger draws while 2 fingers still pinch-zoom & pan!
        coordinator.pinchRecognizer?.isEnabled = isInteractionEnabled
        coordinator.panRecognizer?.minimumNumberOfTouches = isFingerDrawingActive ? 2 : 1
        coordinator.panRecognizer?.isEnabled = isInteractionEnabled
        coordinator.doubleTapRecognizer?.isEnabled = isInteractionEnabled && !isFingerDrawingActive
        coordinator.singleTapRecognizer?.isEnabled = isInteractionEnabled && !isFingerDrawingActive
        coordinator.longPressRecognizer?.isEnabled = (isInteractionEnabled || coordinator.isLongPressActive)
            && !isFingerDrawingActive
            && hasLongPressSelection
        coordinator.pencilDetectorRecognizer?.isEnabled = isInteractionEnabled

        coordinator.applyTool(to: canvas)
        coordinator.syncCanvasLayoutAndDrawing(forceReload: false)
        coordinator.handleUndoRedoClear(on: canvas)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate, PKCanvasViewDelegate {
        var parent: PDFInteractiveStageOverlay
        weak var containerView: UIView?
        weak var canvasView: PKCanvasView?
        weak var zoomContentView: UIView?
        weak var pinchRecognizer: UIPinchGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var singleTapRecognizer: UITapGestureRecognizer?
        weak var pencilDetectorRecognizer: UILongPressGestureRecognizer?

        var isLongPressActive = false
        private var lastPinchCentroid: CGPoint?
        private var lastPanTranslation: CGPoint = .zero
        private var isPinching = false
        private var suppressPanUntilNewTouch = false

        private var loadedBookID: UUID?
        private var loadedPageIndex: Int?
        private var loadedBasePageSize: CGSize = .zero
        private var lastSettledZoomScale: CGFloat = 1.0
        private var lastUndoToken = 0
        private var lastRedoToken = 0
        private var lastClearToken = 0
        private var isApplyingProgrammaticChange = false

        func disableInternalScrollAndPinch(on canvas: PKCanvasView) {
            if canvas.panGestureRecognizer.isEnabled {
                canvas.panGestureRecognizer.isEnabled = false
            }
            if let pinch = canvas.pinchGestureRecognizer, pinch.isEnabled {
                pinch.isEnabled = false
            }
            if let recognizers = canvas.gestureRecognizers {
                for gr in recognizers {
                    if gr === canvas.drawingGestureRecognizer { continue }
                    if gr is UIPinchGestureRecognizer || gr is UIPanGestureRecognizer {
                        if gr.isEnabled {
                            gr.isEnabled = false
                        }
                    }
                }
            }
        }

        init(parent: PDFInteractiveStageOverlay) {
            self.parent = parent
            self.lastUndoToken = parent.toolController.undoToken
            self.lastRedoToken = parent.toolController.redoToken
            self.lastClearToken = parent.toolController.clearToken
        }

        private var scaleX: CGFloat {
            guard parent.canonicalPageSize.width > 1 else { return 1 }
            return parent.basePageSize.width / parent.canonicalPageSize.width
        }

        private var scaleY: CGFloat {
            guard parent.canonicalPageSize.height > 1 else { return 1 }
            return parent.basePageSize.height / parent.canonicalPageSize.height
        }

        func applyTool(to canvas: PKCanvasView) {
            let uiColor = UIColor(
                red: CGFloat((parent.toolController.inkColor.hex >> 16) & 0xFF) / 255,
                green: CGFloat((parent.toolController.inkColor.hex >> 8) & 0xFF) / 255,
                blue: CGFloat(parent.toolController.inkColor.hex & 0xFF) / 255,
                alpha: 1
            )
            let scale = max(0.4, (scaleX + scaleY) * 0.5)
            switch parent.toolController.tool {
            case .pen:
                canvas.tool = PKInkingTool(.pen, color: uiColor, width: parent.toolController.weight.penWidth * scale)
            case .marker:
                canvas.tool = PKInkingTool(.marker, color: uiColor.withAlphaComponent(0.38), width: parent.toolController.weight.markerWidth * scale)
            case .eraser:
                canvas.tool = PKEraserTool(.vector)
            }
        }

        func syncCanvasLayoutAndDrawing(forceReload: Bool) {
            guard let container = containerView,
                  let canvas = canvasView,
                  let zoomContent = zoomContentView
            else {
                return
            }
            disableInternalScrollAndPinch(on: canvas)
            let targetBase = parent.basePageSize
            guard targetBase.width > 1, targetBase.height > 1 else { return }

            if container.bounds.width > 1, container.bounds.height > 1,
               canvas.frame != container.bounds {
                canvas.frame = container.bounds
            }

            let expandedSize = PDFCanvasMetrics.expandedSize(for: targetBase)
            let pageChanged = loadedBookID != parent.bookID || loadedPageIndex != parent.pageIndex
            let baseSizeChanged = abs(loadedBasePageSize.width - targetBase.width) > 0.5 ||
                abs(loadedBasePageSize.height - targetBase.height) > 0.5

            if forceReload || pageChanged || baseSizeChanged {
                // If only rotating/resizing on the same page, flush current strokes first
                // so no unsaved stroke is ever dropped.
                if !pageChanged && baseSizeChanged && loadedBasePageSize.width > 1 && !canvas.drawing.strokes.isEmpty {
                    persistCurrentDrawing(from: canvas, baseSize: loadedBasePageSize)
                }

                canvas.zoomScale = 1.0
                zoomContent.transform = .identity
                zoomContent.frame = CGRect(origin: .zero, size: expandedSize)
                canvas.contentSize = expandedSize
                lastSettledZoomScale = 1.0
                loadCanonicalDrawing(into: canvas, baseSize: targetBase)
            }

            let clampedScale = min(max(parent.liveScale, canvas.minimumZoomScale), canvas.maximumZoomScale)
            if abs(canvas.zoomScale - clampedScale) > 0.0005 {
                canvas.zoomScale = clampedScale
            }

            // When zoom settles at a new scale, trigger PencilKit's native tile re-rasterization
            // so vector strokes stay razor-sharp at 200%–400% zoom without touching canvas.drawing.
            let targetSettled = min(max(parent.settledScale, 1.0), canvas.maximumZoomScale)
            if !isPinching && abs(lastSettledZoomScale - targetSettled) > 0.01 {
                lastSettledZoomScale = targetSettled
                canvas.setNeedsLayout()
                canvas.layoutIfNeeded()
            }

            // Align the center of `expandedSize` (which equals the PDF page center)
            // directly onto `basePageCenter + panOffset + slideOffsetX`.
            let targetCenterX = parent.basePageCenter.x + parent.panOffset.width + parent.slideOffsetX
            let targetCenterY = parent.basePageCenter.y + parent.panOffset.height
            let scaledExpandedW = expandedSize.width * canvas.zoomScale
            let scaledExpandedH = expandedSize.height * canvas.zoomScale
            let desiredOffset = CGPoint(
                x: scaledExpandedW * 0.5 - targetCenterX,
                y: scaledExpandedH * 0.5 - targetCenterY
            )
            if abs(canvas.contentOffset.x - desiredOffset.x) > 0.1 ||
                abs(canvas.contentOffset.y - desiredOffset.y) > 0.1 {
                canvas.contentOffset = desiredOffset
            }
        }

        // MARK: - UIScrollViewDelegate (Native PKCanvasView Zooming)

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            zoomContentView
        }

        private func loadCanonicalDrawing(into canvas: PKCanvasView, baseSize: CGSize) {
            isApplyingProgrammaticChange = true
            defer { isApplyingProgrammaticChange = false }

            loadedBookID = parent.bookID
            loadedPageIndex = parent.pageIndex
            loadedBasePageSize = baseSize

            if let data = parent.drawingStore.pkDrawingData(bookID: parent.bookID, pageIndex: parent.pageIndex),
               let canonical = try? PKDrawing(data: data) {
                let origin = PDFCanvasMetrics.pageOriginInExpanded(for: baseSize)
                let sx = parent.canonicalPageSize.width > 1 ? (baseSize.width / parent.canonicalPageSize.width) : 1
                let sy = parent.canonicalPageSize.height > 1 ? (baseSize.height / parent.canonicalPageSize.height) : 1
                let toCanvas = CGAffineTransform(scaleX: sx, y: sy)
                    .concatenating(CGAffineTransform(translationX: origin.x, y: origin.y))
                canvas.drawing = canonical.transformed(using: toCanvas)
            } else {
                canvas.drawing = PKDrawing()
            }
            canvas.undoManager?.removeAllActions()
            syncUndoState(from: canvas)
        }

        private func persistCurrentDrawing(from canvas: PKCanvasView, baseSize: CGSize) {
            guard parent.canonicalPageSize.width > 1, parent.canonicalPageSize.height > 1 else { return }
            let sx = baseSize.width / parent.canonicalPageSize.width
            let sy = baseSize.height / parent.canonicalPageSize.height
            guard sx > 0.001, sy > 0.001 else { return }

            let origin = PDFCanvasMetrics.pageOriginInExpanded(for: baseSize)
            if canvas.drawing.strokes.isEmpty {
                parent.drawingStore.savePKDrawingData(nil, bookID: parent.bookID, pageIndex: parent.pageIndex)
            } else {
                let toCanonical = CGAffineTransform(translationX: -origin.x, y: -origin.y)
                    .concatenating(CGAffineTransform(scaleX: 1 / sx, y: 1 / sy))
                let canonical = canvas.drawing.transformed(using: toCanonical)
                parent.drawingStore.savePKDrawingData(
                    canonical.dataRepresentation(),
                    bookID: parent.bookID,
                    pageIndex: parent.pageIndex
                )
            }
        }

        func handleUndoRedoClear(on canvas: PKCanvasView) {
            if lastUndoToken != parent.toolController.undoToken {
                lastUndoToken = parent.toolController.undoToken
                canvas.undoManager?.undo()
                syncUndoState(from: canvas)
            }
            if lastRedoToken != parent.toolController.redoToken {
                lastRedoToken = parent.toolController.redoToken
                canvas.undoManager?.redo()
                syncUndoState(from: canvas)
            }
            if lastClearToken != parent.toolController.clearToken {
                lastClearToken = parent.toolController.clearToken
                if !canvas.drawing.strokes.isEmpty {
                    canvas.drawing = PKDrawing()
                    parent.drawingStore.savePKDrawingData(nil, bookID: parent.bookID, pageIndex: parent.pageIndex)
                }
                syncUndoState(from: canvas)
            }
        }

        // MARK: - PKCanvasViewDelegate

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            if !parent.isFingerDrawingActive {
                parent.onPencilDrawingStarted()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingProgrammaticChange else { return }
            let activeBase = loadedBasePageSize.width > 1 ? loadedBasePageSize : parent.basePageSize
            persistCurrentDrawing(from: canvasView, baseSize: activeBase)
            syncUndoState(from: canvasView)
        }

        private func syncUndoState(from canvas: PKCanvasView) {
            parent.toolController.canUndo = canvas.undoManager?.canUndo ?? false
            parent.toolController.canRedo = canvas.undoManager?.canRedo ?? false
        }

        // MARK: - UIGestureRecognizerDelegate

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Pencil contact detector never blocks PKCanvasView's own drawing recognizer.
            if gestureRecognizer === pencilDetectorRecognizer || otherGestureRecognizer === pencilDetectorRecognizer {
                return true
            }
            // Allow pinch + pan simultaneously (both during normal 2-finger pinch and finger-drawing 2-finger pan).
            if (gestureRecognizer === pinchRecognizer && otherGestureRecognizer === panRecognizer) ||
                (gestureRecognizer === panRecognizer && otherGestureRecognizer === pinchRecognizer) {
                return true
            }
            if gestureRecognizer === longPressRecognizer || otherGestureRecognizer === longPressRecognizer {
                return false
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === longPressRecognizer,
               let lp = longPressRecognizer,
               let view = lp.view {
                return parent.canBeginLongPress(lp.location(in: view))
            }
            if gestureRecognizer === panRecognizer,
               let pan = panRecognizer,
               !parent.isZoomed,
               !parent.isFingerDrawingActive,
               !isPinching {
                let v = pan.velocity(in: pan.view)
                if abs(v.y) > abs(v.x) * 1.4 && abs(v.x) < 40 {
                    return false
                }
            }
            return true
        }

        // MARK: - Gesture Handlers

        @objc func handlePencilContact(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began {
                parent.onPencilDrawingStarted()
            }
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let centroid = recognizer.location(in: view)

            switch recognizer.state {
            case .began:
                isPinching = true
                suppressPanUntilNewTouch = true
                lastPanTranslation = .zero
                lastPinchCentroid = recognizer.numberOfTouches >= 2 ? centroid : nil
            case .changed:
                // Ignore lift-off transition frames where one finger has already left the screen,
                // because `location(in:)` jumps from the 2-finger midpoint to the remaining single finger.
                guard recognizer.numberOfTouches >= 2 else {
                    recognizer.scale = 1.0
                    return
                }
                let deltaPan: CGSize
                if let prev = lastPinchCentroid {
                    deltaPan = CGSize(width: centroid.x - prev.x, height: centroid.y - prev.y)
                } else {
                    deltaPan = .zero
                }
                lastPinchCentroid = centroid
                let scaleDelta = recognizer.scale
                recognizer.scale = 1.0
                parent.onPinchChanged(scaleDelta, centroid, deltaPan)
            case .ended, .cancelled, .failed:
                isPinching = false
                lastPinchCentroid = nil
                // If the simultaneous pan recognizer is no longer active, clear suppression now;
                // otherwise keep suppressing until the remaining finger lifts cleanly.
                if let panState = panRecognizer?.state,
                   panState != .began && panState != .changed {
                    suppressPanUntilNewTouch = false
                }
                parent.onPinchEnded()
            default:
                break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard !isLongPressActive, let view = recognizer.view else { return }

            switch recognizer.state {
            case .began:
                if isPinching {
                    suppressPanUntilNewTouch = true
                    lastPanTranslation = .zero
                    return
                }
                suppressPanUntilNewTouch = false
                lastPanTranslation = .zero
            case .changed:
                guard !isPinching, !suppressPanUntilNewTouch else { return }
                let translation = recognizer.translation(in: view)
                let delta = CGSize(
                    width: translation.x - lastPanTranslation.x,
                    height: translation.y - lastPanTranslation.y
                )
                lastPanTranslation = translation
                parent.onPanChanged(
                    CGSize(width: translation.x, height: translation.y),
                    delta
                )
            case .ended, .cancelled, .failed:
                if isPinching || suppressPanUntilNewTouch {
                    suppressPanUntilNewTouch = false
                    lastPanTranslation = .zero
                    return
                }
                let translation = recognizer.translation(in: view)
                let velocity = recognizer.velocity(in: view)
                lastPanTranslation = .zero
                parent.onPanEnded(
                    CGSize(width: translation.x, height: translation.y),
                    velocity
                )
            default:
                break
            }
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let point = recognizer.location(in: view)

            switch recognizer.state {
            case .began:
                let accepted = parent.onLongPress(.began, point)
                if accepted {
                    isLongPressActive = true
                } else {
                    isLongPressActive = false
                    recognizer.isEnabled = false
                    recognizer.isEnabled = true
                }
            case .changed:
                guard isLongPressActive else { return }
                _ = parent.onLongPress(.changed, point)
            case .ended, .cancelled, .failed:
                if isLongPressActive {
                    isLongPressActive = false
                    _ = parent.onLongPress(.ended, point)
                }
            default:
                break
            }
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onSingleTap(recognizer.location(in: view))
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onDoubleTap(recognizer.location(in: view))
        }
    }
}
#endif
