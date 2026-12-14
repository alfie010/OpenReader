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

struct TXTSpreadHandwritingDescriptor: Equatable {
    let primaryPageIndex: Int
    let primaryMap: TXTPageHandwritingMap?
    let secondaryPageIndex: Int?
    let secondaryMap: TXTPageHandwritingMap?
    let spineScreenX: CGFloat

    var inkScale: CGFloat {
        primaryMap?.inkScale ?? secondaryMap?.inkScale ?? 1.0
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
    var txtSpreadHandwritingProvider: ((Int) -> TXTSpreadHandwritingDescriptor?)? = nil
    var isHandwritingMode: Bool = false
    var onPencilDrawingStarted: (() -> Void)? = nil
    var onTapIntercept: ((CGPoint) -> Bool)? = nil
    var onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil
    var isPointOverSelectableText: ((CGPoint) -> Bool)? = nil
    var onMacClick: ((CGPoint, Int) -> Bool)? = nil
    var onMacDragSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    var onReachEnd: (() -> Void)? = nil
    @ViewBuilder let content: (Int) -> PageContent

    var body: some View {
        #if canImport(UIKit)
        BookCurlPager(
            controller: controller,
            isInteractionEnabled: isInteractionEnabled,
            usesCenterSpine: usesCenterSpine,
            pageBacksideColor: pageBacksideColor,
            tapTopInset: tapTopInset,
            tapBottomInset: tapBottomInset,
            handwritingBookID: handwritingBookID,
            drawingStore: drawingStore,
            handwritingController: handwritingController,
            txtHandwritingMapProvider: txtHandwritingMapProvider,
            txtSpreadHandwritingProvider: txtSpreadHandwritingProvider,
            isHandwritingMode: isHandwritingMode,
            onPencilDrawingStarted: onPencilDrawingStarted,
            onTapIntercept: onTapIntercept,
            onLongPressSelection: onLongPressSelection,
            onCenterTap: onCenterTap,
            onPageCommitted: onPageCommitted,
            onReachEnd: onReachEnd,
            content: content
        )
        // Recreate UIPageViewController cleanly when switching between
        // portrait (.min) and landscape two-column (.mid) spine modes.
        .id(usesCenterSpine)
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
            onReachEnd: onReachEnd,
            content: content
        )
        #endif
    }
}

// MARK: - iOS / iPadOS Native Apple-Books Page-Curl Pager (Single & Center-Spine Spread)

#if canImport(UIKit)
private enum BookPageSlice: Equatable {
    case full
    case left
    case right
}

private struct BookPageSliceView<PageContent: View>: View {
    let slice: BookPageSlice
    let content: PageContent

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch slice {
        case .full:
            content
        case .left:
            GeometryReader { geo in
                let halfWidth = max(geo.size.width, 1)
                let height = max(geo.size.height, 1)
                let isDark = colorScheme == .dark

                content
                    .frame(width: halfWidth * 2, height: height)
                    .frame(width: halfWidth, height: height, alignment: .leading)
                    .clipped()
                    .overlay(alignment: .trailing) {
                        LinearGradient(
                            colors: [
                                .clear,
                                Color.black.opacity(isDark ? 0.16 : 0.045),
                                Color.black.opacity(isDark ? 0.28 : 0.095)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 14, height: height)
                        .allowsHitTesting(false)
                    }
            }
        case .right:
            GeometryReader { geo in
                let halfWidth = max(geo.size.width, 1)
                let height = max(geo.size.height, 1)
                let isDark = colorScheme == .dark

                content
                    .frame(width: halfWidth * 2, height: height)
                    .frame(width: halfWidth, height: height, alignment: .trailing)
                    .clipped()
                    .overlay(alignment: .leading) {
                        LinearGradient(
                            colors: [
                                Color.black.opacity(isDark ? 0.28 : 0.095),
                                Color.black.opacity(isDark ? 0.16 : 0.045),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 14, height: height)
                        .allowsHitTesting(false)
                    }
            }
        }
    }
}

private final class PageHostingController<PageContent: View>: UIHostingController<BookPageSliceView<PageContent>> {
    let pageIndex: Int
    let slice: BookPageSlice

    init(pageIndex: Int, slice: BookPageSlice, content: PageContent) {
        self.pageIndex = pageIndex
        self.slice = slice
        super.init(rootView: BookPageSliceView(slice: slice, content: content))
        safeAreaRegions = []
        view.backgroundColor = .clear
    }

