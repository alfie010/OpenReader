import SwiftUI
import Observation
#if canImport(UIKit)
import UIKit
#if canImport(PencilKit)
import PencilKit
#endif
#endif

struct PageRequest: Equatable {
    let id = UUID()
    let target: Int
}

enum PageLongPressPhase {
    case began
    case changed
    case ended
}

@Observable
@MainActor
final class PagerController {
    private(set) var currentPage = 0
    private(set) var pageCount = 1
    private(set) var isReady = false
    private(set) var configurationToken = UUID()
    var isInteracting = false
    var request: PageRequest?

    var isFirstPage: Bool { currentPage <= 0 }
    var isLastPage: Bool { currentPage >= pageCount - 1 }

    func configure(pageCount: Int, page: Int, isReady: Bool) {
        configurationToken = UUID()
        self.pageCount = max(1, pageCount)
        self.isReady = isReady
        let clamped = min(max(page, 0), self.pageCount - 1)
        if currentPage != clamped {
            currentPage = clamped
        }
        request = nil
    }

    func requestPage(_ page: Int) {
        guard isReady else { return }
        let target = min(max(page, 0), pageCount - 1)
        guard target != currentPage else { return }
        request = PageRequest(target: target)
    }

    func requestNext() {
        guard currentPage < pageCount - 1 else { return }
        requestPage(currentPage + 1)
    }

    func requestPrevious() {
        guard currentPage > 0 else { return }
        requestPage(currentPage - 1)
    }

    func setCurrentPage(_ page: Int) {
        currentPage = min(max(page, 0), pageCount - 1)
    }
}

struct InteractivePager<PageContent: View>: View {
    @Bindable var controller: PagerController
    let isInteractionEnabled: Bool
    var usesCenterSpine: Bool = false
    var pageBacksideColor: ReaderColor? = nil
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    var handwritingBookID: UUID? = nil
    var drawingStore: PDFDrawingStore? = nil
    var handwritingController: HandwritingToolController? = nil
    var txtHandwritingMapProvider: ((Int) -> TXTPageHandwritingMap?)? = nil
    var isHandwritingMode: Bool = false
    var onPencilDrawingStarted: (() -> Void)? = nil
    var onTapIntercept: ((CGPoint) -> Bool)? = nil
    var onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil
    var isPointOverSelectableText: ((CGPoint) -> Bool)? = nil
    var onMacClick: ((CGPoint, Int) -> Bool)? = nil
    var onMacDragSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    @ViewBuilder let content: (Int) -> PageContent

    var body: some View {
        #if canImport(UIKit)
        IOSBookFlipPager(
            controller: controller,
            isInteractionEnabled: isInteractionEnabled,
            usesCenterSpine: usesCenterSpine,
            tapTopInset: tapTopInset,
            tapBottomInset: tapBottomInset,
            handwritingBookID: handwritingBookID,
            drawingStore: drawingStore,
            handwritingController: handwritingController,
            txtHandwritingMapProvider: txtHandwritingMapProvider,
            isHandwritingMode: isHandwritingMode,
            onPencilDrawingStarted: onPencilDrawingStarted,
            onTapIntercept: onTapIntercept,
            onLongPressSelection: onLongPressSelection,
            onCenterTap: onCenterTap,
            onPageCommitted: onPageCommitted,
            content: content
        )
        #else
        MacBookFlipPager(
            controller: controller,
            isInteractionEnabled: isInteractionEnabled,
            isHandwritingMode: isHandwritingMode,
            usesCenterSpine: usesCenterSpine,
            tapTopInset: tapTopInset,
            tapBottomInset: tapBottomInset,
            isPointOverSelectableText: isPointOverSelectableText,
            onMacClick: onMacClick,
            onMacDragSelection: onMacDragSelection,
            onTapIntercept: onTapIntercept,
            onCenterTap: onCenterTap,
            onPageCommitted: onPageCommitted,
            content: content
        )
        #endif
    }
}

private enum BookTurnDirection {
    case forward
    case backward
}

// MARK: - iOS / iPadOS Continuous Interactive 3D Book-Flip Pager + Native PencilKit

#if canImport(UIKit)
#if canImport(PencilKit)
/// Plain PKCanvasView subclass with NO `hitTest` override so Apple Pencil
/// touches always reach PencilKit reliably on real iPad hardware, while
/// suppressing PencilKit's unwanted "Select All / Insert Space" edit menu.
private final class TXTPencilCanvasView: PKCanvasView {
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        false
    }
}
#endif

private struct IOSPanEvent {
    enum Phase {
        case began
        case changed
        case ended
        case cancelled
    }

    let phase: Phase
    let translation: CGPoint
    let velocity: CGPoint
}

