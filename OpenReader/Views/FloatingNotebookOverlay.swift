import SwiftUI

enum FloatingNoteDockEdge: Equatable {
    case leading
    case trailing
}

enum FloatingNoteContextBadge: Equatable {
    case wholeBook
    case annotation(quote: String)

    var label: String {
        switch self {
        case .wholeBook: L10n.tr("整书笔记")
        case .annotation: L10n.tr("标注笔记")
        }
    }

    var systemImage: String {
        switch self {
        case .wholeBook: "book.pages"
        case .annotation: "highlighter"
        }
    }
}

/// Draggable, resizable, edge-docking floating handwritable notebook card displayed over PDF / TXT pages.
struct FloatingNotebookOverlay: View {
    let notebookID: UUID
    let contextBadge: FloatingNoteContextBadge
    @Binding var pageIndex: Int
    let containerSize: CGSize
    let safeAreaInsets: EdgeInsets
    let theme: ReaderTheme
    var onRequestScreenshot: (() -> Void)? = nil
    var onDockToRightSidebar: (() -> Void)? = nil
    let onOpenStandalone: () -> Void
    let onChangeBinding: () -> Void
    let onClose: () -> Void

    @Environment(LibraryStore.self) private var library
    @State private var inputMode: NotebookInputMode = .handwriting
    @State private var toolController = HandwritingToolController()
    /// Floating card supports manual zoom from 50% to 400%, completely independent of card resize.
    @State private var viewport = NotebookViewportState(minScale: 0.5)

    @State private var cardSize: CGSize = CGSize(width: 380, height: 480)
    @State private var cardCenter: CGPoint = .zero
    @State private var hasInitializedGeometry = false
    @State private var latestCanvasStageSize: CGSize = CGSize(width: 380, height: 380)
    @State private var hasAlignedInitialViewport = false

    /// Fixed unzoomed page size inside the floating card so dragging `resizeGrabber`
    /// reveals more/less of the page without stretching or scaling paper/text/ink.
    private let floatingBasePageSize = CGSize(
        width: 420,
        height: 420 / NotebookCanvasMetrics.aspectRatio
    )

    @State private var dragStartCenter: CGPoint?
    @State private var resizeStartSize: CGSize?
    @State private var edgeSnapPreview: FloatingNoteDockEdge?
    @State private var dockedEdge: FloatingNoteDockEdge?
    @State private var dockedYFraction: CGFloat = 0.45

    @State private var isShowingPaperPicker = false
    @State private var isImageFileImporterPresented = false
    @State private var isPhotosPickerPresented = false
    @State private var isRenaming = false
    @State private var renameDraft = ""

    private var notebook: ReaderNotebook? {
        let _ = library.notebookStore.revision
        return library.notebookStore.notebook(id: notebookID)
    }

    private var minCardSize: CGSize {
        let availW = containerSize.width > 0 ? max(280, containerSize.width - 24) : 348
        let availH = containerSize.height > 0
            ? max(210, containerSize.height - safeAreaInsets.top - safeAreaInsets.bottom - 72)
            : 320
        return CGSize(
            width: min(348, availW),
            height: min(320, availH)
        )
    }

    private var maxCardSize: CGSize {
        let maxW = max(minCardSize.width, min(760, containerSize.width - 28))
        let maxH = max(minCardSize.height, min(760, containerSize.height - safeAreaInsets.top - safeAreaInsets.bottom - 72))
        return CGSize(width: maxW, height: maxH)
    }