    func updateContent(_ content: PageContent) {
        rootView = BookPageSliceView(slice: slice, content: content)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Lightweight themed reverse side of a curling single page so dark mode
/// never shows UIKit's bright washed-out default backside.
private final class PageBacksideViewController: UIViewController {
    let pageIndex: Int
    private let paperColor: UIColor

    init(pageIndex: Int, paperColor: UIColor) {
        self.pageIndex = pageIndex
        self.paperColor = paperColor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let backingView = PageBacksideView(paperColor: paperColor)
        view = backingView
    }
}

private final class PageBacksideView: UIView {
    private let gradientLayer = CAGradientLayer()

    init(paperColor: UIColor) {
        super.init(frame: .zero)
        backgroundColor = paperColor
        isOpaque = true

        // Subtle shading near the outer edge to give the reverse side physical depth.
        gradientLayer.colors = [
            UIColor.black.withAlphaComponent(0.08).cgColor,
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.05).cgColor
        ]
        gradientLayer.locations = [0.0, 0.14, 1.0]
        gradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
        gradientLayer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradientLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
    }
}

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

private final class BookCurlContainerViewController: UIViewController {
    let pageViewController: UIPageViewController
    var onLayoutSubviews: (() -> Void)?
    var onDidAppear: (() -> Void)?

    init(pageViewController: UIPageViewController) {
        self.pageViewController = pageViewController
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(pageViewController)
        pageViewController.view.frame = view.bounds
        pageViewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pageViewController.view)
        pageViewController.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pageViewController.view.frame = view.bounds
        onLayoutSubviews?()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onDidAppear?()
    }
}

private struct BookCurlPager<PageContent: View>: UIViewControllerRepresentable {
    var controller: PagerController
    let isInteractionEnabled: Bool
    let usesCenterSpine: Bool
    let pageBacksideColor: UIColor?
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    let handwritingBookID: UUID?
    let drawingStore: PDFDrawingStore?
    let handwritingController: HandwritingToolController?
    let txtHandwritingMapProvider: ((Int) -> TXTPageHandwritingMap?)?
    let txtSpreadHandwritingProvider: ((Int) -> TXTSpreadHandwritingDescriptor?)?
    let isHandwritingMode: Bool
    let onPencilDrawingStarted: (() -> Void)?
    let onTapIntercept: ((CGPoint) -> Bool)?
    let onLongPressSelection: ((PageLongPressPhase, CGPoint) -> Void)?
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    let onReachEnd: (() -> Void)?
    let content: (Int) -> PageContent

    var isFingerDrawingActive: Bool {
        isHandwritingMode && (handwritingController?.allowFingerDrawing == true)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self, usesCenterSpine: usesCenterSpine)
    }

    func makeUIViewController(context: Context) -> BookCurlContainerViewController {
        let spineLocation: UIPageViewController.SpineLocation = usesCenterSpine ? .mid : .min
        let pageVC = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: [.spineLocation: NSNumber(value: spineLocation.rawValue)]
        )
        // Always enable double-sided so portrait mode also renders our theme-matched
        // dark/warm paper backside instead of UIKit's bright washed-out default back.
        pageVC.isDoubleSided = true
        pageVC.dataSource = context.coordinator
        pageVC.delegate = context.coordinator
        pageVC.view.backgroundColor = .clear

        let containerVC = BookCurlContainerViewController(pageViewController: pageVC)
        containerVC.loadViewIfNeeded()

        let fingerOnly = [NSNumber(value: UITouch.TouchType.direct.rawValue)]