private struct IOSBookFlipPager<PageContent: View>: View {
    @Bindable var controller: PagerController
    let isInteractionEnabled: Bool
    let usesCenterSpine: Bool
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    let handwritingBookID: UUID?
    let drawingStore: PDFDrawingStore?
    let handwritingController: HandwritingToolController?
    let txtHandwritingMapProvider: ((Int) -> TXTPageHandwritingMap?)?
    let isHandwritingMode: Bool
    let onPencilDrawingStarted: (() -> Void)?
    let onTapIntercept: ((CGPoint) -> Bool)?
    let onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Void)?
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    @ViewBuilder let content: (Int) -> PageContent

    @Environment(\.colorScheme) private var colorScheme

    @State private var turnDirection: BookTurnDirection?
    @State private var turnAmount: Double = 0
    @State private var isAnimating = false
    @State private var turnGeneration = 0
    @State private var panPeakLeftX: CGFloat = 0
    @State private var panPeakRightX: CGFloat = 0
    @State private var lastHandledRequestID: UUID?

    private var isFingerDrawingActive: Bool {
        isHandwritingMode && (handwritingController?.allowFingerDrawing == true)
    }

    private var isBusyTurning: Bool {
        turnDirection != nil || isAnimating
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)

            ZStack {
                if let direction = turnDirection {
                    if usesCenterSpine {
                        centerSpineTurnStage(
                            direction: direction,
                            progress: turnAmount,
                            width: width,
                            height: height
                        )
                    } else {
                        singleLeafTurnStage(
                            direction: direction,
                            progress: turnAmount,
                            width: width,
                            height: height
                        )
                    }
                } else {
                    pageSlot(for: controller.currentPage, width: width, height: height)

                    if usesCenterSpine {
                        centerSpineCrease(width: width, height: height)
                    }
                }

                IOSReaderGestureAndPencilOverlay(
                    currentPage: controller.currentPage,
                    isReady: controller.isReady,
                    isInteractionEnabled: isInteractionEnabled,
                    isTransitioning: isBusyTurning,
                    isFingerDrawingActive: isFingerDrawingActive,
                    handwritingBookID: handwritingBookID,
                    drawingStore: drawingStore,
                    handwritingController: handwritingController,
                    txtHandwritingMapProvider: txtHandwritingMapProvider,
                    hasLongPressSelection: onLongPressSelection != nil,
                    onPan: { event in
                        handlePan(event, width: width)
                    },
                    onTap: { point in
                        handleTap(at: point, width: width, height: height)
                    },
                    onLongPressSelection: onLongPressSelection,
                    onPencilDrawingStarted: onPencilDrawingStarted
                )
                .frame(width: width, height: height)
            }
            .frame(width: width, height: height)
            .clipped()
            .onChange(of: width) { _, _ in
                if isBusyTurning {
                    cancelCurrentTurn()
                }
            }
        }
        .onChange(of: controller.request?.id) { _, _ in
            handleRequestIfNeeded()
        }
        .onChange(of: controller.pageCount) { _, _ in
            cancelCurrentTurn()
        }
        .onChange(of: controller.configurationToken) { _, _ in
            lastHandledRequestID = controller.request?.id
            cancelCurrentTurn()
        }
        .onChange(of: isInteractionEnabled) { _, enabled in
            if !enabled {
                cancelCurrentTurn()
            }
        }
        .onChange(of: controller.currentPage) { _, _ in
            if !isAnimating {
                turnDirection = nil
                turnAmount = 0
            }
        }
        .onChange(of: isBusyTurning, initial: true) { _, busy in
            if controller.isInteracting != busy {
                controller.isInteracting = busy
            }
        }
    }

    // MARK: - Continuous Drag Physics (Pause-then-Release Continues Directly Forward)

    private func handlePan(_ event: IOSPanEvent, width: CGFloat) {
        guard isInteractionEnabled, controller.isReady, !isFingerDrawingActive else {
            if isBusyTurning && !isAnimating {
                snapBackCurrentTurn()
            }
            return
        }

        switch event.phase {
        case .began:
            guard !isAnimating else { return }
            panPeakLeftX = min(0, event.translation.x)
            panPeakRightX = max(0, event.translation.x)

        case .changed:
            guard !isAnimating else { return }
            let tx = event.translation.x
            panPeakLeftX = min(panPeakLeftX, tx)
            panPeakRightX = max(panPeakRightX, tx)

            let dragSpan = max(width * 0.42, 200)
            if tx < -2 {
                guard !controller.isLastPage else {
                    turnDirection = nil
                    turnAmount = 0
                    return
                }
                turnDirection = .forward
                turnAmount = min(max(Double(-tx / dragSpan), 0), 0.98)
            } else if tx > 2 {
                guard !controller.isFirstPage else {
                    turnDirection = nil
                    turnAmount = 0
                    return
                }
                turnDirection = .backward
                turnAmount = min(max(Double(tx / dragSpan), 0), 0.98)
            } else {
                turnAmount = 0
            }

        case .ended:
            guard !isAnimating else { return }
            let tx = event.translation.x
            let vx = event.velocity.x

            switch turnDirection {
            case .forward:
                // Only treat as cancel if user deliberately pulled back toward the start
                // without crossing the midpoint; pausing after dragging forward continues directly!
                let pulledBack = tx - panPeakLeftX
                let intentionallyCancelled = pulledBack > 28 && (-tx) < width * 0.45
                let wantsNext = !intentionallyCancelled && (
                    tx <= -28 ||
                    (vx <= -200 && tx <= -10) ||
                    turnAmount >= 0.45
                )
                if wantsNext, !controller.isLastPage {
                    finishTurn(to: controller.currentPage + 1)
                } else {
                    snapBackCurrentTurn()
                }

            case .backward:
                let pulledBack = panPeakRightX - tx
                let intentionallyCancelled = pulledBack > 28 && tx < width * 0.45
                let wantsPrevious = !intentionallyCancelled && (
                    tx >= 28 ||
                    (vx >= 200 && tx >= 10) ||
                    turnAmount >= 0.45
                )
                if wantsPrevious, !controller.isFirstPage {
                    finishTurn(to: controller.currentPage - 1)
                } else {
                    snapBackCurrentTurn()
                }

            case nil:
                // Fast flick that ended before .changed set turnDirection
                if vx <= -240 && tx <= -12 && !controller.isLastPage {
                    finishTurn(to: controller.currentPage + 1)
                } else if vx >= 240 && tx >= 12 && !controller.isFirstPage {
                    finishTurn(to: controller.currentPage - 1)
                }
            }

            panPeakLeftX = 0
            panPeakRightX = 0

        case .cancelled:
            panPeakLeftX = 0
            panPeakRightX = 0
            if !isAnimating {
                snapBackCurrentTurn()
            }
        }
    }

    private func handleTap(at location: CGPoint, width: CGFloat, height: CGFloat) {
        guard controller.isReady, isInteractionEnabled, !isFingerDrawingActive, !isBusyTurning else { return }
        guard location.y > tapTopInset, location.y < height - tapBottomInset else { return }

        if let onTapIntercept, onTapIntercept(location) {
            return
        }

        let edgeWidth = width * 0.28
        if location.x < edgeWidth {
            guard !controller.isFirstPage else { return }
            finishTurn(to: controller.currentPage - 1)
        } else if location.x > width - edgeWidth {
            guard !controller.isLastPage else { return }
            finishTurn(to: controller.currentPage + 1)
        } else {
            onCenterTap()
        }
    }

    private func handleRequestIfNeeded() {
        guard isInteractionEnabled,
              controller.isReady,
              let request = controller.request,
              request.id != lastHandledRequestID,
              !isAnimating
        else {
            return
        }
        lastHandledRequestID = request.id
        let target = min(max(request.target, 0), max(controller.pageCount - 1, 0))
        guard target != controller.currentPage else { return }

        if abs(target - controller.currentPage) == 1 {
            finishTurn(to: target)
        } else {
            cancelCurrentTurn()
            controller.setCurrentPage(target)
            onPageCommitted(target)
        }
    }

    private func finishTurn(to target: Int) {
        guard isInteractionEnabled,
              !isAnimating,
              target >= 0,
              target < controller.pageCount,
              target != controller.currentPage
        else {
            return
        }
        let desiredDirection: BookTurnDirection = target > controller.currentPage ? .forward : .backward
        let generation = turnGeneration
        isAnimating = true

        let needsStageMount = (turnDirection != desiredDirection)
        if needsStageMount {
            var mountTransaction = Transaction()
            mountTransaction.disablesAnimations = true
            withTransaction(mountTransaction) {
                turnDirection = desiredDirection
                turnAmount = 0
            }
        }

        // Continue directly from current `turnAmount` to 1.0 with proportional remaining duration.
        let remaining = max(0.18, 1 - turnAmount)
        let baseDuration = usesCenterSpine ? 0.42 : 0.34
        let duration = max(0.14, baseDuration * remaining)

        let runAnimation = {
            guard generation == turnGeneration else { return }
            withAnimation(.timingCurve(0.22, 0.78, 0.25, 1.0, duration: duration)) {
                turnAmount = 1
            } completion: {
                guard generation == turnGeneration else { return }
                var resetTransaction = Transaction()
                resetTransaction.disablesAnimations = true
                withTransaction(resetTransaction) {
                    controller.setCurrentPage(target)
                    turnDirection = nil
                    turnAmount = 0
                    isAnimating = false
                }
                onPageCommitted(target)
                Task { @MainActor in
                    await Task.yield()
                    handleRequestIfNeeded()
                }
            }
        }

        if needsStageMount {
            Task { @MainActor in
                await Task.yield()
                runAnimation()
            }
        } else {
            runAnimation()
        }
    }

    private func snapBackCurrentTurn() {
        guard turnDirection != nil else { return }
        let generation = turnGeneration
        isAnimating = true
        let duration = max(0.14, 0.24 * max(0.35, turnAmount))
        withAnimation(.snappy(duration: duration, extraBounce: 0.02)) {
            turnAmount = 0
        } completion: {
            guard generation == turnGeneration else { return }
            var resetTransaction = Transaction()
            resetTransaction.disablesAnimations = true
            withTransaction(resetTransaction) {
                turnDirection = nil
                turnAmount = 0
                isAnimating = false
            }
        }
    }

    private func cancelCurrentTurn() {
        turnGeneration &+= 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            turnDirection = nil
            turnAmount = 0
            isAnimating = false
        }
    }

    // MARK: - Stage Builders

    @ViewBuilder
    private func centerSpineTurnStage(
        direction: BookTurnDirection,
        progress: Double,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let halfWidth = width / 2
        let isDark = colorScheme == .dark
        let current = controller.currentPage

        switch direction {
        case .forward:
            let next = current + 1
            let hasNext = next < controller.pageCount
            ZStack {
                HStack(spacing: 0) {
                    leftHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: false, shadowAtTrailing: true, isDark: isDark))
                    if hasNext {
                        rightHalf(of: next, fullWidth: width, halfWidth: halfWidth, height: height)
                            .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: true, shadowAtTrailing: false, isDark: isDark))
                    } else {
                        Color.clear.frame(width: halfWidth, height: height)
                    }
                }
                centerSpineCrease(width: width, height: height)
                if hasNext {
                    rightHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: true, isRightSide: true, isDark: isDark))
                        .position(x: halfWidth + halfWidth / 2, y: height / 2)
                    leftHalf(of: next, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: false, isRightSide: false, isDark: isDark))
                        .position(x: halfWidth / 2, y: height / 2)
                }
            }
        case .backward:
            let previous = current - 1
            let hasPrevious = previous >= 0
            ZStack {
                HStack(spacing: 0) {
                    if hasPrevious {
                        leftHalf(of: previous, fullWidth: width, halfWidth: halfWidth, height: height)
                            .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: true, shadowAtTrailing: true, isDark: isDark))
                    } else {
                        Color.clear.frame(width: halfWidth, height: height)
                    }
                    rightHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: false, shadowAtTrailing: false, isDark: isDark))
                }
                centerSpineCrease(width: width, height: height)
                if hasPrevious {
                    leftHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: true, isRightSide: false, isDark: isDark))
                        .position(x: halfWidth / 2, y: height / 2)
                    rightHalf(of: previous, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: false, isRightSide: true, isDark: isDark))
                        .position(x: halfWidth + halfWidth / 2, y: height / 2)
                }
            }
        }
    }

    @ViewBuilder
    private func singleLeafTurnStage(
        direction: BookTurnDirection,
        progress: Double,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let isDark = colorScheme == .dark
        let current = controller.currentPage
        switch direction {
        case .forward:
            let next = current + 1
            ZStack {
                if next < controller.pageCount {
                    pageSlot(for: next, width: width, height: height)
                }
                pageSlot(for: current, width: width, height: height)
                    .modifier(SingleLeafTurnModifier(liftAmount: progress, isDark: isDark))
            }
        case .backward:
            let previous = current - 1
            ZStack {
                pageSlot(for: current, width: width, height: height)
                if previous >= 0 {
                    pageSlot(for: previous, width: width, height: height)
                        .modifier(SingleLeafTurnModifier(liftAmount: 1 - progress, isDark: isDark))
                }
            }
        }
    }

    private func leftHalf(of index: Int, fullWidth: CGFloat, halfWidth: CGFloat, height: CGFloat) -> some View {
        pageSlot(for: index, width: fullWidth, height: height)
            .frame(width: halfWidth, height: height, alignment: .leading)
            .clipped()
    }

    private func rightHalf(of index: Int, fullWidth: CGFloat, halfWidth: CGFloat, height: CGFloat) -> some View {
        pageSlot(for: index, width: fullWidth, height: height)
            .frame(width: halfWidth, height: height, alignment: .trailing)
            .clipped()
    }

    private func centerSpineCrease(width: CGFloat, height: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        return ZStack {
            LinearGradient(
                colors: [
                    .clear,
                    Color.black.opacity(isDark ? 0.18 : 0.05),
                    Color.black.opacity(isDark ? 0.30 : 0.11),
                    Color.black.opacity(isDark ? 0.18 : 0.05),
                    .clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 28, height: height)

            Rectangle()
                .fill(Color.black.opacity(isDark ? 0.34 : 0.08))
                .frame(width: 0.5, height: height)
        }
        .position(x: width / 2, y: height / 2)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func pageSlot(for index: Int, width: CGFloat, height: CGFloat) -> some View {
        if controller.isReady, index >= 0, index < controller.pageCount {
            content(index)
                .frame(width: width, height: height)
                .id(index)
        } else {
            Color.clear.frame(width: width, height: height)
        }
    }
}

// MARK: - iOS / iPadOS Gesture & Native PencilKit Overlay

private final class IOSReaderOverlayContainerView: UIView {
    var onLayoutSubviews: (() -> Void)?
    var onDidMoveToWindow: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayoutSubviews?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onDidMoveToWindow?()
        }
    }
}