    var body: some View {
        ZStack {
            if let notebook {
                if let edge = dockedEdge {
                    dockedEdgeTab(edge: edge, notebook: notebook)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    if let snap = edgeSnapPreview {
                        edgeSnapIndicator(edge: snap)
                    }

                    floatingCard(for: notebook)
                        .frame(width: clampedSize.width, height: clampedSize.height)
                        .position(clampedCenter(for: cardCenter, size: clampedSize))
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
        }
        .frame(width: containerSize.width, height: containerSize.height)
        .onAppear {
            toolController.applyDefaultFingerDrawingPolicy()
            initializeGeometryIfNeeded()
            syncInitialInputMode(for: notebookID, page: pageIndex)
        }
        .onChange(of: notebookID) { _, newID in
            pageIndex = 0
            viewport.reset()
            viewport.alignToTop(pageSize: floatingBasePageSize, viewportSize: latestCanvasStageSize)
            syncInitialInputMode(for: newID, page: 0)
            if dockedEdge != nil {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                    dockedEdge = nil
                }
            }
        }
        .onChange(of: pageIndex) { _, _ in
            viewport.reset()
            viewport.alignToTop(pageSize: floatingBasePageSize, viewportSize: latestCanvasStageSize)
        }
        .onChange(of: containerSize) { _, _ in
            if hasInitializedGeometry {
                cardCenter = clampedCenter(for: cardCenter, size: clampedSize)
            } else {
                initializeGeometryIfNeeded()
            }
        }
        .alert("重命名笔记", isPresented: $isRenaming) {
            TextField("笔记名称", text: $renameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                library.notebookStore.renameNotebook(notebookID, title: renameDraft)
            }
        }
        .notebookImagePickerHost(
            notebookID: notebookID,
            pageIndex: min(pageIndex, max(0, (notebook?.pageCount ?? 1) - 1)),
            store: library.notebookStore,
            isFileImporterPresented: $isImageFileImporterPresented,
            isPhotosPickerPresented: $isPhotosPickerPresented
        )
    }

    // MARK: - Floating Card

    private func floatingCard(for notebook: ReaderNotebook) -> some View {
        VStack(spacing: 0) {
            cardHeader(for: notebook)
                .zIndex(2)

            if case .annotation(let quote) = contextBadge, !quote.isEmpty {
                annotationQuoteStrip(quote)
                    .zIndex(2)
            }

            NotebookCompactToolStrip(
                notebook: notebook,
                pageIndex: $pageIndex,
                toolController: toolController,
                viewport: viewport,
                zoomPageSize: floatingBasePageSize,
                zoomViewportSize: latestCanvasStageSize,
                theme: theme,
                onRequestScreenshot: onRequestScreenshot,
                onPickPhotos: {
                    #if canImport(PhotosUI) && canImport(UIKit)
                    return { isPhotosPickerPresented = true }
                    #else
                    return nil
                    #endif
                }(),
                onPickImageFiles: {
                    isImageFileImporterPresented = true
                },
                onPasteClipboardImage: {
                    let clampedPage = min(pageIndex, max(0, notebook.pageCount - 1))
                    if let clip = NotebookImageClipboard.readImageData() {
                        library.notebookStore.addImage(
                            data: clip.data,
                            preferredExtension: clip.ext,
                            notebookID: notebook.id,
                            pageIndex: clampedPage
                        )
                    }
                },
                onAddPage: {
                    if let newIdx = library.notebookStore.addPage(to: notebook.id) {
                        pageIndex = newIdx
                    }
                }
            )
            .zIndex(2)

            Rectangle()
                .fill(theme.inkColor.opacity(0.08))
                .frame(height: 0.6)
                .zIndex(2)

            let clampedPageIndex = min(pageIndex, max(0, notebook.pageCount - 1))
            if inputMode == .handwriting {
                // Handwritable paper canvas with fixed `basePageSize` so resizing the floating
                // card reveals more/less of the page without scaling content; zoom stays manual.
                GeometryReader { canvasProxy in
                    NotebookPageCanvasView(
                        notebookID: notebook.id,
                        pageIndex: clampedPageIndex,
                        paperTemplate: notebook.paperTemplate,
                        paperTone: notebook.paperTone,
                        store: library.notebookStore,
                        toolController: toolController,
                        viewport: viewport,
                        basePageSize: floatingBasePageSize,
                        stageBackgroundColor: theme.backgroundColor.opacity(0.7),
                        showsPaperCardChrome: true,
                        imagePillTrailingPadding: 44,
                        interactive: true
                    )
                    .onChange(of: canvasProxy.size, initial: true) { _, newStage in
                        latestCanvasStageSize = newStage
                        if !hasAlignedInitialViewport, newStage.width > 10, newStage.height > 10 {
                            hasAlignedInitialViewport = true
                            viewport.alignToTop(pageSize: floatingBasePageSize, viewportSize: newStage)
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    resizeGrabber
                }
                .zIndex(0)
            } else {
                NotebookMarkdownEditorView(
                    notebookID: notebook.id,
                    pageIndex: clampedPageIndex,
                    paperTemplate: notebook.paperTemplate,
                    paperTone: notebook.paperTone,
                    store: library.notebookStore,
                    toolController: toolController,
                    viewport: viewport,
                    theme: theme,
                    isCompactContainer: true,
                    fixedCanvasPageSize: floatingBasePageSize,
                    onCanvasMetricsChange: { stage, _ in
                        latestCanvasStageSize = stage
                    }
                )
                .overlay(alignment: .bottomTrailing) {
                    resizeGrabber
                }
                .zIndex(0)
            }
        }
        .background(notebook.paperTone.backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    edgeSnapPreview != nil ? theme.accentColor.opacity(0.75) : theme.inkColor.opacity(0.14),
                    lineWidth: edgeSnapPreview != nil ? 1.8 : 0.9
                )
        }
        .shadow(color: Color.black.opacity(theme == .night ? 0.45 : 0.18), radius: 22, y: 10)
    }

    private func cardHeader(for notebook: ReaderNotebook) -> some View {
        HStack(spacing: 6) {
            // Drag indicator & title
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.65))

                Text(contextBadge.label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.accentColor.opacity(0.13)))

                Text(notebook.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        renameDraft = notebook.title
                        isRenaming = true
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(headerDragGesture)

            // Quick actions
            HStack(spacing: 2) {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        inputMode = inputMode == .handwriting ? .markdown : .handwriting
                    }
                } label: {
                    Image(systemName: inputMode == .markdown ? "pencil.tip" : "text.alignleft")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(inputMode == .markdown ? theme.pageColor : theme.accentColor)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle().fill(
                                inputMode == .markdown ? theme.accentColor : theme.accentColor.opacity(0.13)
                            )
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(inputMode == .markdown ? "切换回手写模式" : "切换为 Markdown 打字模式")
                .accessibilityLabel(inputMode == .markdown ? "切换回手写模式" : "切换为 Markdown 模式")

                Button {
                    isShowingPaperPicker.toggle()
                } label: {
                    Image(systemName: notebook.paperTemplate.systemImage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("纸张材质")
                .popover(isPresented: $isShowingPaperPicker, arrowEdge: .top) {
                    NotePaperPickerView(
                        template: Binding(
                            get: { notebook.paperTemplate },
                            set: { library.notebookStore.updatePaper(notebook.id, template: $0) }
                        ),
                        tone: Binding(
                            get: { notebook.paperTone },
                            set: { library.notebookStore.updatePaper(notebook.id, tone: $0) }
                        ),
                        theme: theme
                    )
                }

                Button(action: onChangeBinding) {
                    Image(systemName: "link")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("更换或解除绑定笔记")

                if let onDockToRightSidebar {
                    Button(action: onDockToRightSidebar) {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.inkColor.opacity(0.82))
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("停靠为右侧栏窗口")
                    .accessibilityLabel("停靠为右侧栏窗口")
                }

                Button(action: onOpenStandalone) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("单独全屏打开笔记")

                Button {
                    let targetEdge: FloatingNoteDockEdge = cardCenter.x < containerSize.width * 0.5 ? .leading : .trailing
                    dockToEdge(targetEdge)
                } label: {
                    Image(systemName: cardCenter.x < containerSize.width * 0.5 ? "arrow.left.to.line" : "arrow.right.to.line")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("收起到屏幕边缘")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 24, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("关闭悬浮笔记")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(theme.pageColor.opacity(0.94))
    }

    private func annotationQuoteStrip(_ quote: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(theme.accentColor)
                .frame(width: 2.5, height: 14)

            Text(quote)
                .font(.system(size: 11))
                .foregroundStyle(theme.secondaryInkColor)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(theme.inkColor.opacity(0.035))
    }

    // MARK: - Docked Edge Tab (Drag to Edge to Hide)

    private func dockedEdgeTab(edge: FloatingNoteDockEdge, notebook: ReaderNotebook) -> some View {
        let minY = safeAreaInsets.top + 88
        let maxY = max(minY + 40, containerSize.height - safeAreaInsets.bottom - 96)
        let yPos = minY + (maxY - minY) * min(max(dockedYFraction, 0), 1)
        let xPos: CGFloat = edge == .leading ? 20 : containerSize.width - 20

        return Button {
            expandFromEdge()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accentColor)

                Text("笔记")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkColor)

                Image(systemName: edge == .leading ? "chevron.right" : "chevron.left")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(theme.secondaryInkColor)
            }
            .frame(width: 38, height: 84)
            .background {
                UnevenRoundedRectangle(
                    topLeadingRadius: edge == .leading ? 4 : 16,
                    bottomLeadingRadius: edge == .leading ? 4 : 16,
                    bottomTrailingRadius: edge == .leading ? 16 : 4,
                    topTrailingRadius: edge == .leading ? 16 : 4,
                    style: .continuous
                )
                .fill(.ultraThinMaterial)
                .overlay {
                    UnevenRoundedRectangle(
                        topLeadingRadius: edge == .leading ? 4 : 16,
                        bottomLeadingRadius: edge == .leading ? 4 : 16,
                        bottomTrailingRadius: edge == .leading ? 16 : 4,
                        topTrailingRadius: edge == .leading ? 16 : 4,
                        style: .continuous
                    )
                    .fill(theme.pageColor.opacity(0.55))
                }
                .overlay {
                    UnevenRoundedRectangle(
                        topLeadingRadius: edge == .leading ? 4 : 16,
                        bottomLeadingRadius: edge == .leading ? 4 : 16,
                        bottomTrailingRadius: edge == .leading ? 16 : 4,
                        topTrailingRadius: edge == .leading ? 16 : 4,
                        style: .continuous
                    )
                    .strokeBorder(theme.accentColor.opacity(0.35), lineWidth: 1)
                }
            }
            .shadow(color: Color.black.opacity(theme == .night ? 0.35 : 0.14), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .position(x: xPos, y: yPos)
        .accessibilityLabel("展开悬浮笔记 \(notebook.title)")
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("floatingNoteSpace"))
                .onChanged { value in
                    let pulledInward = edge == .leading ? value.translation.width > 28 : value.translation.width < -28
                    if pulledInward {
                        expandFromEdge()
                    } else {
                        let newFraction = (value.location.y - minY) / max(1, maxY - minY)
                        dockedYFraction = min(max(newFraction, 0), 1)
                    }
                }
        )
    }

    private func edgeSnapIndicator(edge: FloatingNoteDockEdge) -> some View {
        let xPos: CGFloat = edge == .leading ? 10 : containerSize.width - 10
        return Capsule()
            .fill(theme.accentColor.opacity(0.55))
            .frame(width: 6, height: 110)
            .position(x: xPos, y: cardCenter.y)
            .allowsHitTesting(false)
    }

    // MARK: - Gestures & Geometry

    private var headerDragGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("floatingNoteSpace"))
            .onChanged { value in
                if dragStartCenter == nil {
                    dragStartCenter = cardCenter
                }
                guard let start = dragStartCenter else { return }
                let rawCenter = CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y + value.translation.height
                )
                let size = clampedSize
                let leftEdge = rawCenter.x - size.width * 0.5
                let rightEdge = rawCenter.x + size.width * 0.5
                let snapThreshold: CGFloat = 26

                if leftEdge < -snapThreshold || value.location.x < 44 {
                    edgeSnapPreview = .leading
                } else if rightEdge > containerSize.width + snapThreshold || value.location.x > containerSize.width - 44 {
                    edgeSnapPreview = .trailing
                } else {
                    edgeSnapPreview = nil
                }

                // Allow slight horizontal overshoot while dragging toward screen edge for tactile feedback
                let minY = safeAreaInsets.top + size.height * 0.5 + 16
                let maxY = max(minY, containerSize.height - safeAreaInsets.bottom - size.height * 0.5 - 16)
                cardCenter = CGPoint(
                    x: min(max(rawCenter.x, size.width * 0.18), containerSize.width - size.width * 0.18),
                    y: min(max(rawCenter.y, minY), maxY)
                )
            }
            .onEnded { _ in
                dragStartCenter = nil
                if let snap = edgeSnapPreview {
                    edgeSnapPreview = nil
                    dockToEdge(snap)
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        cardCenter = clampedCenter(for: cardCenter, size: clampedSize)
                    }
                }
            }
    }

    private var resizeGrabber: some View {
        ZStack {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.65))
                .rotationEffect(.degrees(90))
        }
        .frame(width: 28, height: 28)
        .background(
            Circle()
                .fill(theme.pageColor.opacity(0.82))
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        )
        .padding(6)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named("floatingNoteSpace"))
                .onChanged { value in
                    if resizeStartSize == nil {
                        resizeStartSize = cardSize
                    }
                    guard let start = resizeStartSize else { return }
                    let oldSize = clampedSize
                    let newW = min(max(start.width + value.translation.width, minCardSize.width), maxCardSize.width)
                    let newH = min(max(start.height + value.translation.height, minCardSize.height), maxCardSize.height)
                    let newSize = CGSize(width: newW, height: newH)
                    // Keep top-left anchored while resizing
                    let topLeft = CGPoint(
                        x: cardCenter.x - oldSize.width * 0.5,
                        y: cardCenter.y - oldSize.height * 0.5
                    )
                    cardSize = newSize
                    cardCenter = clampedCenter(
                        for: CGPoint(x: topLeft.x + newSize.width * 0.5, y: topLeft.y + newSize.height * 0.5),
                        size: newSize
                    )
                }
                .onEnded { _ in
                    resizeStartSize = nil
                }
        )
    }

    private var clampedSize: CGSize {
        CGSize(
            width: min(max(cardSize.width, minCardSize.width), maxCardSize.width),
            height: min(max(cardSize.height, minCardSize.height), maxCardSize.height)
        )
    }

    private func clampedCenter(for point: CGPoint, size: CGSize) -> CGPoint {
        let minX = size.width * 0.5 + 12
        let maxX = max(minX, containerSize.width - size.width * 0.5 - 12)
        let minY = safeAreaInsets.top + size.height * 0.5 + 56
        let maxY = max(minY, containerSize.height - safeAreaInsets.bottom - size.height * 0.5 - 24)
        return CGPoint(
            x: min(max(point.x, minX), maxX),
            y: min(max(point.y, minY), maxY)
        )
    }

    private func initializeGeometryIfNeeded() {
        guard !hasInitializedGeometry, containerSize.width > 100, containerSize.height > 100 else { return }
        hasInitializedGeometry = true
        let defaultW = min(max(containerSize.width * 0.44, 360), 420)
        let defaultH = min(max(containerSize.height * 0.48, 380), 500)
        cardSize = CGSize(width: defaultW, height: defaultH)
        let initialCenter = CGPoint(
            x: containerSize.width - defaultW * 0.5 - 24,
            y: containerSize.height * 0.52
        )
        cardCenter = clampedCenter(for: initialCenter, size: clampedSize)
    }

    private func dockToEdge(_ edge: FloatingNoteDockEdge) {
        let minY = safeAreaInsets.top + 88
        let maxY = max(minY + 40, containerSize.height - safeAreaInsets.bottom - 96)
        dockedYFraction = min(max((cardCenter.y - minY) / max(1, maxY - minY), 0), 1)
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            dockedEdge = edge
        }
    }

    private func expandFromEdge() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            dockedEdge = nil
            cardCenter = clampedCenter(for: cardCenter, size: clampedSize)
        }
    }

    private func syncInitialInputMode(for id: UUID, page: Int) {
        let store = library.notebookStore
        if store.hasMarkdown(notebookID: id, pageIndex: page) && !store.hasHandwriting(notebookID: id, pageIndex: page) {
            inputMode = .markdown
        }
    }
}

