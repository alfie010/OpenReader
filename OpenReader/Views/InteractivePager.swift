import SwiftUI
import Observation

struct PageRequest: Equatable {
    let id = UUID()
    let target: Int
}

@Observable
@MainActor
final class PagerController {
    private(set) var currentPage = 0
    private(set) var pageCount = 1
    private(set) var isReady = false
    private(set) var configurationToken = UUID()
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
    let tapTopInset: CGFloat
    let tapBottomInset: CGFloat
    let onCenterTap: () -> Void
    let onPageCommitted: (Int) -> Void
    @ViewBuilder let content: (Int) -> PageContent

    @Environment(\.colorScheme) private var colorScheme

    @State private var dragOffset: CGFloat = 0
    @State private var isAnimating = false
    @State private var pageWidth: CGFloat = 1
    @State private var turnGeneration = 0

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)

            HStack(spacing: 0) {
                ForEach([-1, 0, 1], id: \.self) { relativeIndex in
                    pageView(
                        for: controller.currentPage + relativeIndex,
                        width: width,
                        height: height
                    )
                }
            }
            .frame(width: width * 3, height: height)
            .offset(x: -width + dragOffset)
            .frame(width: width, height: height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .allowsHitTesting(isInteractionEnabled)
            .overlay {
                if dragOffset < -1 || dragOffset > 1 {
                    let seam = dragOffset < 0 ? width + dragOffset : dragOffset
                    if seam > 0, seam < width {
                        LinearGradient(
                            colors: [
                                .clear,
                                colorScheme == .dark
                                    ? Color.white.opacity(0.10)
                                    : Color.black.opacity(0.13),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 30, height: height)
                        .position(x: seam, y: height / 2)
                        .allowsHitTesting(false)
                    }
                }
            }
            .gesture(dragGesture(width: width))
            .simultaneousGesture(
                SpatialTapGesture()
                    .onEnded { value in
                        handleTap(at: value.location, width: width, height: height)
                    }
            )
            .onAppear {
                pageWidth = width
            }
            .onChange(of: width) { _, newValue in
                pageWidth = newValue
                if isAnimating || dragOffset != 0 {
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
                dragOffset = 0
            }
        }
    }

    @ViewBuilder
    private func pageView(for index: Int, width: CGFloat, height: CGFloat) -> some View {
        Group {
            if controller.isReady,
               index >= 0,
               index < controller.pageCount {
                content(index)
                    .frame(width: width, height: height)
                    .id(index)
            } else {
                Color.clear
                    .frame(width: width, height: height)
            }
        }
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard isInteractionEnabled, !isAnimating, controller.isReady else { return }
                var translation = value.translation.width
                if controller.isFirstPage && translation > 0 {
                    translation *= 0.22
                } else if controller.isLastPage && translation < 0 {
                    translation *= 0.22
                }
                dragOffset = translation
            }
            .onEnded { value in
                guard isInteractionEnabled, !isAnimating, controller.isReady else { return }
                let threshold = max(56, width * 0.18)
                let predicted = value.predictedEndTranslation.width
                let shouldGoNext = predicted < -threshold || value.translation.width < -threshold
                let shouldGoPrevious = predicted > threshold || value.translation.width > threshold

                if shouldGoNext, !controller.isLastPage {
                    finishTurn(to: controller.currentPage + 1, width: width)
                } else if shouldGoPrevious, !controller.isFirstPage {
                    finishTurn(to: controller.currentPage - 1, width: width)
                } else {
                    withAnimation(.snappy(duration: 0.28, extraBounce: 0.06)) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func handleTap(at location: CGPoint, width: CGFloat, height: CGFloat) {
        guard controller.isReady, isInteractionEnabled else { return }
        guard location.y > tapTopInset,
              location.y < height - tapBottomInset
        else {
            return
        }

        let third = width / 3
        if location.x < third * 0.72 {
            guard !controller.isFirstPage else { return }
            finishTurn(to: controller.currentPage - 1, width: width)
        } else if location.x > width - third * 0.72 {
            guard !controller.isLastPage else { return }
            finishTurn(to: controller.currentPage + 1, width: width)
        } else {
            onCenterTap()
        }
    }

    private func handleRequestIfNeeded() {
        guard isInteractionEnabled else { return }
        guard let request = controller.request,
              !isAnimating,
              request.target != controller.currentPage
        else {
            return
        }

        if abs(request.target - controller.currentPage) == 1 {
            finishTurn(to: request.target, width: pageWidth)
        } else {
            controller.setCurrentPage(request.target)
            dragOffset = 0
            onPageCommitted(request.target)
        }
    }

    private func finishTurn(to target: Int, width: CGFloat) {
        guard isInteractionEnabled,
              !isAnimating,
              target >= 0,
              target < controller.pageCount,
              target != controller.currentPage
        else {
            return
        }

        let origin = controller.currentPage
        let direction: CGFloat = target > origin ? -1 : 1
        let distance = max(width, 1)
        let generation = turnGeneration
        isAnimating = true

        withAnimation(.easeOut(duration: 0.26)) {
            dragOffset = direction * distance
        } completion: {
            guard generation == turnGeneration else { return }

            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                controller.setCurrentPage(target)
                dragOffset = 0
                isAnimating = false
            }
            onPageCommitted(target)

            Task { @MainActor in
                await Task.yield()
                handleRequestIfNeeded()
            }
        }
    }

    private func cancelCurrentTurn() {
        turnGeneration &+= 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dragOffset = 0
            isAnimating = false
        }
    }
}