private struct IOSReaderGestureAndPencilOverlay: UIViewRepresentable {
    let currentPage: Int
    let isReady: Bool
    let isInteractionEnabled: Bool
    let isTransitioning: Bool
    let isFingerDrawingActive: Bool
    let handwritingBookID: UUID?
    let drawingStore: PDFDrawingStore?
    let handwritingController: HandwritingToolController?
    let txtHandwritingMapProvider: ((Int) -> TXTPageHandwritingMap?)?
    let hasLongPressSelection: Bool
    let onPan: (IOSPanEvent) -> Void
    let onTap: (CGPoint) -> Void
    let onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Void)?
    let onPencilDrawingStarted: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> IOSReaderOverlayContainerView {
        let container = IOSReaderOverlayContainerView(frame: .zero)
        container.backgroundColor = .clear
        container.isOpaque = false

        let fingerOnly = [NSNumber(value: UITouch.TouchType.direct.rawValue)]

        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.allowedTouchTypes = fingerOnly
        pan.delegate = context.coordinator
        container.addGestureRecognizer(pan)
        context.coordinator.panRecognizer = pan

        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.30
        longPress.allowableMovement = 8
        longPress.cancelsTouchesInView = false
        longPress.allowedTouchTypes = fingerOnly
        container.addGestureRecognizer(longPress)
        context.coordinator.longPressRecognizer = longPress

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        tap.allowedTouchTypes = fingerOnly
        tap.require(toFail: longPress)
        tap.require(toFail: pan)
        container.addGestureRecognizer(tap)
        context.coordinator.tapRecognizer = tap

        #if canImport(PencilKit)
        if drawingStore != nil && handwritingBookID != nil {
            let canvas = TXTPencilCanvasView(frame: container.bounds)
            canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.bounces = false
            canvas.showsHorizontalScrollIndicator = false
            canvas.showsVerticalScrollIndicator = false
            canvas.contentInsetAdjustmentBehavior = .never
            canvas.drawingPolicy = .pencilOnly
            canvas.delegate = context.coordinator
            context.coordinator.disableInternalNonDrawingGestures(on: canvas)
            container.addSubview(canvas)
            context.coordinator.canvasView = canvas

            let pencilDetector = UILongPressGestureRecognizer(
                target: context.coordinator,
                action: #selector(Coordinator.handlePencilContact(_:))
            )
            pencilDetector.minimumPressDuration = 0.0
            pencilDetector.allowableMovement = .greatestFiniteMagnitude
            pencilDetector.cancelsTouchesInView = false
            pencilDetector.delaysTouchesBegan = false
            pencilDetector.delaysTouchesEnded = false
            pencilDetector.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            pencilDetector.delegate = context.coordinator
            container.addGestureRecognizer(pencilDetector)
            context.coordinator.pencilDetectorRecognizer = pencilDetector
        }
        #endif

        context.coordinator.containerView = container
        let coordinatorRef = context.coordinator
        container.onLayoutSubviews = { [weak coordinatorRef] in
            #if canImport(PencilKit)
            coordinatorRef?.syncHandwritingCanvas(forceReload: false)
            #endif
        }
        container.onDidMoveToWindow = { [weak coordinatorRef] in
            #if canImport(PencilKit)
            coordinatorRef?.handleDidMoveToWindow()
            #endif
        }

        return container
    }

    func updateUIView(_ uiView: IOSReaderOverlayContainerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.containerView = uiView

        let canInteract = isInteractionEnabled && isReady
        let canFlipAndTap = canInteract && !isFingerDrawingActive
        coordinator.panRecognizer?.isEnabled = canFlipAndTap
        coordinator.tapRecognizer?.isEnabled = canFlipAndTap
        let allowLongPress = (canFlipAndTap || coordinator.isLongPressActive) && hasLongPressSelection
        coordinator.longPressRecognizer?.isEnabled = allowLongPress

        #if canImport(PencilKit)
        coordinator.pencilDetectorRecognizer?.isEnabled = canInteract
        coordinator.syncHandwritingCanvas(forceReload: false)
        #endif
    }

    static func dismantleUIView(_ uiView: IOSReaderOverlayContainerView, coordinator: Coordinator) {
        uiView.onLayoutSubviews = nil
        uiView.onDidMoveToWindow = nil
        #if canImport(PencilKit)
        coordinator.flushCurrentTXTDrawing()
        #endif
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate, PKCanvasViewDelegate {
        var parent: IOSReaderGestureAndPencilOverlay
        weak var containerView: UIView?
        weak var panRecognizer: UIPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        var isLongPressActive = false

        #if canImport(PencilKit)
        weak var canvasView: PKCanvasView?
        weak var pencilDetectorRecognizer: UILongPressGestureRecognizer?
        private var loadedCanvasBookID: UUID?
        private var loadedCanvasPageIndex: Int?
        private var loadedCanvasSize: CGSize = .zero
        private var loadedHandwritingMap: TXTPageHandwritingMap?
        private var hasLoadedAfterWindow = false
        private var lastUndoToken = 0
        private var lastRedoToken = 0
        private var lastClearToken = 0
        private var isApplyingCanvasProgrammaticChange = false
        #endif

        init(parent: IOSReaderGestureAndPencilOverlay) {
            self.parent = parent
        }

        // MARK: - Gesture Handlers

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === panRecognizer,
               let pan = gestureRecognizer as? UIPanGestureRecognizer,
               let view = pan.view {
                guard !isLongPressActive else { return false }
                let vel = pan.velocity(in: view)
                // Only capture mostly horizontal drags so vertical gestures don't hijack scrolling.
                if abs(vel.y) > abs(vel.x) * 1.45 && abs(vel.x) < 12 {
                    return false
                }
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            #if canImport(PencilKit)
            if gestureRecognizer === pencilDetectorRecognizer || otherGestureRecognizer === pencilDetectorRecognizer {
                return true
            }
            #endif
            return false
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            let velocity = recognizer.velocity(in: view)

            let phase: IOSPanEvent.Phase
            switch recognizer.state {
            case .began: phase = .began
            case .changed: phase = .changed
            case .ended: phase = .ended
            case .cancelled, .failed: phase = .cancelled
            default: return
            }

            parent.onPan(IOSPanEvent(phase: phase, translation: translation, velocity: velocity))
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onTap(recognizer.location(in: view))
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view,
                  let onLongPressSelection = parent.onLongPressSelection,
                  parent.isReady,
                  !parent.isTransitioning
            else {
                return
            }

            let location = recognizer.location(in: view)
            switch recognizer.state {
            case .began:
                guard parent.isInteractionEnabled else { return }
                isLongPressActive = true
                onLongPressSelection(.began, location)
            case .changed:
                guard isLongPressActive else { return }
                onLongPressSelection(.changed, location)
            case .ended, .cancelled, .failed:
                guard isLongPressActive else { return }
                isLongPressActive = false
                onLongPressSelection(.ended, location)
            default:
                break
            }
        }

        // MARK: - Native PencilKit Handwriting for TXT Pages

        #if canImport(PencilKit)
        @objc func handlePencilContact(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began {
                parent.onPencilDrawingStarted?()
            }
        }

        func disableInternalNonDrawingGestures(on canvas: PKCanvasView) {
            if canvas.panGestureRecognizer.isEnabled {
                canvas.panGestureRecognizer.isEnabled = false
            }
            if let pinch = canvas.pinchGestureRecognizer, pinch.isEnabled {
                pinch.isEnabled = false
            }
            let drawingGR = canvas.drawingGestureRecognizer
            func stripNonDrawingRecognizers(in view: UIView) {
                if let recognizers = view.gestureRecognizers {
                    for gr in recognizers {
                        if gr === drawingGR { continue }
                        if gr is UIPanGestureRecognizer ||
                            gr is UIPinchGestureRecognizer ||
                            gr is UILongPressGestureRecognizer ||
                            gr is UITapGestureRecognizer {
                            if gr.isEnabled {
                                gr.isEnabled = false
                            }
                        }
                    }
                }
                for subview in view.subviews {
                    stripNonDrawingRecognizers(in: subview)
                }
            }
            stripNonDrawingRecognizers(in: canvas)
        }

        func handleDidMoveToWindow() {
            let needsInitialReload = !hasLoadedAfterWindow
            hasLoadedAfterWindow = true
            syncHandwritingCanvas(forceReload: needsInitialReload)
        }

        func syncHandwritingCanvas(forceReload: Bool) {
            guard let canvas = canvasView,
                  let container = containerView,
                  let bookID = parent.handwritingBookID,
                  let store = parent.drawingStore,
                  let controller = parent.handwritingController
            else {
                return
            }

            let viewSize = container.bounds.size
            guard viewSize.width > 1, viewSize.height > 1 else { return }

            disableInternalNonDrawingGestures(on: canvas)

            let canDraw = parent.isInteractionEnabled && parent.isReady && !parent.isTransitioning
            canvas.isUserInteractionEnabled = canDraw
            canvas.isHidden = parent.isTransitioning || !parent.isReady
            container.bringSubviewToFront(canvas)

            let desiredPolicy: PKCanvasViewDrawingPolicy = parent.isFingerDrawingActive ? .anyInput : .pencilOnly
            if canvas.drawingPolicy != desiredPolicy {
                canvas.drawingPolicy = desiredPolicy
            }

            let pageIdx = parent.currentPage
            let currentMap = parent.txtHandwritingMapProvider?(pageIdx)
            let inkScale = max(0.5, currentMap?.inkScale ?? 1.0)

            let uiColor = UIColor(
                red: CGFloat((controller.inkColor.hex >> 16) & 0xFF) / 255,
                green: CGFloat((controller.inkColor.hex >> 8) & 0xFF) / 255,
                blue: CGFloat(controller.inkColor.hex & 0xFF) / 255,
                alpha: 1
            )
            switch controller.tool {
            case .pen:
                canvas.tool = PKInkingTool(.pen, color: uiColor, width: controller.weight.penWidth * inkScale)
            case .marker:
                canvas.tool = PKInkingTool(.marker, color: uiColor.withAlphaComponent(0.36), width: controller.weight.markerWidth * inkScale)
            case .eraser:
                canvas.tool = PKEraserTool(.vector)
            }

            let pageChanged = loadedCanvasBookID != bookID || loadedCanvasPageIndex != pageIdx
            let sizeChanged = abs(loadedCanvasSize.width - viewSize.width) > 0.5 ||
                abs(loadedCanvasSize.height - viewSize.height) > 0.5
            let mapChanged = loadedHandwritingMap != currentMap

            if forceReload || pageChanged || sizeChanged || mapChanged {
                if !pageChanged && (sizeChanged || mapChanged) && loadedCanvasSize.width > 1 && !canvas.drawing.strokes.isEmpty {
                    persistTXTDrawing(
                        from: canvas,
                        bookID: bookID,
                        pageIndex: pageIdx,
                        size: loadedCanvasSize,
                        map: loadedHandwritingMap,
                        store: store
                    )
                }
                canvas.frame = container.bounds
                canvas.contentSize = viewSize
                loadTXTDrawing(
                    into: canvas,
                    bookID: bookID,
                    pageIndex: pageIdx,
                    size: viewSize,
                    map: currentMap,
                    store: store,
                    controller: controller
                )
            }

            if lastUndoToken != controller.undoToken {
                lastUndoToken = controller.undoToken
                canvas.undoManager?.undo()
                syncTXTUndoState(from: canvas, controller: controller)
            }
            if lastRedoToken != controller.redoToken {
                lastRedoToken = controller.redoToken
                canvas.undoManager?.redo()
                syncTXTUndoState(from: canvas, controller: controller)
            }
            if lastClearToken != controller.clearToken {
                lastClearToken = controller.clearToken
                if !canvas.drawing.strokes.isEmpty {
                    canvas.drawing = PKDrawing()
                    store.savePKDrawingData(nil, bookID: bookID, pageIndex: pageIdx)
                }
                syncTXTUndoState(from: canvas, controller: controller)
            }
        }

        private func loadTXTDrawing(
            into canvas: PKCanvasView,
            bookID: UUID,
            pageIndex: Int,
            size: CGSize,
            map: TXTPageHandwritingMap?,
            store: PDFDrawingStore,
            controller: HandwritingToolController
        ) {
            isApplyingCanvasProgrammaticChange = true
            defer { isApplyingCanvasProgrammaticChange = false }

            loadedCanvasBookID = bookID
            loadedCanvasPageIndex = pageIndex
            loadedCanvasSize = size
            loadedHandwritingMap = map

            if let data = store.pkDrawingData(bookID: bookID, pageIndex: pageIndex),
               let canonical = try? PKDrawing(data: data) {
                if let map {
                    canvas.drawing = TXTHandwritingTransform.toScreen(canonical, map: map)
                } else {
                    let sx = size.width / TXTCanvasMetrics.canonicalSize.width
                    let sy = size.height / TXTCanvasMetrics.canonicalSize.height
                    canvas.drawing = canonical.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
                }
            } else {
                canvas.drawing = PKDrawing()
            }
            canvas.undoManager?.removeAllActions()
            syncTXTUndoState(from: canvas, controller: controller)
        }

        func flushCurrentTXTDrawing() {
            guard let canvas = canvasView,
                  let bookID = loadedCanvasBookID ?? parent.handwritingBookID,
                  let pageIndex = loadedCanvasPageIndex,
                  let store = parent.drawingStore,
                  loadedCanvasSize.width > 1,
                  loadedCanvasSize.height > 1,
                  !canvas.drawing.strokes.isEmpty
            else {
                return
            }
            persistTXTDrawing(
                from: canvas,
                bookID: bookID,
                pageIndex: pageIndex,
                size: loadedCanvasSize,
                map: loadedHandwritingMap,
                store: store
            )
        }

        private func persistTXTDrawing(
            from canvas: PKCanvasView,
            bookID: UUID,
            pageIndex: Int,
            size: CGSize,
            map: TXTPageHandwritingMap?,
            store: PDFDrawingStore
        ) {
            guard size.width > 1, size.height > 1 else { return }
            if canvas.drawing.strokes.isEmpty {
                store.savePKDrawingData(nil, bookID: bookID, pageIndex: pageIndex)
            } else {
                let canonical: PKDrawing
                if let map {
                    canonical = TXTHandwritingTransform.toCanonical(canvas.drawing, map: map)
                } else {
                    let sx = TXTCanvasMetrics.canonicalSize.width / size.width
                    let sy = TXTCanvasMetrics.canonicalSize.height / size.height
                    canonical = canvas.drawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
                }
                store.savePKDrawingData(canonical.dataRepresentation(), bookID: bookID, pageIndex: pageIndex)
            }
        }

        private func syncTXTUndoState(from canvas: PKCanvasView, controller: HandwritingToolController) {
            controller.canUndo = canvas.undoManager?.canUndo ?? false
            controller.canRedo = canvas.undoManager?.canRedo ?? false
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            if !parent.isFingerDrawingActive {
                parent.onPencilDrawingStarted?()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingCanvasProgrammaticChange,
                  let bookID = parent.handwritingBookID,
                  let store = parent.drawingStore,
                  let controller = parent.handwritingController
            else {
                return
            }
            let pageIdx = parent.currentPage
            let size = loadedCanvasSize.width > 1 ? loadedCanvasSize : canvasView.bounds.size
            let map = loadedHandwritingMap ?? parent.txtHandwritingMapProvider?(pageIdx)
            persistTXTDrawing(
                from: canvasView,
                bookID: bookID,
                pageIndex: pageIdx,
                size: size,
                map: map,
                store: store
            )
            syncTXTUndoState(from: canvasView, controller: controller)
        }
        #endif
    }
}
#endif

// MARK: - macOS 3D Book Page-Turn Pager (Single-Leaf & Center-Spine)

#if !canImport(UIKit)
private struct MacBookFlipPager<PageContent: View>: View {
    @Bindable var controller: PagerController
    let isInteractionEnabled: Bool
    let isHandwritingMode: Bool
    let usesCenterSpine: Bool
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    let isPointOverSelectableText: ((CGPoint) -> Bool)?
    let onMacClick: ((CGPoint, Int) -> Bool)?
    let onMacDragSelection: ((PageLongPressPhase, CGPoint) -> Void)?
    let onTapIntercept: ((CGPoint) -> Bool)?
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    @ViewBuilder let content: (Int) -> PageContent

    @Environment(\.colorScheme) private var colorScheme

    private enum ScrollAxis {
        case undecided
        case horizontal
        case vertical
    }

    @State private var turnDirection: BookTurnDirection?
    @State private var turnAmount: Double = 0
    @State private var isAnimating = false
    @State private var turnGeneration = 0
    @State private var scrollAxis: ScrollAxis = .undecided
    @State private var scrollAccumX: CGFloat = 0
    @State private var scrollAccumY: CGFloat = 0
    @State private var scrollPeakLeftX: CGFloat = 0
    @State private var scrollPeakRightX: CGFloat = 0
    @State private var scrollLastDeltaX: CGFloat = 0
    @State private var scrollCommittedTurn = false
    @State private var lastDiscreteWheelTime: CFTimeInterval = 0

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)

            ZStack {
                if let direction = turnDirection {
                    if usesCenterSpine {
                        centerSpineTurnStage(
                            direction: direction,
                            progress: turnAmount,
                            width: width,
                            height: height
                        )
                    } else {
                        singleLeafTurnStage(
                            direction: direction,
                            progress: turnAmount,
                            width: width,
                            height: height
                        )
                    }
                } else {
                    pageSlot(for: controller.currentPage, width: width, height: height)

                    if usesCenterSpine {
                        centerSpineCrease(width: width, height: height)
                    }
                }

                MacReaderInputOverlay(
                    isEnabled: isInteractionEnabled && controller.isReady,
                    isHandwritingMode: isHandwritingMode,
                    isPointOverSelectableText: isPointOverSelectableText,
                    onScroll: { event in
                        handleMacScroll(event, width: width)
                    },
                    onClick: { point, clickCount in
                        handleMacClick(at: point, clickCount: clickCount, width: width, height: height)
                    },
                    onDragSelection: { phase, point in
                        onMacDragSelection?(phase, point)
                    }
                )
                .frame(width: width, height: height)
            }
            .frame(width: width, height: height)
            .clipped()
            .onChange(of: width) { _, _ in
                if isAnimating || turnDirection != nil {
                    cancelCurrentTurn()
                }
            }
        }
        .onChange(of: controller.request?.id) { _, _ in
            handleRequestIfNeeded()
        }
        .onChange(of: controller.pageCount) { _, _ in
            cancelCurrentTurn()
        }
        .onChange(of: controller.configurationToken) { _, _ in
            cancelCurrentTurn()
        }
        .onChange(of: isInteractionEnabled) { _, enabled in
            if !enabled {
                cancelCurrentTurn()
            }
        }
        .onChange(of: controller.currentPage) { _, _ in
            if !isAnimating {
                turnDirection = nil
                turnAmount = 0
            }
        }
        .onChange(of: turnDirection != nil || isAnimating, initial: true) { _, busy in
            if controller.isInteracting != busy {
                controller.isInteracting = busy
            }
        }
    }

    @ViewBuilder
    private func centerSpineTurnStage(
        direction: BookTurnDirection,
        progress: Double,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let halfWidth = width / 2
        let isDark = colorScheme == .dark
        let current = controller.currentPage

        switch direction {
        case .forward:
            let next = current + 1
            let hasNext = next < controller.pageCount
            ZStack {
                HStack(spacing: 0) {
                    leftHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: false, shadowAtTrailing: true, isDark: isDark))
                    if hasNext {
                        rightHalf(of: next, fullWidth: width, halfWidth: halfWidth, height: height)
                            .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: true, shadowAtTrailing: false, isDark: isDark))
                    } else {
                        Color.clear.frame(width: halfWidth, height: height)
                    }
                }
                centerSpineCrease(width: width, height: height)
                if hasNext {
                    rightHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: true, isRightSide: true, isDark: isDark))
                        .position(x: halfWidth + halfWidth / 2, y: height / 2)
                    leftHalf(of: next, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: false, isRightSide: false, isDark: isDark))
                        .position(x: halfWidth / 2, y: height / 2)
                }
            }
        case .backward:
            let previous = current - 1
            let hasPrevious = previous >= 0
            ZStack {
                HStack(spacing: 0) {
                    if hasPrevious {
                        leftHalf(of: previous, fullWidth: width, halfWidth: halfWidth, height: height)
                            .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: true, shadowAtTrailing: true, isDark: isDark))
                    } else {
                        Color.clear.frame(width: halfWidth, height: height)
                    }
                    rightHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(SpreadUnderShadowModifier(progress: progress, isFirstHalf: false, shadowAtTrailing: false, isDark: isDark))
                }
                centerSpineCrease(width: width, height: height)
                if hasPrevious {
                    leftHalf(of: current, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: true, isRightSide: false, isDark: isDark))
                        .position(x: halfWidth / 2, y: height / 2)
                    rightHalf(of: previous, fullWidth: width, halfWidth: halfWidth, height: height)
                        .modifier(CenterSpineLeafModifier(progress: progress, isLiftingLeaf: false, isRightSide: true, isDark: isDark))
                        .position(x: halfWidth + halfWidth / 2, y: height / 2)
                }
            }
        }
    }

    @ViewBuilder
    private func singleLeafTurnStage(
        direction: BookTurnDirection,
        progress: Double,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let isDark = colorScheme == .dark
        let current = controller.currentPage
        switch direction {
        case .forward:
            let next = current + 1
            ZStack {
                if next < controller.pageCount {
                    pageSlot(for: next, width: width, height: height)
                }
                pageSlot(for: current, width: width, height: height)
                    .modifier(SingleLeafTurnModifier(liftAmount: progress, isDark: isDark))
            }
        case .backward:
            let previous = current - 1
            ZStack {
                pageSlot(for: current, width: width, height: height)
                if previous >= 0 {
                    pageSlot(for: previous, width: width, height: height)
                        .modifier(SingleLeafTurnModifier(liftAmount: 1 - progress, isDark: isDark))
                }
            }
        }
    }

    private func leftHalf(of index: Int, fullWidth: CGFloat, halfWidth: CGFloat, height: CGFloat) -> some View {
        pageSlot(for: index, width: fullWidth, height: height)
            .frame(width: halfWidth, height: height, alignment: .leading)
            .clipped()
    }

    private func rightHalf(of index: Int, fullWidth: CGFloat, halfWidth: CGFloat, height: CGFloat) -> some View {
        pageSlot(for: index, width: fullWidth, height: height)
            .frame(width: halfWidth, height: height, alignment: .trailing)
            .clipped()
    }

    private func centerSpineCrease(width: CGFloat, height: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        return ZStack {
            LinearGradient(
                colors: [
                    .clear,
                    Color.black.opacity(isDark ? 0.18 : 0.05),
                    Color.black.opacity(isDark ? 0.30 : 0.11),
                    Color.black.opacity(isDark ? 0.18 : 0.05),
                    .clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 28, height: height)

            Rectangle()
                .fill(Color.black.opacity(isDark ? 0.34 : 0.08))
                .frame(width: 0.5, height: height)
        }
        .position(x: width / 2, y: height / 2)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func pageSlot(for index: Int, width: CGFloat, height: CGFloat) -> some View {
        if controller.isReady, index >= 0, index < controller.pageCount {
            content(index)
                .frame(width: width, height: height)
                .id(index)
        } else {
            Color.clear.frame(width: width, height: height)
        }
    }

    private func handleMacScroll(_ event: MacScrollEvent, width: CGFloat) {
        guard isInteractionEnabled, !isHandwritingMode, controller.isReady else { return }

        if event.hasPreciseDeltas {
            if event.phase.contains(.mayBegin) || event.phase.contains(.began) {
                scrollAxis = .undecided
                scrollAccumX = 0
                scrollAccumY = 0
                scrollPeakLeftX = 0
                scrollPeakRightX = 0
                scrollLastDeltaX = 0
                scrollCommittedTurn = false
            }

            // Ignore momentum tail after finger lift so a single swipe flips at most 1 page.
            if event.phase.isEmpty && !event.momentumPhase.isEmpty {
                return
            }

            scrollAccumX += event.deltaX
            scrollAccumY += event.deltaY
            scrollPeakLeftX = min(scrollPeakLeftX, scrollAccumX)
            scrollPeakRightX = max(scrollPeakRightX, scrollAccumX)
            if abs(event.deltaX) > 0.1 {
                scrollLastDeltaX = event.deltaX
            }

            if scrollAxis == .undecided && max(abs(scrollAccumX), abs(scrollAccumY)) >= 4 {
                if abs(scrollAccumX) >= abs(scrollAccumY) * 0.85 {
                    scrollAxis = .horizontal
                } else {
                    scrollAxis = .vertical
                }
            }

            switch scrollAxis {
            case .horizontal:
                guard !isAnimating else { return }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    let threshold = max(28, width * 0.05)
                    let forwardCancelled = (scrollAccumX - scrollPeakLeftX) > 28 && (-scrollAccumX) < width * 0.25
                    let backwardCancelled = (scrollPeakRightX - scrollAccumX) > 28 && scrollAccumX < width * 0.25
                    let wantsNext = !forwardCancelled && (scrollAccumX < -threshold || (scrollAccumX < -12 && scrollLastDeltaX < -7))
                    let wantsPrevious = !backwardCancelled && (scrollAccumX > threshold || (scrollAccumX > 12 && scrollLastDeltaX > 7))
                    if wantsNext, !controller.isLastPage {
                        finishTurn(to: controller.currentPage + 1)
                    } else if wantsPrevious, !controller.isFirstPage {
                        finishTurn(to: controller.currentPage - 1)
                    } else {
                        snapBackCurrentTurn()
                    }
                    scrollAxis = .undecided
                    scrollAccumX = 0
                    scrollAccumY = 0
                    scrollPeakLeftX = 0
                    scrollPeakRightX = 0
                    scrollLastDeltaX = 0
                } else {
                    let dragSpan = max(width * 0.28, 160)
                    if scrollAccumX < 0 {
                        guard !controller.isLastPage else {
                            turnDirection = nil
                            turnAmount = 0
                            return
                        }
                        turnDirection = .forward
                        turnAmount = min(max(Double(-scrollAccumX / dragSpan), 0), 0.98)
                    } else if scrollAccumX > 0 {
                        guard !controller.isFirstPage else {
                            turnDirection = nil
                            turnAmount = 0
                            return
                        }
                        turnDirection = .backward
                        turnAmount = min(max(Double(scrollAccumX / dragSpan), 0), 0.98)
                    }
                }

            case .vertical:
                if !scrollCommittedTurn && !isAnimating {
                    let verticalThreshold: CGFloat = 48
                    if scrollAccumY <= -verticalThreshold, !controller.isLastPage {
                        scrollCommittedTurn = true
                        finishTurn(to: controller.currentPage + 1)
                    } else if scrollAccumY >= verticalThreshold, !controller.isFirstPage {
                        scrollCommittedTurn = true
                        finishTurn(to: controller.currentPage - 1)
                    }
                }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    scrollAxis = .undecided
                    scrollAccumX = 0
                    scrollAccumY = 0
                    scrollPeakLeftX = 0
                    scrollPeakRightX = 0
                    scrollCommittedTurn = false
                }

            case .undecided:
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    if turnDirection != nil {
                        snapBackCurrentTurn()
                    }
                    scrollAccumX = 0
                    scrollAccumY = 0
                    scrollPeakLeftX = 0
                    scrollPeakRightX = 0
                }
            }
        } else {
            // Discrete mouse scroll wheel
            guard !isAnimating else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastDiscreteWheelTime >= 0.24 else { return }
            let dominant = abs(event.deltaX) > abs(event.deltaY) ? event.deltaX : event.deltaY
            guard abs(dominant) >= 1 else { return }
            if dominant < 0, !controller.isLastPage {
                lastDiscreteWheelTime = now
                finishTurn(to: controller.currentPage + 1)
            } else if dominant > 0, !controller.isFirstPage {
                lastDiscreteWheelTime = now
                finishTurn(to: controller.currentPage - 1)
            }
        }
    }

    private func handleMacClick(at location: CGPoint, clickCount: Int, width: CGFloat, height: CGFloat) {
        guard controller.isReady, isInteractionEnabled, !isHandwritingMode, !isAnimating else { return }
        if let onMacClick, onMacClick(location, clickCount) {
            return
        }
        guard location.y > tapTopInset, location.y < height - tapBottomInset else { return }
        if let onTapIntercept, onTapIntercept(location) { return }
        onCenterTap()
    }

    private func handleRequestIfNeeded() {
        guard isInteractionEnabled, let request = controller.request, !isAnimating, request.target != controller.currentPage else { return }
        if abs(request.target - controller.currentPage) == 1 {
            finishTurn(to: request.target)
        } else {
            controller.setCurrentPage(request.target)
            turnDirection = nil
            turnAmount = 0
            onPageCommitted(request.target)
        }
    }

    private func finishTurn(to target: Int) {
        guard isInteractionEnabled, !isAnimating, target >= 0, target < controller.pageCount, target != controller.currentPage else { return }
        let desiredDirection: BookTurnDirection = target > controller.currentPage ? .forward : .backward
        let generation = turnGeneration
        isAnimating = true
        let needsStageMount = (turnDirection != desiredDirection)
        if needsStageMount {
            var mountTransaction = Transaction()
            mountTransaction.disablesAnimations = true
            withTransaction(mountTransaction) {
                turnDirection = desiredDirection
                turnAmount = 0
            }
        }
        let duration = max(0.16, (usesCenterSpine ? 0.44 : 0.36) * max(0.22, 1 - turnAmount))
        let runAnimation = {
            guard generation == turnGeneration else { return }
            withAnimation(.timingCurve(0.22, 0.78, 0.25, 1.0, duration: duration)) {
                turnAmount = 1
            } completion: {
                guard generation == turnGeneration else { return }
                var resetTransaction = Transaction()
                resetTransaction.disablesAnimations = true
                withTransaction(resetTransaction) {
                    controller.setCurrentPage(target)
                    turnDirection = nil
                    turnAmount = 0
                    isAnimating = false
                }
                onPageCommitted(target)
                Task { @MainActor in
                    await Task.yield()
                    handleRequestIfNeeded()
                }
            }
        }
        if needsStageMount {
            Task { @MainActor in
                await Task.yield()
                runAnimation()
            }
        } else {
            runAnimation()
        }
    }

    private func snapBackCurrentTurn() {
        guard turnDirection != nil else { return }
        let generation = turnGeneration
        isAnimating = true
        withAnimation(.snappy(duration: 0.24, extraBounce: 0.02)) {
            turnAmount = 0
        } completion: {
            guard generation == turnGeneration else { return }
            var resetTransaction = Transaction()
            resetTransaction.disablesAnimations = true
            withTransaction(resetTransaction) {
                turnDirection = nil
                turnAmount = 0
                isAnimating = false
            }
        }
    }

    private func cancelCurrentTurn() {
        turnGeneration &+= 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            turnDirection = nil
            turnAmount = 0
            isAnimating = false
        }
    }
}
#endif