// MARK: - Shared Compact Handwriting Tool Strip

private struct NotebookCompactToolStrip: View {
    let notebook: ReaderNotebook
    @Binding var pageIndex: Int
    @Bindable var toolController: HandwritingToolController
    var viewport: NotebookViewportState? = nil
    var zoomPageSize: CGSize? = nil
    var zoomViewportSize: CGSize? = nil
    let theme: ReaderTheme
    var onRequestScreenshot: (() -> Void)? = nil
    var onPickPhotos: (() -> Void)? = nil
    var onPickImageFiles: (() -> Void)? = nil
    var onPasteClipboardImage: (() -> Void)? = nil
    let onAddPage: () -> Void

    @State private var isShowingImagePopover = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                // Pen / Marker / Eraser
                HStack(spacing: 2) {
                    ForEach(HandwritingToolKind.allCases) { kind in
                        let active = toolController.tool == kind
                        Button {
                            toolController.tool = kind
                        } label: {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? theme.pageColor : theme.inkColor.opacity(0.78))
                                .frame(width: 24, height: 22)
                                .background {
                                    if active {
                                        Capsule().fill(theme.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if toolController.tool != .eraser {
                    Rectangle()
                        .fill(theme.inkColor.opacity(0.12))
                        .frame(width: 0.7, height: 14)

                    HStack(spacing: 4) {
                        ForEach(HandwritingInkColor.allCases) { color in
                            Button {
                                toolController.inkColor = color
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: color.hex))
                                        .frame(width: 13, height: 13)
                                    if toolController.inkColor == color {
                                        Circle()
                                            .strokeBorder(theme.inkColor, lineWidth: 1.4)
                                            .frame(width: 17, height: 17)
                                    }
                                }
                                .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Rectangle()
                    .fill(theme.inkColor.opacity(0.12))
                    .frame(width: 0.7, height: 14)

                #if canImport(UIKit)
                Button {
                    toolController.toggleFingerDrawingManually()
                } label: {
                    Image(systemName: toolController.allowFingerDrawing ? "hand.draw.fill" : "hand.draw")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(
                            toolController.allowFingerDrawing ? theme.accentColor : theme.inkColor.opacity(0.45)
                        )
                        .frame(width: 22, height: 22)
                        .background {
                            if toolController.allowFingerDrawing {
                                Circle().fill(theme.accentColor.opacity(0.14))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(toolController.allowFingerDrawing ? "关闭手指绘制（仅 Pencil 绘制）" : "开启手指绘制")
                #endif

                // Undo
                Button {
                    toolController.triggerUndo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(toolController.canUndo ? 0.85 : 0.28))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(!toolController.canUndo)

                // Screenshot & Insert Image (harmonious plain icon buttons inside scrollable tool strip)
                if onRequestScreenshot != nil || onPickImageFiles != nil {
                    Rectangle()
                        .fill(theme.inkColor.opacity(0.12))
                        .frame(width: 0.7, height: 14)

                    if let onRequestScreenshot {
                        Button(action: onRequestScreenshot) {
                            Image(systemName: "crop")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(theme.accentColor.opacity(0.12)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("从当前阅读页面框选截图")
                        .accessibilityLabel("从当前阅读页面截图")
                    }

                    if let onPickImageFiles, let onPasteClipboardImage {
                        Button {
                            isShowingImagePopover.toggle()
                        } label: {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.inkColor.opacity(0.82))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("插入图片")
                        .accessibilityLabel("插入图片")
                        .popover(isPresented: $isShowingImagePopover, arrowEdge: .top) {
                            NotebookImageInsertPopoverView(
                                theme: theme,
                                onRequestScreenshot: onRequestScreenshot.map { action in
                                    {
                                        isShowingImagePopover = false
                                        action()
                                    }
                                },
                                onPickPhotos: onPickPhotos.map { action in
                                    {
                                        isShowingImagePopover = false
                                        action()
                                    }
                                },
                                onPickFiles: {
                                    isShowingImagePopover = false
                                    onPickImageFiles()
                                },
                                onPasteClipboard: {
                                    isShowingImagePopover = false
                                    onPasteClipboardImage()
                                }
                            )
                        }
                    }
                }

                // Manual Zoom Controls (independent of floating window resize)
                if let viewport {
                    let effViewport = zoomViewportSize ?? CGSize(width: 360, height: 400)
                    let effPage = zoomPageSize ?? effViewport
                    HStack(spacing: 1) {
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                viewport.stepZoom(by: -0.25, pageSize: effPage, viewportSize: effViewport)
                            }
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.inkColor.opacity(viewport.scale > viewport.minScale + 0.01 ? 0.82 : 0.25))
                                .frame(width: 18, height: 20)
                        }
                        .buttonStyle(.plain)
                        .disabled(viewport.scale <= viewport.minScale + 0.01)

                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                viewport.reset()
                                if zoomPageSize != nil {
                                    viewport.alignToTop(pageSize: effPage, viewportSize: effViewport)
                                }
                            }
                        } label: {
                            Text(viewport.percentLabel)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(abs(viewport.scale - 1.0) > 0.01 ? theme.accentColor : theme.secondaryInkColor)
                                .frame(minWidth: 30, minHeight: 20)
                        }
                        .buttonStyle(.plain)
                        .help("重置缩放到 100%")

                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                viewport.stepZoom(by: 0.25, pageSize: effPage, viewportSize: effViewport)
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.inkColor.opacity(viewport.scale < NotebookViewportState.maxScale - 0.01 ? 0.82 : 0.25))
                                .frame(width: 18, height: 20)
                        }
                        .buttonStyle(.plain)
                        .disabled(viewport.scale >= NotebookViewportState.maxScale - 0.01)
                    }
                    .padding(.horizontal, 3)
                    .background(Capsule().fill(theme.inkColor.opacity(0.06)))
                }

                // Page switcher
                HStack(spacing: 2) {
                    Button {
                        if pageIndex > 0 { pageIndex -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.inkColor.opacity(pageIndex > 0 ? 0.8 : 0.25))
                            .frame(width: 18, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(pageIndex <= 0)

                    Text("\(min(pageIndex + 1, notebook.pageCount))/\(notebook.pageCount)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryInkColor)
                        .fixedSize(horizontal: true, vertical: false)

                    Button {
                        if pageIndex + 1 < notebook.pageCount {
                            pageIndex += 1
                        } else {
                            onAddPage()
                        }
                    } label: {
                        Image(systemName: pageIndex + 1 < notebook.pageCount ? "chevron.right" : "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 18, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(pageIndex + 1 < notebook.pageCount ? "下一页" : "新建一页")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(theme.pageColor.opacity(0.88))
    }
}

// MARK: - Right-Sidebar Docked Handwritable Notebook Panel (Matches AI Q&A Sidebar)

struct DockedNotebookSidebarView: View {
    let notebookID: UUID
    let contextBadge: FloatingNoteContextBadge
    @Binding var pageIndex: Int
    let theme: ReaderTheme
    var onRequestScreenshot: (() -> Void)? = nil
    let onSwitchToFloating: () -> Void
    let onOpenStandalone: () -> Void
    let onChangeBinding: () -> Void
    let onClose: () -> Void

    @Environment(LibraryStore.self) private var library
    @State private var inputMode: NotebookInputMode = .handwriting
    @State private var toolController = HandwritingToolController()
    /// Right-docked sidebar supports manual zoom (50%–400%) independent of sidebar resize.
    @State private var viewport = NotebookViewportState(minScale: 0.5)
    @State private var latestCanvasStageSize: CGSize = CGSize(width: 380, height: 600)
    @State private var hasAlignedInitialViewport = false
    @State private var isShowingPaperPicker = false
    @State private var isImageFileImporterPresented = false
    @State private var isPhotosPickerPresented = false
    @State private var isRenaming = false
    @State private var renameDraft = ""

    /// Fixed unzoomed page size matching the floating card so resizing the right sidebar
    /// (or switching between floating & docked) never auto-scales paper/text/strokes.
    private let sidebarBasePageSize = CGSize(
        width: 420,
        height: 420 / NotebookCanvasMetrics.aspectRatio
    )

    private var notebook: ReaderNotebook? {
        let _ = library.notebookStore.revision
        return library.notebookStore.notebook(id: notebookID)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let notebook {
                sidebarHeader(for: notebook)
                    .zIndex(2)

                if case .annotation(let quote) = contextBadge, !quote.isEmpty {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(theme.accentColor)
                            .frame(width: 2.5, height: 14)
                        Text(quote)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.secondaryInkColor)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(theme.inkColor.opacity(0.035))
                    .zIndex(2)
                }

                Rectangle()
                    .fill(theme.inkColor.opacity(0.07))
                    .frame(height: 0.6)
                    .zIndex(2)

                NotebookCompactToolStrip(
                    notebook: notebook,
                    pageIndex: $pageIndex,
                    toolController: toolController,
                    viewport: viewport,
                    zoomPageSize: sidebarBasePageSize,
                    zoomViewportSize: latestCanvasStageSize,
                    theme: theme,
                    onRequestScreenshot: onRequestScreenshot,
                    onPickPhotos: {
                        #if canImport(PhotosUI) && canImport(UIKit)
                        return { isPhotosPickerPresented = true }
                        #else
                        return nil
                        #endif
                    }(),
                    onPickImageFiles: {
                        isImageFileImporterPresented = true
                    },
                    onPasteClipboardImage: {
                        let clampedPage = min(pageIndex, max(0, notebook.pageCount - 1))
                        if let clip = NotebookImageClipboard.readImageData() {
                            library.notebookStore.addImage(
                                data: clip.data,
                                preferredExtension: clip.ext,
                                notebookID: notebook.id,
                                pageIndex: clampedPage
                            )
                        }
                    },
                    onAddPage: {
                        if let newIdx = library.notebookStore.addPage(to: notebook.id) {
                            pageIndex = newIdx
                        }
                    }
                )
                .zIndex(2)

                Rectangle()
                    .fill(theme.inkColor.opacity(0.08))
                    .frame(height: 0.6)
                    .zIndex(2)

                let clampedPageIndex = min(pageIndex, max(0, notebook.pageCount - 1))
                Group {
                    if inputMode == .handwriting {
                        GeometryReader { canvasProxy in
                            NotebookPageCanvasView(
                                notebookID: notebook.id,
                                pageIndex: clampedPageIndex,
                                paperTemplate: notebook.paperTemplate,
                                paperTone: notebook.paperTone,
                                store: library.notebookStore,
                                toolController: toolController,
                                viewport: viewport,
                                basePageSize: sidebarBasePageSize,
                                stageBackgroundColor: theme.backgroundColor.opacity(0.7),
                                showsPaperCardChrome: true,
                                interactive: true
                            )
                            .onChange(of: canvasProxy.size, initial: true) { _, newStage in
                                latestCanvasStageSize = newStage
                                if !hasAlignedInitialViewport, newStage.width > 10, newStage.height > 10 {
                                    hasAlignedInitialViewport = true
                                    viewport.alignToTop(pageSize: sidebarBasePageSize, viewportSize: newStage)
                                }
                            }
                        }
                    } else {
                        NotebookMarkdownEditorView(
                            notebookID: notebook.id,
                            pageIndex: clampedPageIndex,
                            paperTemplate: notebook.paperTemplate,
                            paperTone: notebook.paperTone,
                            store: library.notebookStore,
                            toolController: toolController,
                            viewport: viewport,
                            theme: theme,
                            isCompactContainer: true,
                            fixedCanvasPageSize: sidebarBasePageSize,
                            onCanvasMetricsChange: { stage, _ in
                                latestCanvasStageSize = stage
                            }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 20,
                        bottomTrailingRadius: 20,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                )
                .zIndex(0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readerPanelSurface(theme: theme, isSidebar: true)
        .ignoresSafeArea(.keyboard, edges: inputMode == .handwriting ? .all : [])
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            toolController.applyDefaultFingerDrawingPolicy()
            syncInitialInputMode(for: notebookID, page: pageIndex)
        }
        .onChange(of: notebookID) { _, newID in
            pageIndex = 0
            viewport.reset()
            viewport.alignToTop(pageSize: sidebarBasePageSize, viewportSize: latestCanvasStageSize)
            syncInitialInputMode(for: newID, page: 0)
        }
        .onChange(of: pageIndex) { _, _ in
            viewport.reset()
            viewport.alignToTop(pageSize: sidebarBasePageSize, viewportSize: latestCanvasStageSize)
        }
        .alert("重命名笔记", isPresented: $isRenaming) {
            TextField("笔记名称", text: $renameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                library.notebookStore.renameNotebook(notebookID, title: renameDraft)
            }
        }
        .notebookImagePickerHost(
            notebookID: notebookID,
            pageIndex: min(pageIndex, max(0, (notebook?.pageCount ?? 1) - 1)),
            store: library.notebookStore,
            isFileImporterPresented: $isImageFileImporterPresented,
            isPhotosPickerPresented: $isPhotosPickerPresented
        )
    }

    private func sidebarHeader(for notebook: ReaderNotebook) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(contextBadge.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.accentColor.opacity(0.13)))

                    Text(notebook.paperTemplate.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                }

                Text(notebook.title)
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        renameDraft = notebook.title
                        isRenaming = true
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 3) {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        inputMode = inputMode == .handwriting ? .markdown : .handwriting
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: inputMode == .markdown ? "pencil.tip" : "text.alignleft")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(inputMode == .markdown ? "手写" : "MD")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(inputMode == .markdown ? theme.pageColor : theme.accentColor)
                    .padding(.horizontal, 7.5)
                    .frame(height: 24)
                    .background(
                        Capsule().fill(
                            inputMode == .markdown ? theme.accentColor : theme.accentColor.opacity(0.12)
                        )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(inputMode == .markdown ? "切换回手写模式" : "切换为 Markdown 打字模式")

                Button {
                    isShowingPaperPicker.toggle()
                } label: {
                    Image(systemName: notebook.paperTemplate.systemImage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.84))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("纸张材质")
                .popover(isPresented: $isShowingPaperPicker, arrowEdge: .top) {
                    NotePaperPickerView(
                        template: Binding(
                            get: { notebook.paperTemplate },
                            set: { library.notebookStore.updatePaper(notebook.id, template: $0) }
                        ),
                        tone: Binding(
                            get: { notebook.paperTone },
                            set: { library.notebookStore.updatePaper(notebook.id, tone: $0) }
                        ),
                        theme: theme
                    )
                }

                Button(action: onChangeBinding) {
                    Image(systemName: "link")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.84))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("更换或解除绑定笔记")

                Button(action: onSwitchToFloating) {
                    Image(systemName: "macwindow.on.rectangle")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.84))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("切换为悬浮窗")
                .accessibilityLabel("切换为悬浮窗")

                Button(action: onOpenStandalone) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.inkColor.opacity(0.84))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("单独全屏打开笔记")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 28, height: 28)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭笔记侧栏")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func syncInitialInputMode(for id: UUID, page: Int) {
        let store = library.notebookStore
        if store.hasMarkdown(notebookID: id, pageIndex: page) && !store.hasHandwriting(notebookID: id, pageIndex: page) {
            inputMode = .markdown
        }
    }
}

// MARK: - Interactive Reader Screenshot Crop Overlay (PDF & TXT -> Notebook Image)

/// Full-stage region selector displayed over the active PDF / TXT reading page when the user
/// triggers screenshot capture from a floating or right-docked notebook.
struct ReaderScreenshotCropOverlay: View {
    let stageSize: CGSize
    let theme: ReaderTheme
    let onCaptureRect: (CGRect) -> Void
    let onCaptureFullPage: () -> Void
    let onCancel: () -> Void

    @State private var selectionRect: CGRect?
    @State private var dragStartPoint: CGPoint?
    @State private var moveStartRect: CGRect?
    @State private var isMovingSelection = false

    private var hasValidSelection: Bool {
        guard let rect = selectionRect else { return false }
        return rect.width >= 20 && rect.height >= 20
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Dimmed scrim with transparent cutout over the selected region
            Canvas { context, size in
                var path = Path(CGRect(origin: .zero, size: size))
                if let rect = selectionRect, rect.width > 2, rect.height > 2 {
                    path.addRect(rect)
                }
                context.fill(
                    path,
                    with: .color(Color.black.opacity(0.38)),
                    style: FillStyle(eoFill: true)
                )
            }
            .allowsHitTesting(false)

            // Drag surface covering the entire reader stage
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if dragStartPoint == nil {
                                dragStartPoint = value.startLocation
                                if let existing = selectionRect,
                                   existing.width >= 20,
                                   existing.height >= 20,
                                   existing.contains(value.startLocation) {
                                    isMovingSelection = true
                                    moveStartRect = existing
                                } else {
                                    isMovingSelection = false
                                    moveStartRect = nil
                                }
                            }

                            if isMovingSelection, let base = moveStartRect {
                                let newX = min(max(base.origin.x + value.translation.width, 0), max(0, stageSize.width - base.width))
                                let newY = min(max(base.origin.y + value.translation.height, 0), max(0, stageSize.height - base.height))
                                selectionRect = CGRect(x: newX, y: newY, width: base.width, height: base.height)
                            } else if let start = dragStartPoint {
                                let curX = min(max(value.location.x, 0), stageSize.width)
                                let curY = min(max(value.location.y, 0), stageSize.height)
                                let startX = min(max(start.x, 0), stageSize.width)
                                let startY = min(max(start.y, 0), stageSize.height)
                                let minX = min(startX, curX)
                                let minY = min(startY, curY)
                                selectionRect = CGRect(
                                    x: minX,
                                    y: minY,
                                    width: abs(curX - startX),
                                    height: abs(curY - startY)
                                )
                            }
                        }
                        .onEnded { _ in
                            dragStartPoint = nil
                            moveStartRect = nil
                            isMovingSelection = false
                            if let rect = selectionRect, rect.width < 16 || rect.height < 16 {
                                selectionRect = nil
                            }
                        }
                )

            // Selection frame & corner brackets
            if let rect = selectionRect, rect.width > 4, rect.height > 4 {
                ZStack {
                    Rectangle()
                        .strokeBorder(Color.white, lineWidth: 1.8)
                        .shadow(color: .black.opacity(0.4), radius: 2)

                    cropCornerBrackets(width: rect.width, height: rect.height)
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
            }

            // Top instruction & full-page capture / cancel bar
            VStack {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "crop")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                        Text(hasValidSelection ? "拖动框内可微调位置，点击确认插入笔记" : "拖动框选要截取的阅读区域")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(1)
                    }

                    Divider()
                        .frame(height: 14)

                    Button {
                        onCaptureFullPage()
                    } label: {
                        Text("截取整页")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onCancel()
                    } label: {
                        Text("取消")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.86))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                .padding(.top, 16)

                Spacer()
            }
            .frame(width: stageSize.width, height: stageSize.height)

            // Confirm / Redraw pill positioned cleanly near the selected rectangle
            if hasValidSelection, let rect = selectionRect {
                let pillY: CGFloat = {
                    if rect.maxY + 54 < stageSize.height {
                        return rect.maxY + 26
                    } else if rect.minY - 54 > 58 {
                        return rect.minY - 26
                    } else {
                        return min(stageSize.height - 34, rect.maxY - 26)
                    }
                }()
                let pillX = min(max(rect.midX, 118), max(118, stageSize.width - 118))

                HStack(spacing: 8) {
                    Button {
                        selectionRect = nil
                    } label: {
                        Text("重选")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.inkColor)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(theme.pageColor.opacity(0.92), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onCaptureRect(rect)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                            Text("插入到笔记")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(theme.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(4)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.82))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                .position(x: pillX, y: pillY)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
    }

    private func cropCornerBrackets(width: CGFloat, height: CGFloat) -> some View {
        let len: CGFloat = min(16, min(width, height) * 0.35)
        let thick: CGFloat = 3
        return Canvas { context, size in
            var p = Path()
            // Top-left
            p.move(to: CGPoint(x: 0, y: len))
            p.addLine(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: len, y: 0))
            // Top-right
            p.move(to: CGPoint(x: size.width - len, y: 0))
            p.addLine(to: CGPoint(x: size.width, y: 0))
            p.addLine(to: CGPoint(x: size.width, y: len))
            // Bottom-left
            p.move(to: CGPoint(x: 0, y: size.height - len))
            p.addLine(to: CGPoint(x: 0, y: size.height))
            p.addLine(to: CGPoint(x: len, y: size.height))
            // Bottom-right
            p.move(to: CGPoint(x: size.width - len, y: size.height))
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.addLine(to: CGPoint(x: size.width, y: size.height - len))
            context.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: thick, lineCap: .square))
        }
    }
}