        // Disable UIKit's built-in tap recognizer so we have exact control over
        // tap zones (left/right curl, center chrome toggle, and annotation taps).
        // Move UIKit's native curl pan onto containerVC.view (the ancestor of BOTH
        // pageVC.view and the plain PKCanvasView overlay) and restrict it to `.direct`
        // finger touches so Apple Pencil ALWAYS reaches PKCanvasView directly!
        for recognizer in pageVC.gestureRecognizers {
            if recognizer is UITapGestureRecognizer {
                recognizer.isEnabled = false
            } else if let pan = recognizer as? UIPanGestureRecognizer {
                pan.allowedTouchTypes = fingerOnly
                pan.addTarget(context.coordinator, action: #selector(Coordinator.handleNativePanForEndBoundary(_:)))
                pageVC.view.removeGestureRecognizer(pan)
                containerVC.view.addGestureRecognizer(pan)
                context.coordinator.nativePanRecognizer = pan
            }
        }

        // Native long-press recognizer for TXT selection (fails immediately on > 8pt drag,
        // so it NEVER blocks live page curling in the middle of the screen).
        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.30
        longPress.allowableMovement = 8
        longPress.cancelsTouchesInView = false
        longPress.allowedTouchTypes = fingerOnly
        containerVC.view.addGestureRecognizer(longPress)
        context.coordinator.longPressRecognizer = longPress

        // Custom tap recognizer for edge curl, center chrome toggle, and annotation taps.
        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        tap.allowedTouchTypes = fingerOnly
        tap.require(toFail: longPress)
        containerVC.view.addGestureRecognizer(tap)
        context.coordinator.tapGestureRecognizer = tap

        // Fallback swipe recognizers ONLY fire if UIKit's native pan fails
        // (e.g., in landscape .mid if user starts slightly on the left half and flicks left).
        let swipeLeft = UISwipeGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleFallbackSwipe(_:))
        )
        swipeLeft.direction = .left
        swipeLeft.cancelsTouchesInView = false
        swipeLeft.allowedTouchTypes = fingerOnly
        if let nativePan = context.coordinator.nativePanRecognizer {
            swipeLeft.require(toFail: nativePan)
        }
        containerVC.view.addGestureRecognizer(swipeLeft)
        context.coordinator.fallbackSwipeLeft = swipeLeft

        let swipeRight = UISwipeGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleFallbackSwipe(_:))
        )
        swipeRight.direction = .right
        swipeRight.cancelsTouchesInView = false
        swipeRight.allowedTouchTypes = fingerOnly
        if let nativePan = context.coordinator.nativePanRecognizer {
            swipeRight.require(toFail: nativePan)
        }
        containerVC.view.addGestureRecognizer(swipeRight)
        context.coordinator.fallbackSwipeRight = swipeRight

        #if canImport(PencilKit)
        if drawingStore != nil && handwritingBookID != nil {
            // Plain TXTPencilCanvasView with ZERO hitTest override: Pencil touches always
            // draw reliably on real iPad hardware, while finger gestures bubble cleanly to
            // containerVC.view's finger-only recognizers (nativePan, tap, longPress, swipe).
            let canvas = TXTPencilCanvasView(frame: containerVC.view.bounds)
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
            // Host canvas as a sibling ABOVE pageVC.view so UIPageViewController's
            // internal .mid-spine right page NEVER covers the right half of ink!
            containerVC.view.addSubview(canvas)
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
            containerVC.view.addGestureRecognizer(pencilDetector)
            context.coordinator.pencilDetectorRecognizer = pencilDetector
        }
        #endif

        context.coordinator.pageViewController = pageVC
        let coordinatorRef = context.coordinator
        containerVC.onLayoutSubviews = { [weak coordinatorRef] in
            #if canImport(PencilKit)
            coordinatorRef?.syncHandwritingCanvas(forceReload: false)
            #endif
        }
        containerVC.onDidAppear = { [weak coordinatorRef] in
            #if canImport(PencilKit)
            coordinatorRef?.handleContainerDidAppear()
            #endif
        }

        let initialControllers = context.coordinator.makeVisibleViewControllers(for: controller.currentPage)
        pageVC.setViewControllers(initialControllers, direction: .forward, animated: false)
        context.coordinator.lastConfigurationToken = controller.configurationToken
        #if canImport(PencilKit)
        context.coordinator.syncHandwritingCanvas(forceReload: true)
        #endif
        return containerVC
    }

    static func dismantleUIViewController(_ uiViewController: BookCurlContainerViewController, coordinator: Coordinator) {
        uiViewController.onLayoutSubviews = nil
        uiViewController.onDidAppear = nil
        #if canImport(PencilKit)
        coordinator.flushCurrentTXTDrawing()
        #endif
    }

    func updateUIViewController(_ containerVC: BookCurlContainerViewController, context: Context) {
        let pageVC = containerVC.pageViewController
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.pageViewController = pageVC

        let canInteract = isInteractionEnabled && controller.isReady
        let canCurlAndTap = canInteract && !isFingerDrawingActive
        coordinator.nativePanRecognizer?.isEnabled = canCurlAndTap
        coordinator.tapGestureRecognizer?.isEnabled = canCurlAndTap
        coordinator.fallbackSwipeLeft?.isEnabled = canCurlAndTap
        coordinator.fallbackSwipeRight?.isEnabled = canCurlAndTap
        // Keep longPress enabled while a long-press drag is actively running so .changed/.ended finish cleanly.
        let allowLongPress = (canCurlAndTap || coordinator.isLongPressActive) && (onLongPressSelection != nil)
        coordinator.longPressRecognizer?.isEnabled = allowLongPress

        #if canImport(PencilKit)
        coordinator.pencilDetectorRecognizer?.isEnabled = canInteract
        #endif

        // 1. Full reconfiguration (book loaded, font/layout changed, jump to annotation).
        if coordinator.lastConfigurationToken != controller.configurationToken {
            coordinator.lastConfigurationToken = controller.configurationToken
            coordinator.lastHandledRequestID = controller.request?.id
            coordinator.isTransitioning = false
            if controller.isInteracting {
                controller.isInteracting = false
            }

            let target = min(max(controller.currentPage, 0), max(controller.pageCount - 1, 0))
            let freshControllers = coordinator.makeVisibleViewControllers(for: target)
            pageVC.setViewControllers(freshControllers, direction: .forward, animated: false)
            #if canImport(PencilKit)
            coordinator.syncHandwritingCanvas(forceReload: true)
            #endif
            return
        }

        // 2. Refresh visible page(s) in place (theme, annotations, selection, resize).
        if !coordinator.isTransitioning,
           let visibleVCs = pageVC.viewControllers as? [PageHostingController<PageContent>],
           let firstVC = visibleVCs.first {
            if firstVC.pageIndex == controller.currentPage {
                for vc in visibleVCs {
                    vc.updateContent(content(vc.pageIndex))
                }
            } else if controller.request == nil {
                let synced = coordinator.makeVisibleViewControllers(for: controller.currentPage)
                pageVC.setViewControllers(synced, direction: .forward, animated: false)
            }
        }

        #if canImport(PencilKit)
        coordinator.syncHandwritingCanvas(forceReload: false)
        #endif

        // 3. Programmatic page turn request (bottom bar buttons, keyboard arrows).
        if let request = controller.request,
           request.id != coordinator.lastHandledRequestID,
           !coordinator.isTransitioning,
           canInteract {
            coordinator.lastHandledRequestID = request.id
            let target = min(max(request.target, 0), max(controller.pageCount - 1, 0))
            let animated = abs(target - controller.currentPage) == 1
            coordinator.performProgrammaticTurn(to: target, animated: animated)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate, PKCanvasViewDelegate {
        var parent: BookCurlPager
        let usesCenterSpine: Bool
        weak var pageViewController: UIPageViewController?
        weak var nativePanRecognizer: UIPanGestureRecognizer?
        weak var tapGestureRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        weak var fallbackSwipeLeft: UISwipeGestureRecognizer?
        weak var fallbackSwipeRight: UISwipeGestureRecognizer?
        #if canImport(PencilKit)
        weak var canvasView: PKCanvasView?
        weak var pencilDetectorRecognizer: UILongPressGestureRecognizer?
        private var loadedCanvasBookID: UUID?
        private var loadedCanvasPageIndex: Int?
        private var loadedCanvasSize: CGSize = .zero
        private var loadedHandwritingDescriptor: TXTSpreadHandwritingDescriptor?
        private var hasLoadedAfterAppear = false
        private var lastUndoToken = 0
        private var lastRedoToken = 0
        private var lastClearToken = 0
        private var isApplyingCanvasProgrammaticChange = false
        #endif
        var lastConfigurationToken: UUID?
        var lastHandledRequestID: UUID?
        var isTransitioning = false
        var isLongPressActive = false
        private var lastReachEndNoticeAt: CFTimeInterval = 0

        func notifyReachEndIfNeeded() {
            guard let onReachEnd = parent.onReachEnd else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastReachEndNoticeAt >= 0.65 else { return }
            lastReachEndNoticeAt = now
            onReachEnd()
        }

        @objc func handleNativePanForEndBoundary(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended || pan.state == .cancelled || pan.state == .failed,
                  parent.controller.isReady,
                  parent.isInteractionEnabled,
                  !isTransitioning,
                  parent.controller.isLastPage
            else {
                return
            }
            let dx = pan.translation(in: pan.view).x
            let vx = pan.velocity(in: pan.view).x
            if dx < -22 || vx < -200 {
                notifyReachEndIfNeeded()
            }
        }

        init(parent: BookCurlPager, usesCenterSpine: Bool) {
            self.parent = parent
            self.usesCenterSpine = usesCenterSpine
        }

        func makeVisibleViewControllers(for index: Int) -> [UIViewController] {
            let clamped = min(max(index, 0), max(parent.controller.pageCount - 1, 0))
            if usesCenterSpine {
                return [
                    PageHostingController(pageIndex: clamped, slice: .left, content: parent.content(clamped)),
                    PageHostingController(pageIndex: clamped, slice: .right, content: parent.content(clamped))
                ]
            } else {
                return [
                    PageHostingController(pageIndex: clamped, slice: .full, content: parent.content(clamped))
                ]
            }
        }

        func makeBacksideViewController(for index: Int) -> PageBacksideViewController {
            let color = parent.pageBacksideColor ?? UIColor.systemBackground
            return PageBacksideViewController(pageIndex: index, paperColor: color)
        }

        // MARK: - UIPageViewControllerDataSource

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard parent.controller.isReady,
                  parent.isInteractionEnabled
            else {
                return nil
            }

            if usesCenterSpine {
                guard let current = viewController as? PageHostingController<PageContent> else {
                    return nil
                }
                switch current.slice {
                case .right:
                    return PageHostingController(
                        pageIndex: current.pageIndex,
                        slice: .left,
                        content: parent.content(current.pageIndex)
                    )
                case .left:
                    let prev = current.pageIndex - 1
                    guard prev >= 0 else { return nil }
                    return PageHostingController(
                        pageIndex: prev,
                        slice: .right,
                        content: parent.content(prev)
                    )
                case .full:
                    return nil
                }
            } else {
                if let backside = viewController as? PageBacksideViewController {
                    guard backside.pageIndex >= 0, backside.pageIndex < parent.controller.pageCount else {
                        return nil
                    }
                    return PageHostingController(
                        pageIndex: backside.pageIndex,
                        slice: .full,
                        content: parent.content(backside.pageIndex)
                    )
                }
                guard let current = viewController as? PageHostingController<PageContent> else {
                    return nil
                }
                let prev = current.pageIndex - 1
                guard prev >= 0 else { return nil }
                return makeBacksideViewController(for: prev)
            }
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard parent.controller.isReady,
                  parent.isInteractionEnabled
            else {
                return nil
            }

            if usesCenterSpine {
                guard let current = viewController as? PageHostingController<PageContent> else {
                    return nil
                }
                switch current.slice {
                case .left:
                    return PageHostingController(
                        pageIndex: current.pageIndex,
                        slice: .right,
                        content: parent.content(current.pageIndex)
                    )
                case .right:
                    let next = current.pageIndex + 1
                    guard next < parent.controller.pageCount else { return nil }
                    return PageHostingController(
                        pageIndex: next,
                        slice: .left,
                        content: parent.content(next)
                    )
                case .full:
                    return nil
                }
            } else {
                if let backside = viewController as? PageBacksideViewController {
                    let next = backside.pageIndex + 1
                    guard next >= 0, next < parent.controller.pageCount else { return nil }
                    return PageHostingController(
                        pageIndex: next,
                        slice: .full,
                        content: parent.content(next)
                    )
                }
                guard let current = viewController as? PageHostingController<PageContent> else {
                    return nil
                }
                guard current.pageIndex + 1 < parent.controller.pageCount else { return nil }
                return makeBacksideViewController(for: current.pageIndex)
            }
        }

        // MARK: - UIPageViewControllerDelegate

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isTransitioning = true
            if !parent.controller.isInteracting {
                parent.controller.isInteracting = true
            }
            #if canImport(PencilKit)
            hideCanvasForCurlTransition(on: pageViewController)
            #endif
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isTransitioning = false
            if parent.controller.isInteracting {
                parent.controller.isInteracting = false
            }

            if completed,
               let visible = pageViewController.viewControllers?.first as? PageHostingController<PageContent> {
                parent.controller.setCurrentPage(visible.pageIndex)
                parent.onPageCommitted(visible.pageIndex)
                #if canImport(PencilKit)
                syncHandwritingCanvas(forceReload: false)
                #endif
                return
            }

            #if canImport(PencilKit)
            if !isTransitioning {
                syncHandwritingCanvas(forceReload: false)
            }
            #endif
        }

        // MARK: - Fallback Swipe

        @objc func handleFallbackSwipe(_ recognizer: UISwipeGestureRecognizer) {
            guard recognizer.state == .ended,
                  parent.controller.isReady,
                  parent.isInteractionEnabled,
                  !isTransitioning
            else {
                return
            }

            if recognizer.direction == .left {
                if parent.controller.isLastPage {
                    notifyReachEndIfNeeded()
                } else {
                    performProgrammaticTurn(to: parent.controller.currentPage + 1, animated: true)
                }
            } else if recognizer.direction == .right, !parent.controller.isFirstPage {
                performProgrammaticTurn(to: parent.controller.currentPage - 1, animated: true)
            }
        }

        // MARK: - Native Long-Press Text Selection & Tap Handling

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view ?? pageViewController?.view,
                  let onLongPressSelection = parent.onLongPressSelection,
                  parent.controller.isReady,
                  !isTransitioning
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

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let view = recognizer.view ?? pageViewController?.view,
                  parent.controller.isReady,
                  parent.isInteractionEnabled,
                  !isTransitioning
            else {
                return
            }

            let location = recognizer.location(in: view)
            let width = view.bounds.width
            let height = view.bounds.height
            guard location.y > parent.tapTopInset,
                  location.y < height - parent.tapBottomInset
            else {
                return
            }

            if let onTapIntercept = parent.onTapIntercept, onTapIntercept(location) {
                return
            }

            let edgeWidth = width * 0.28
            if location.x < edgeWidth {
                guard !parent.controller.isFirstPage else { return }
                performProgrammaticTurn(to: parent.controller.currentPage - 1, animated: true)
            } else if location.x > width - edgeWidth {
                if parent.controller.isLastPage {
                    notifyReachEndIfNeeded()
                    return
                }
                performProgrammaticTurn(to: parent.controller.currentPage + 1, animated: true)
            } else {
                parent.onCenterTap()
            }
        }

        func performProgrammaticTurn(to target: Int, animated: Bool) {
            guard let pageVC = pageViewController,
                  !isTransitioning,
                  target >= 0,
                  target < parent.controller.pageCount,
                  target != parent.controller.currentPage
            else {
                return
            }

            let direction: UIPageViewController.NavigationDirection =
                target > parent.controller.currentPage ? .forward : .reverse
            let targetVCs: [UIViewController]
            if usesCenterSpine {
                targetVCs = makeVisibleViewControllers(for: target)
            } else if animated {
                // UIKit requires [front, back] for animated double-sided single-spine curl.
                let front = PageHostingController(
                    pageIndex: target,
                    slice: .full,
                    content: parent.content(target)
                )
                let backIndex = direction == .forward ? parent.controller.currentPage : target
                let back = makeBacksideViewController(for: backIndex)
                targetVCs = [front, back]
            } else {
                targetVCs = makeVisibleViewControllers(for: target)
            }

            isTransitioning = true
            if !parent.controller.isInteracting {
                parent.controller.isInteracting = true
            }
            #if canImport(PencilKit)
            hideCanvasForCurlTransition(on: pageVC)
            #endif

            pageVC.setViewControllers(targetVCs, direction: direction, animated: animated) { [weak self] finished in
                guard let self else { return }
                self.isTransitioning = false
                if self.parent.controller.isInteracting {
                    self.parent.controller.isInteracting = false
                }
                if finished {
                    self.parent.controller.setCurrentPage(target)
                    self.parent.onPageCommitted(target)
                }
                #if canImport(PencilKit)
                self.syncHandwritingCanvas(forceReload: false)
                #endif
            }
        }

        // MARK: - Native PencilKit Handwriting for TXT Pages

        #if canImport(PencilKit)
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === pencilDetectorRecognizer || otherGestureRecognizer === pencilDetectorRecognizer {
                return true
            }
            return false
        }

        @objc func handlePencilContact(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began {
                parent.onPencilDrawingStarted?()
            }
        }

        private func hideCanvasForCurlTransition(on pageVC: UIPageViewController) {
            canvasView?.isHidden = true
            if let visibleVCs = pageVC.viewControllers as? [PageHostingController<PageContent>] {
                for vc in visibleVCs {
                    vc.updateContent(parent.content(vc.pageIndex))
                }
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

        func handleContainerDidAppear() {
            let needsInitialReload = !hasLoadedAfterAppear
            hasLoadedAfterAppear = true
            syncHandwritingCanvas(forceReload: needsInitialReload)
        }

        func syncHandwritingCanvas(forceReload: Bool) {
            guard let canvas = canvasView,
                  let pageVC = pageViewController,
                  let bookID = parent.handwritingBookID,
                  let store = parent.drawingStore,
                  let controller = parent.handwritingController
            else {
                return
            }

            let viewSize = pageVC.view.bounds.size
            guard viewSize.width > 1, viewSize.height > 1 else { return }

            disableInternalNonDrawingGestures(on: canvas)

            let canDraw = parent.isInteractionEnabled && parent.controller.isReady && !isTransitioning
            canvas.isUserInteractionEnabled = canDraw
            canvas.isHidden = isTransitioning || !parent.controller.isReady
            if let superview = canvas.superview {
                superview.bringSubviewToFront(canvas)
            }

            let desiredPolicy: PKCanvasViewDrawingPolicy = parent.isFingerDrawingActive ? .anyInput : .pencilOnly
            if canvas.drawingPolicy != desiredPolicy {
                canvas.drawingPolicy = desiredPolicy
            }

            let pageIdx = parent.controller.currentPage
            let currentDescriptor = resolvedDescriptor(forSlot: pageIdx, viewSize: viewSize)
            let inkScale = max(0.5, currentDescriptor.inkScale)

            // Apply ink/eraser tool (scaled proportionally in landscape two-column view)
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
            let descriptorChanged = loadedHandwritingDescriptor != currentDescriptor

            if forceReload || pageChanged || sizeChanged || descriptorChanged {
                if !pageChanged && (sizeChanged || descriptorChanged) && loadedCanvasSize.width > 1 && !canvas.drawing.strokes.isEmpty,
                   let previousDescriptor = loadedHandwritingDescriptor {
                    persistTXTDrawing(
                        from: canvas,
                        bookID: bookID,
                        size: loadedCanvasSize,
                        descriptor: previousDescriptor,
                        store: store
                    )
                }
                canvas.frame = pageVC.view.bounds
                canvas.contentSize = viewSize
                loadTXTDrawing(
                    into: canvas,
                    bookID: bookID,
                    slotIndex: pageIdx,
                    size: viewSize,
                    descriptor: currentDescriptor,
                    store: store,
                    controller: controller
                )
            }

            // Undo / Redo / Clear tokens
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
                    store.savePKDrawingData(nil, bookID: bookID, pageIndex: currentDescriptor.primaryPageIndex)
                    if let secondaryIdx = currentDescriptor.secondaryPageIndex {
                        store.savePKDrawingData(nil, bookID: bookID, pageIndex: secondaryIdx)
                    }
                }
                syncTXTUndoState(from: canvas, controller: controller)
            }
        }

        private func resolvedDescriptor(forSlot slotIndex: Int, viewSize: CGSize) -> TXTSpreadHandwritingDescriptor {
            if let provided = parent.txtSpreadHandwritingProvider?(slotIndex) {
                return provided
            }
            let singleMap = parent.txtHandwritingMapProvider?(slotIndex)
            return TXTSpreadHandwritingDescriptor(
                primaryPageIndex: slotIndex,
                primaryMap: singleMap,
                secondaryPageIndex: nil,
                secondaryMap: nil,
                spineScreenX: viewSize.width * 0.5
            )
        }

        private func loadTXTDrawing(
            into canvas: PKCanvasView,
            bookID: UUID,
            slotIndex: Int,
            size: CGSize,
            descriptor: TXTSpreadHandwritingDescriptor,
            store: PDFDrawingStore,
            controller: HandwritingToolController
        ) {
            isApplyingCanvasProgrammaticChange = true
            defer { isApplyingCanvasProgrammaticChange = false }

            loadedCanvasBookID = bookID
            loadedCanvasPageIndex = slotIndex
            loadedCanvasSize = size
            loadedHandwritingDescriptor = descriptor

            var combinedStrokes: [PKStroke] = []

            if let data = store.pkDrawingData(bookID: bookID, pageIndex: descriptor.primaryPageIndex),
               let canonical = try? PKDrawing(data: data) {
                let mapped: PKDrawing
                if let map = descriptor.primaryMap {
                    mapped = TXTHandwritingTransform.toScreen(canonical, map: map)
                } else {
                    let sx = size.width / TXTCanvasMetrics.canonicalSize.width
                    let sy = size.height / TXTCanvasMetrics.canonicalSize.height
                    mapped = canonical.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
                }
                combinedStrokes.append(contentsOf: mapped.strokes)
            }

            if let secondaryIdx = descriptor.secondaryPageIndex,
               let data = store.pkDrawingData(bookID: bookID, pageIndex: secondaryIdx),
               let canonical = try? PKDrawing(data: data),
               let map = descriptor.secondaryMap {
                let mapped = TXTHandwritingTransform.toScreen(canonical, map: map)
                combinedStrokes.append(contentsOf: mapped.strokes)
            }

            canvas.drawing = combinedStrokes.isEmpty ? PKDrawing() : PKDrawing(strokes: combinedStrokes)
            canvas.undoManager?.removeAllActions()
            syncTXTUndoState(from: canvas, controller: controller)
        }

        func flushCurrentTXTDrawing() {
            guard let canvas = canvasView,
                  let bookID = loadedCanvasBookID ?? parent.handwritingBookID,
                  let descriptor = loadedHandwritingDescriptor,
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
                size: loadedCanvasSize,
                descriptor: descriptor,
                store: store
            )
        }

        private func persistTXTDrawing(
            from canvas: PKCanvasView,
            bookID: UUID,
            size: CGSize,
            descriptor: TXTSpreadHandwritingDescriptor,
            store: PDFDrawingStore
        ) {
            guard size.width > 1, size.height > 1 else { return }

            if let secondaryIdx = descriptor.secondaryPageIndex,
               let primaryMap = descriptor.primaryMap,
               let secondaryMap = descriptor.secondaryMap {
                let spineX = descriptor.spineScreenX
                var leftStrokes: [PKStroke] = []
                var rightStrokes: [PKStroke] = []
                for stroke in canvas.drawing.strokes {
                    if stroke.renderBounds.midX < spineX {
                        leftStrokes.append(stroke)
                    } else {
                        rightStrokes.append(stroke)
                    }
                }
                if leftStrokes.isEmpty {
                    store.savePKDrawingData(nil, bookID: bookID, pageIndex: descriptor.primaryPageIndex)
                } else {
                    let canonical = TXTHandwritingTransform.toCanonical(PKDrawing(strokes: leftStrokes), map: primaryMap)
                    store.savePKDrawingData(canonical.dataRepresentation(), bookID: bookID, pageIndex: descriptor.primaryPageIndex)
                }
                if rightStrokes.isEmpty {
                    store.savePKDrawingData(nil, bookID: bookID, pageIndex: secondaryIdx)
                } else {
                    let canonical = TXTHandwritingTransform.toCanonical(PKDrawing(strokes: rightStrokes), map: secondaryMap)
                    store.savePKDrawingData(canonical.dataRepresentation(), bookID: bookID, pageIndex: secondaryIdx)
                }
                return
            }

            if canvas.drawing.strokes.isEmpty {
                store.savePKDrawingData(nil, bookID: bookID, pageIndex: descriptor.primaryPageIndex)
            } else {
                let canonical: PKDrawing
                if let map = descriptor.primaryMap {
                    canonical = TXTHandwritingTransform.toCanonical(canvas.drawing, map: map)
                } else {
                    let sx = TXTCanvasMetrics.canonicalSize.width / size.width
                    let sy = TXTCanvasMetrics.canonicalSize.height / size.height
                    canonical = canvas.drawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
                }
                store.savePKDrawingData(canonical.dataRepresentation(), bookID: bookID, pageIndex: descriptor.primaryPageIndex)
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
            let pageIdx = parent.controller.currentPage
            let size = loadedCanvasSize.width > 1 ? loadedCanvasSize : canvasView.bounds.size
            let descriptor = loadedHandwritingDescriptor ?? resolvedDescriptor(forSlot: pageIdx, viewSize: size)
            persistTXTDrawing(
                from: canvasView,
                bookID: bookID,
                size: size,
                descriptor: descriptor,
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
    let onReachEnd: (() -> Void)?
    @ViewBuilder let content: (Int) -> PageContent

    @Environment(\.colorScheme) private var colorScheme

    private enum TurnDirection {
        case forward
        case backward
    }

    private enum ScrollAxis {
        case undecided
        case horizontal
        case vertical
    }

    @State private var turnDirection: TurnDirection?
    @State private var turnAmount: Double = 0
    @State private var isAnimating = false
    @State private var turnGeneration = 0
    @State private var scrollAxis: ScrollAxis = .undecided
    @State private var scrollAccumX: CGFloat = 0
    @State private var scrollAccumY: CGFloat = 0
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
        direction: TurnDirection,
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
        direction: TurnDirection,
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
                scrollLastDeltaX = 0
                scrollCommittedTurn = false
            }

            // Ignore momentum tail after finger lift so a single swipe flips at most 1 page.
            if event.phase.isEmpty && !event.momentumPhase.isEmpty {
                return
            }

            scrollAccumX += event.deltaX
            scrollAccumY += event.deltaY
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
                    let wantsNext = scrollAccumX < -threshold || (scrollAccumX < -12 && scrollLastDeltaX < -7)
                    let wantsPrevious = scrollAccumX > threshold || (scrollAccumX > 12 && scrollLastDeltaX > 7)
                    if wantsNext {
                        if controller.isLastPage {
                            snapBackCurrentTurn()
                            onReachEnd?()
                        } else {
                            finishTurn(to: controller.currentPage + 1)
                        }
                    } else if wantsPrevious, !controller.isFirstPage {
                        finishTurn(to: controller.currentPage - 1)
                    } else {
                        snapBackCurrentTurn()
                    }
                    scrollAxis = .undecided
                    scrollAccumX = 0
                    scrollAccumY = 0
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
                        turnAmount = min(max(Double(-scrollAccumX / dragSpan), 0), 1)
                    } else if scrollAccumX > 0 {
                        guard !controller.isFirstPage else {
                            turnDirection = nil
                            turnAmount = 0
                            return
                        }
                        turnDirection = .backward
                        turnAmount = min(max(Double(scrollAccumX / dragSpan), 0), 1)
                    }
                }

            case .vertical:
                if !scrollCommittedTurn && !isAnimating {
                    let verticalThreshold: CGFloat = 48
                    if scrollAccumY <= -verticalThreshold {
                        scrollCommittedTurn = true
                        if controller.isLastPage {
                            onReachEnd?()
                        } else {
                            finishTurn(to: controller.currentPage + 1)
                        }
                    } else if scrollAccumY >= verticalThreshold, !controller.isFirstPage {
                        scrollCommittedTurn = true
                        finishTurn(to: controller.currentPage - 1)
                    }
                }
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    scrollAxis = .undecided
                    scrollAccumX = 0
                    scrollAccumY = 0
                    scrollCommittedTurn = false
                }

            case .undecided:
                if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                    if turnDirection != nil {
                        snapBackCurrentTurn()
                    }
                    scrollAccumX = 0
                    scrollAccumY = 0
                }
            }
        } else {
            // Discrete mouse scroll wheel
            guard !isAnimating else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastDiscreteWheelTime >= 0.24 else { return }
            let dominant = abs(event.deltaX) > abs(event.deltaY) ? event.deltaX : event.deltaY
            guard abs(dominant) >= 1 else { return }
            if dominant < 0 {
                lastDiscreteWheelTime = now
                if controller.isLastPage {
                    onReachEnd?()
                } else {
                    finishTurn(to: controller.currentPage + 1)
                }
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
        let desiredDirection: TurnDirection = target > controller.currentPage ? .forward : .backward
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
        let duration = max(0.18, (usesCenterSpine ? 0.44 : 0.36) * max(0.25, 1 - turnAmount))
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

        return content
            .overlay {
                if phase > 0.002 {
                    LinearGradient(colors: [spineShade, highlight, edgeShade], startPoint: .leading, endPoint: .trailing)
                        .allowsHitTesting(false)
                }
            }
            .rotation3DEffect(.degrees(-92 * phase), axis: (x: 0, y: 1, z: 0), anchor: .leading, anchorZ: 0, perspective: 0.38)
            .shadow(color: .black.opacity(phase > 0.01 ? (isDark ? 0.42 : 0.22) * (1 - phase * 0.35) : 0), radius: 22, x: 10, y: 0)
    }
}
#endif