// MARK: - Shared Cross-Platform 3D Book-Turn Visual Modifiers

private struct CenterSpineLeafModifier: ViewModifier, Animatable {
    var progress: Double
    let isLiftingLeaf: Bool
    let isRightSide: Bool
    let isDark: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let clamped = min(max(progress, 0), 1)
        let isVisible = isLiftingLeaf ? (clamped < 0.5) : (clamped >= 0.5)
        let phase: Double = isLiftingLeaf ? min(max(clamped * 2, 0), 1) : (1 - min(max((clamped - 0.5) * 2, 0), 1))
        let angleDegrees = isRightSide ? (-90 * phase) : (90 * phase)
        let spineAnchor: UnitPoint = isRightSide ? .leading : .trailing
        let edgeShade = Color.black.opacity((isDark ? 0.40 : 0.24) * phase)
        let spineShade = Color.black.opacity((isDark ? 0.20 : 0.10) * phase)
        let highlight = Color.white.opacity((isDark ? 0.06 : 0.15) * sin(phase * .pi))

        return content
            .overlay {
                LinearGradient(
                    colors: isRightSide ? [spineShade, highlight, edgeShade] : [edgeShade, highlight, spineShade],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(angleDegrees), axis: (x: 0, y: 1, z: 0), anchor: spineAnchor, anchorZ: 0, perspective: 0.42)
            .shadow(color: .black.opacity((isDark ? 0.44 : 0.24) * sin(phase * .pi * 0.5)), radius: 18, x: isRightSide ? 8 : -8, y: 0)
            .opacity(isVisible ? 1 : 0)
    }
}

private struct SpreadUnderShadowModifier: ViewModifier, Animatable {
    var progress: Double
    let isFirstHalf: Bool
    let shadowAtTrailing: Bool
    let isDark: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let clamped = min(max(progress, 0), 1)
        let opacity: Double = isFirstHalf
            ? (clamped < 0.5 ? (isDark ? 0.36 : 0.22) * (1 - min(max(clamped * 2, 0), 1) * 0.85) : 0)
            : (clamped >= 0.5 ? (isDark ? 0.34 : 0.20) * (0.2 + min(max((clamped - 0.5) * 2, 0), 1) * 0.8) * (1 - min(max((clamped - 0.5) * 2, 0), 1) * 0.4) : 0)

        return content.overlay {
            if opacity > 0.002 {
                LinearGradient(
                    colors: shadowAtTrailing ? [.clear, Color.black.opacity(opacity)] : [Color.black.opacity(opacity), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .allowsHitTesting(false)
            }
        }
    }
}

private struct SingleLeafTurnModifier: ViewModifier, Animatable {
    var liftAmount: Double
    let isDark: Bool

    var animatableData: Double {
        get { liftAmount }
        set { liftAmount = newValue }
    }

    func body(content: Content) -> some View {
        let phase = min(max(liftAmount, 0), 1)
        let edgeShade = Color.black.opacity((isDark ? 0.36 : 0.22) * phase)
        let spineShade = Color.black.opacity((isDark ? 0.20 : 0.10) * phase)
        let highlight = Color.white.opacity((isDark ? 0.06 : 0.14) * sin(phase * .pi))
        let tailOpacity = phase > 0.92 ? max(0, 1 - (phase - 0.92) / 0.08) : 1.0

        return content
            .overlay {
                if phase > 0.002 {
                    LinearGradient(colors: [spineShade, highlight, edgeShade], startPoint: .leading, endPoint: .trailing)
                        .allowsHitTesting(false)
                }
            }
            .rotation3DEffect(.degrees(-94 * phase), axis: (x: 0, y: 1, z: 0), anchor: .leading, anchorZ: 0, perspective: 0.36)
            .shadow(color: .black.opacity(phase > 0.01 ? (isDark ? 0.42 : 0.22) * (1 - phase * 0.35) : 0), radius: 22, x: 10, y: 0)
            .opacity(tailOpacity)
    }
}
